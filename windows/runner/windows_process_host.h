#pragma once

#include <windows.h>

#include <string>
#include <vector>

enum class ProcessState {
  kNotStarted,
  kRunning,
  kExited,
  kWaitFailed,
};

class WindowsProcessHost {
 public:
  WindowsProcessHost();
  ~WindowsProcessHost();

  WindowsProcessHost(const WindowsProcessHost&) = delete;
  WindowsProcessHost& operator=(const WindowsProcessHost&) = delete;

  bool Start(
      const std::wstring& executable,
      const std::vector<std::wstring>& arguments,
      std::wstring* error);

  bool Stop(
      std::wstring* error,
      DWORD timeout_ms = 5000);

  ProcessState QueryState(DWORD* wait_error = nullptr) const;

  bool IsRunning() const;

  DWORD process_id() const;

  static bool RunAndWait(
      const std::wstring& executable,
      const std::vector<std::wstring>& arguments,
      DWORD timeout_ms,
      DWORD* exit_code,
      std::wstring* error);

 private:
  void CloseHandles();

  HANDLE job_;
  HANDLE process_;
  DWORD process_id_;
};