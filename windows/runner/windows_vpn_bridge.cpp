#include "windows_vpn_bridge.h"

#include <flutter/event_sink.h>
#include <flutter/event_stream_handler.h>

#include <algorithm>
#include <cstdint>
#include <functional>
#include <memory>
#include <string>
#include <utility>
#include <variant>
#include <vector>

#include <windows.h>

namespace {

constexpr char kMethodChannelName[] = "stablelink.vpn/methods";
constexpr char kEventChannelName[] = "stablelink.vpn/events";
constexpr size_t kMaxConfigBytes = 2 * 1024 * 1024;
constexpr DWORD kConfigCheckTimeoutMs = 8000;

bool IsRegularFile(const std::wstring& path) {
  const DWORD attributes = GetFileAttributesW(path.c_str());
  return attributes != INVALID_FILE_ATTRIBUTES &&
         (attributes & FILE_ATTRIBUTE_DIRECTORY) == 0;
}

bool FindSingBoxExecutable(std::wstring* executable) {
  if (executable == nullptr) {
    return false;
  }

  std::vector<wchar_t> module_path(32768, L'\0');
  const DWORD length = GetModuleFileNameW(
      nullptr,
      module_path.data(),
      static_cast<DWORD>(module_path.size()));

  if (length == 0 || length >= module_path.size()) {
    return false;
  }

  const std::wstring module_file(module_path.data(), length);
  const size_t separator = module_file.find_last_of(L"\\/");

  if (separator == std::wstring::npos) {
    return false;
  }

  const std::wstring app_directory = module_file.substr(0, separator);

  const std::wstring bundled =
      app_directory +
      L"\\third_party\\sing-box\\windows-x64\\sing-box.exe";

  if (IsRegularFile(bundled)) {
    *executable = bundled;
    return true;
  }

  const std::wstring beside_app =
      app_directory + L"\\sing-box.exe";

  if (IsRegularFile(beside_app)) {
    *executable = beside_app;
    return true;
  }

  return false;
}

bool WriteTemporaryConfig(
    const std::string& config,
    std::wstring* temporary_path) {
  if (temporary_path == nullptr || config.empty() ||
      config.size() > kMaxConfigBytes ||
      config.find('\0') != std::string::npos) {
    return false;
  }

  std::vector<wchar_t> temp_directory(32768, L'\0');
  const DWORD directory_length = GetTempPathW(
      static_cast<DWORD>(temp_directory.size()),
      temp_directory.data());

  if (directory_length == 0 ||
      directory_length >= temp_directory.size() ||
      directory_length >= MAX_PATH) {
    return false;
  }

  wchar_t temp_file[MAX_PATH] = {};
  if (GetTempFileNameW(
          temp_directory.data(), L"slv", 0, temp_file) == 0) {
    return false;
  }

  const std::wstring path(temp_file);

  HANDLE file = CreateFileW(
      path.c_str(),
      GENERIC_WRITE,
      0,
      nullptr,
      CREATE_ALWAYS,
      FILE_ATTRIBUTE_TEMPORARY,
      nullptr);

  if (file == INVALID_HANDLE_VALUE) {
    DeleteFileW(path.c_str());
    return false;
  }

  DWORD bytes_written = 0;
  const DWORD bytes_to_write = static_cast<DWORD>(config.size());

  const BOOL write_ok = WriteFile(
      file,
      config.data(),
      bytes_to_write,
      &bytes_written,
      nullptr);

  const BOOL close_ok = CloseHandle(file);

  if (!write_ok || !close_ok || bytes_written != bytes_to_write) {
    DeleteFileW(path.c_str());
    return false;
  }

  *temporary_path = path;
  return true;
}

bool CheckSingBoxConfig(
    const std::string& config,
    DWORD* exit_code) {
  if (exit_code == nullptr) {
    return false;
  }

  std::wstring executable;
  if (!FindSingBoxExecutable(&executable)) {
    return false;
  }

  std::wstring temporary_config;
  if (!WriteTemporaryConfig(config, &temporary_config)) {
    return false;
  }

  std::wstring process_error;
  const bool launched_and_finished = WindowsProcessHost::RunAndWait(
      executable,
      {L"check", L"-c", temporary_config},
      kConfigCheckTimeoutMs,
      exit_code,
      &process_error);

  DeleteFileW(temporary_config.c_str());

  return launched_and_finished;
}

}  // namespace

class VpnEventStreamHandler
    : public flutter::StreamHandler<flutter::EncodableValue> {
 public:
  explicit VpnEventStreamHandler(
      std::function<std::string()> state_provider)
      : state_provider_(std::move(state_provider)) {}

  void EmitState(const std::string& state) {
    if (!sink_) {
      return;
    }

    sink_->Success(flutter::EncodableValue(state));
  }

 protected:
  std::unique_ptr<
      flutter::StreamHandlerError<flutter::EncodableValue>>
  OnListenInternal(
      const flutter::EncodableValue* arguments,
      std::unique_ptr<
          flutter::EventSink<flutter::EncodableValue>>&& events) override {
    sink_ = std::move(events);

    if (state_provider_) {
      EmitState(state_provider_());
    }

    return nullptr;
  }

  std::unique_ptr<
      flutter::StreamHandlerError<flutter::EncodableValue>>
  OnCancelInternal(const flutter::EncodableValue* arguments) override {
    sink_.reset();
    return nullptr;
  }

 private:
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> sink_;
  std::function<std::string()> state_provider_;
};

WindowsVpnBridge::WindowsVpnBridge(flutter::BinaryMessenger* messenger) {
  const auto* codec = &flutter::StandardMethodCodec::GetInstance();

  method_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger, kMethodChannelName, codec);

  event_channel_ =
      std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
          messenger, kEventChannelName, codec);

  auto handler = std::make_unique<VpnEventStreamHandler>(
      [this]() { return current_state_; });
  event_handler_ = handler.get();
  event_channel_->SetStreamHandler(std::move(handler));

  method_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<
                 flutter::MethodResult<flutter::EncodableValue>> result) {
        HandleMethodCall(call, std::move(result));
      });
}

WindowsVpnBridge::~WindowsVpnBridge() {
  bool process_stopped = true;

  if (process_host_.IsRunning()) {
    std::wstring stop_error;
    process_stopped = process_host_.Stop(&stop_error, 10000);
  }

  // Never delete a configuration that a running process may still need.
  if (process_stopped && !active_config_path_.empty()) {
    DeleteFileW(active_config_path_.c_str());
    active_config_path_.clear();
  }

  if (method_channel_) {
    method_channel_->SetMethodCallHandler(nullptr);
  }

  if (event_channel_) {
    event_channel_->SetStreamHandler(nullptr);
  }

  event_handler_ = nullptr;
}
void WindowsVpnBridge::EmitState(const std::string& state) {
  current_state_ = state;
  if (event_handler_) {
    event_handler_->EmitState(state);
  }
}

void WindowsVpnBridge::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();

  if (method == "initialize") {
    result->Success();
    return;
  }

  if (method == "status") {
    flutter::EncodableMap status;
    status[flutter::EncodableValue(std::string("state"))] =
        flutter::EncodableValue(current_state_);
    status[flutter::EncodableValue(std::string("processRunning"))] =
        flutter::EncodableValue(process_host_.IsRunning());

    result->Success(flutter::EncodableValue(status));
    return;
  }

  if (method == "connect") {
    const flutter::EncodableValue* arguments = call.arguments();

    if (arguments == nullptr) {
      result->Error(
          "invalid_arguments",
          "Connection arguments are missing.");
      return;
    }

    const auto* argument_map =
        std::get_if<flutter::EncodableMap>(arguments);

    if (argument_map == nullptr) {
      result->Error(
          "invalid_arguments",
          "Connection arguments have an invalid format.");
      return;
    }

    const auto config_iterator =
        argument_map->find(
            flutter::EncodableValue(std::string("config")));

    if (config_iterator == argument_map->end()) {
      result->Error(
          "profile_required",
          "A validated sing-box configuration is required.");
      return;
    }

    const auto* config =
        std::get_if<std::string>(&config_iterator->second);

    if (config == nullptr || config->empty() ||
        config->size() > kMaxConfigBytes) {
      result->Error(
          "invalid_config",
          "The sing-box configuration is missing or exceeds the size limit.");
      return;
    }

    if (config->find('\0') != std::string::npos) {
      result->Error(
          "invalid_config",
          "The sing-box configuration contains invalid data.");
      return;
    }

    DWORD exit_code = 0;
    if (!CheckSingBoxConfig(*config, &exit_code)) {
      result->Error(
          "engine_check_failed",
          "The sing-box configuration check could not be completed.");
      return;
    }

    if (exit_code != 0) {
      const std::string message =
          "sing-box rejected the configuration (exit code " +
          std::to_string(exit_code) + ").";
      result->Error("invalid_engine_config", message);
      return;
    }

    if (process_host_.IsRunning()) {
      result->Error(
          "already_running",
          "The sing-box process is already running.");
      return;
    }

    std::wstring executable;
    if (!FindSingBoxExecutable(&executable)) {
      result->Error(
          "engine_not_found",
          "The sing-box executable could not be located.");
      return;
    }

    std::wstring temporary_config;
    if (!WriteTemporaryConfig(*config, &temporary_config)) {
      result->Error(
          "config_write_failed",
          "The temporary VPN configuration could not be created.");
      return;
    }

    std::wstring process_error;
    if (!process_host_.Start(
            executable,
            {L"run", L"-c", temporary_config},
            &process_error)) {
      DeleteFileW(temporary_config.c_str());
      result->Error(
          "engine_start_failed",
          "The sing-box process could not be started.");
      return;
    }

    active_config_path_ = temporary_config;
    EmitState("connecting");
    result->Success();
    return;
  }

  if (method == "disconnect") {
    if (process_host_.IsRunning()) {
      std::wstring error;
      if (!process_host_.Stop(&error)) {
        result->Error(
            "stop_failed",
            "The Windows VPN process could not be confirmed stopped.");
        return;
      }
    }

    if (!active_config_path_.empty()) {
      DeleteFileW(active_config_path_.c_str());
      active_config_path_.clear();
    }

    EmitState("disconnected");
    result->Success();
    return;
  }

  result->NotImplemented();
}