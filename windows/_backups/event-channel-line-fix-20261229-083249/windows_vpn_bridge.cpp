#include "windows_vpn_bridge.h"

#include <flutter/event_sink.h>
#include <flutter/event_stream_handler.h>

#include <functional>
#include <memory>
#include <string>
#include <utility>

namespace {

constexpr char kMethodChannelName[] = "stablelink.vpn/methods";
constexpr char kEventChannelName[] = "stablelink.vpn/events";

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

  auto handler = std::make_unique<VpnEventStreamHandler>(`r`n      [this]() { return current_state_; });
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
    // Deliberately fail closed: VpnNode does not yet carry a validated
    // VLESS profile. Do not start a process with incomplete parameters.
    result->Error(
        "profile_required",
        "A validated VLESS profile is required before connecting.");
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

    EmitState("disconnected");
    result->Success();
    return;
  }

  result->NotImplemented();
}