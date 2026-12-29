#ifndef RUNNER_WINDOWS_VPN_BRIDGE_H_
#define RUNNER_WINDOWS_VPN_BRIDGE_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <string>

#include "windows_process_host.h"

class VpnEventStreamHandler;

class WindowsVpnBridge {
 public:
  explicit WindowsVpnBridge(flutter::BinaryMessenger* messenger);
  ~WindowsVpnBridge();

  WindowsVpnBridge(const WindowsVpnBridge&) = delete;
  WindowsVpnBridge& operator=(const WindowsVpnBridge&) = delete;

 private:
  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void EmitState(const std::string& state);

  WindowsProcessHost process_host_;

  std::wstring active_config_path_;

  std::string current_state_ = "disconnected";

  std::unique_ptr<
      flutter::MethodChannel<flutter::EncodableValue>> method_channel_;

  std::unique_ptr<
      flutter::EventChannel<flutter::EncodableValue>> event_channel_;

  VpnEventStreamHandler* event_handler_ = nullptr;
};

#endif  // RUNNER_WINDOWS_VPN_BRIDGE_H_