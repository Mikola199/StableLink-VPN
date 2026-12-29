#include "windows_process_host.h"

#include <string>
#include <vector>

namespace {

std::wstring FormatWindowsError(DWORD error_code) {
  wchar_t* buffer = nullptr;

  const DWORD length = FormatMessageW(
      FORMAT_MESSAGE_ALLOCATE_BUFFER |
          FORMAT_MESSAGE_FROM_SYSTEM |
          FORMAT_MESSAGE_IGNORE_INSERTS,
      nullptr,
      error_code,
      MAKELANGID(LANG_NEUTRAL, SUBLANG_DEFAULT),
      reinterpret_cast<LPWSTR>(&buffer),
      0,
      nullptr);

  if (length == 0 || buffer == nullptr) {
    return L"Windows error " + std::to_wstring(error_code);
  }

  std::wstring message(buffer, length);
  LocalFree(buffer);

  while (!message.empty() &&
         (message.back() == L'\r' || message.back() == L'\n' ||
          message.back() == L' ')) {
    message.pop_back();
  }

  return message;
}

void SetError(std::wstring* error, const std::wstring& message) {
  if (error != nullptr) {
    *error = message;
  }
}

void SetSystemError(std::wstring* error, const std::wstring& operation) {
  const DWORD code = GetLastError();
  SetError(error, operation + L": " + FormatWindowsError(code));
}

bool SendCtrlBreak(
    DWORD process_group_id,
    std::wstring* error) {
  if (!AttachConsole(process_group_id)) {
    SetSystemError(error, L"AttachConsole failed");
    return false;
  }

  const BOOL sent = GenerateConsoleCtrlEvent(
      CTRL_BREAK_EVENT,
      process_group_id);

  const DWORD send_error = sent ? ERROR_SUCCESS : GetLastError();

  FreeConsole();

  if (!sent) {
    SetError(
        error,
        L"GenerateConsoleCtrlEvent failed: " +
            FormatWindowsError(send_error));
    return false;
  }

  return true;
}

std::wstring QuoteWindowsArgument(const std::wstring& argument) {
  std::wstring result;
  result.push_back(L'"');

  std::size_t backslashes = 0;

  for (const wchar_t character : argument) {
    if (character == L'\\') {
      ++backslashes;
      continue;
    }

    if (character == L'"') {
      result.append(backslashes * 2 + 1, L'\\');
      result.push_back(L'"');
      backslashes = 0;
      continue;
    }

    result.append(backslashes, L'\\');
    backslashes = 0;
    result.push_back(character);
  }

  result.append(backslashes * 2, L'\\');
  result.push_back(L'"');

  return result;
}

std::wstring BuildCommandLine(
    const std::wstring& executable,
    const std::vector<std::wstring>& arguments) {
  std::wstring command_line = QuoteWindowsArgument(executable);

  for (const auto& argument : arguments) {
    command_line.push_back(L' ');
    command_line.append(QuoteWindowsArgument(argument));
  }

  return command_line;
}

std::vector<wchar_t> MakeMutableCommandLine(
    const std::wstring& command_line) {
  std::vector<wchar_t> mutable_command(
      command_line.begin(), command_line.end());

  mutable_command.push_back(L'\0');
  return mutable_command;
}

}  // namespace

WindowsProcessHost::WindowsProcessHost()
    : job_(nullptr), process_(nullptr), process_id_(0) {}

WindowsProcessHost::~WindowsProcessHost() {
  std::wstring stop_error;

  if (!Stop(&stop_error, 10000)) {
    // Last-resort containment: closing the Job Object terminates
    // any process that did not respond to the graceful stop request.
    CloseHandles();
  }
}

void WindowsProcessHost::CloseHandles() {
  if (process_ != nullptr) {
    CloseHandle(process_);
    process_ = nullptr;
  }

  if (job_ != nullptr) {
    CloseHandle(job_);
    job_ = nullptr;
  }

  process_id_ = 0;
}

ProcessState WindowsProcessHost::QueryState(DWORD* wait_error) const {
  if (wait_error != nullptr) {
    *wait_error = ERROR_SUCCESS;
  }

  if (process_ == nullptr) {
    return ProcessState::kNotStarted;
  }

  const DWORD result = WaitForSingleObject(process_, 0);

  if (result == WAIT_OBJECT_0) {
    return ProcessState::kExited;
  }

  if (result == WAIT_TIMEOUT) {
    return ProcessState::kRunning;
  }

  if (wait_error != nullptr) {
    *wait_error = GetLastError();
  }

  return ProcessState::kWaitFailed;
}

bool WindowsProcessHost::IsRunning() const {
  return QueryState() == ProcessState::kRunning;
}

DWORD WindowsProcessHost::process_id() const {
  return IsRunning() ? process_id_ : 0;
}

bool WindowsProcessHost::Start(
    const std::wstring& executable,
    const std::vector<std::wstring>& arguments,
    std::wstring* error) {
  SetError(error, L"");

  if (executable.empty()) {
    SetError(error, L"Executable path is empty.");
    return false;
  }

  const ProcessState current_state = QueryState();

  if (current_state == ProcessState::kRunning) {
    SetError(error, L"Process is already running.");
    return false;
  }

  if (current_state == ProcessState::kWaitFailed) {
    DWORD wait_error = ERROR_SUCCESS;
    QueryState(&wait_error);
    SetError(
        error,
        L"Cannot inspect existing process: " +
            FormatWindowsError(wait_error));
    return false;
  }

  CloseHandles();

  HANDLE job = CreateJobObjectW(nullptr, nullptr);
  if (job == nullptr) {
    SetSystemError(error, L"CreateJobObjectW failed");
    return false;
  }

  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = {};
  limits.BasicLimitInformation.LimitFlags =
      JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;

  if (!SetInformationJobObject(
          job,
          JobObjectExtendedLimitInformation,
          &limits,
          sizeof(limits))) {
    const DWORD code = GetLastError();
    CloseHandle(job);
    SetError(
        error,
        L"SetInformationJobObject failed: " +
            FormatWindowsError(code));
    return false;
  }

  const std::wstring command_line =
      BuildCommandLine(executable, arguments);
  std::vector<wchar_t> mutable_command =
      MakeMutableCommandLine(command_line);

  STARTUPINFOW startup = {};
  startup.cb = sizeof(startup);
  startup.dwFlags = STARTF_USESHOWWINDOW;
  startup.wShowWindow = SW_HIDE;

  PROCESS_INFORMATION process_info = {};

  const BOOL created = CreateProcessW(
      executable.c_str(),
      mutable_command.data(),
      nullptr,
      nullptr,
      FALSE,
      CREATE_SUSPENDED | CREATE_NEW_PROCESS_GROUP,
      nullptr,
      nullptr,
      &startup,
      &process_info);

  if (!created) {
    const DWORD code = GetLastError();
    CloseHandle(job);
    SetError(
        error,
        L"CreateProcessW failed: " + FormatWindowsError(code));
    return false;
  }

  if (!AssignProcessToJobObject(job, process_info.hProcess)) {
    const DWORD code = GetLastError();
    TerminateProcess(process_info.hProcess, code);
    WaitForSingleObject(process_info.hProcess, 5000);
    CloseHandle(process_info.hThread);
    CloseHandle(process_info.hProcess);
    CloseHandle(job);

    SetError(
        error,
        L"AssignProcessToJobObject failed: " +
            FormatWindowsError(code));
    return false;
  }

  const DWORD resume_result = ResumeThread(process_info.hThread);

  if (resume_result == static_cast<DWORD>(-1)) {
    const DWORD code = GetLastError();
    TerminateJobObject(job, code);
    WaitForSingleObject(process_info.hProcess, 5000);
    CloseHandle(process_info.hThread);
    CloseHandle(process_info.hProcess);
    CloseHandle(job);

    SetError(
        error,
        L"ResumeThread failed: " + FormatWindowsError(code));
    return false;
  }

  CloseHandle(process_info.hThread);

  job_ = job;
  process_ = process_info.hProcess;
  process_id_ = process_info.dwProcessId;

  return true;
}

bool WindowsProcessHost::Stop(
    std::wstring* error,
    DWORD timeout_ms) {
  SetError(error, L"");

  if (process_ == nullptr) {
    CloseHandles();
    return true;
  }

  DWORD wait_error = ERROR_SUCCESS;
  const ProcessState state = QueryState(&wait_error);

  if (state == ProcessState::kWaitFailed) {
    SetError(
        error,
        L"Cannot inspect process before stopping: " +
            FormatWindowsError(wait_error));
    return false;
  }

  if (state == ProcessState::kExited ||
      state == ProcessState::kNotStarted) {
    CloseHandles();
    return true;
  }

  if (process_id_ == 0) {
    SetError(error, L"Cannot stop process: process group ID is missing.");
    return false;
  }

  if (!SendCtrlBreak(process_id_, error)) {
    return false;
  }

  const DWORD wait_result = WaitForSingleObject(process_, timeout_ms);

  if (wait_result == WAIT_OBJECT_0) {
    CloseHandles();
    return true;
  }

  if (wait_result == WAIT_TIMEOUT) {
    SetError(
        error,
        L"Graceful process shutdown timed out. "
        L"Process handles remain open.");
    return false;
  }

  SetSystemError(error, L"WaitForSingleObject failed while stopping");
  return false;
}

bool WindowsProcessHost::RunAndWait(
    const std::wstring& executable,
    const std::vector<std::wstring>& arguments,
    DWORD timeout_ms,
    DWORD* exit_code,
    std::wstring* error) {
  if (exit_code != nullptr) {
    *exit_code = STILL_ACTIVE;
  }

  if (error != nullptr) {
    error->clear();
  }

  auto fail = [error](const std::wstring& message) {
    if (error != nullptr) {
      *error = message;
    }
    return false;
  };

  if (executable.empty()) {
    return fail(L"Executable path is empty.");
  }

  const std::wstring command =
      BuildCommandLine(executable, arguments);

  std::vector<wchar_t> mutable_command =
      MakeMutableCommandLine(command);

  if (mutable_command.empty()) {
    return fail(L"Failed to build process command line.");
  }

  HANDLE job = CreateJobObjectW(nullptr, nullptr);

  if (job == nullptr) {
    return fail(
        L"CreateJobObjectW failed: " +
        std::to_wstring(GetLastError()));
  }

  JOBOBJECT_EXTENDED_LIMIT_INFORMATION job_info{};
  job_info.BasicLimitInformation.LimitFlags =
      JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;

  if (!SetInformationJobObject(
          job,
          JobObjectExtendedLimitInformation,
          &job_info,
          sizeof(job_info))) {
    const DWORD code = GetLastError();
    CloseHandle(job);

    return fail(
        L"SetInformationJobObject failed: " +
        std::to_wstring(code));
  }

  STARTUPINFOW startup_info{};
  startup_info.cb = sizeof(startup_info);

  PROCESS_INFORMATION process_info{};

  const BOOL created = CreateProcessW(
      nullptr,
      mutable_command.data(),
      nullptr,
      nullptr,
      FALSE,
      CREATE_SUSPENDED | CREATE_NO_WINDOW,
      nullptr,
      nullptr,
      &startup_info,
      &process_info);

  if (!created) {
    const DWORD code = GetLastError();
    CloseHandle(job);

    return fail(
        L"CreateProcessW failed: " +
        std::to_wstring(code));
  }

  auto close_process_handles = [&]() {
    if (process_info.hThread != nullptr) {
      CloseHandle(process_info.hThread);
      process_info.hThread = nullptr;
    }

    if (process_info.hProcess != nullptr) {
      CloseHandle(process_info.hProcess);
      process_info.hProcess = nullptr;
    }
  };

  auto close_job = [&]() {
    if (job != nullptr) {
      if (CloseHandle(job)) {
        job = nullptr;
      }
    }
  };

  // При неудачном завершении не закрываем дескриптор процесса,
  // пока Windows не подтвердит его завершение.
  auto terminate_and_reap = [&](bool assigned_to_job, DWORD code) {
    std::wstring cleanup_detail;

    if (assigned_to_job) {
      if (!TerminateJobObject(job, code)) {
        const DWORD terminate_error = GetLastError();

        cleanup_detail =
            L"TerminateJobObject failed: " +
            std::to_wstring(terminate_error);

        // Закрытие Job Object активирует KILL_ON_JOB_CLOSE.
        close_job();
      }
    } else {
      if (!TerminateProcess(process_info.hProcess, code)) {
        const DWORD terminate_error = GetLastError();

        cleanup_detail =
            L"TerminateProcess failed: " +
            std::to_wstring(terminate_error);
      }
    }

    DWORD cleanup_wait =
        WaitForSingleObject(process_info.hProcess, 5000);

    // Если процесс в Job Object не завершился, закрываем Job,
    // чтобы задействовать KILL_ON_JOB_CLOSE, и ждём повторно.
    if (cleanup_wait != WAIT_OBJECT_0 &&
        assigned_to_job &&
        job != nullptr) {
      close_job();

      cleanup_wait =
          WaitForSingleObject(process_info.hProcess, 5000);
    }

    if (cleanup_wait == WAIT_OBJECT_0) {
      close_process_handles();
      close_job();
      return true;
    }

    if (cleanup_wait == WAIT_FAILED) {
      const DWORD wait_error = GetLastError();

      if (!cleanup_detail.empty()) {
        cleanup_detail += L"; ";
      }

      cleanup_detail +=
          L"Cleanup wait failed: " +
          std::to_wstring(wait_error);
    } else {
      if (!cleanup_detail.empty()) {
        cleanup_detail += L"; ";
      }

      cleanup_detail +=
          L"Process termination was not confirmed within the cleanup timeout.";
    }

    if (process_info.hThread != nullptr) {
      CloseHandle(process_info.hThread);
      process_info.hThread = nullptr;
    }

    close_job();

    // Намеренно оставляем hProcess открытым:
    // процесс ещё не подтвердил завершение.
    // Это исключает потерю дескриптора живого процесса.
    if (error != nullptr) {
      *error = cleanup_detail;
    }

    return false;
  };

  if (!AssignProcessToJobObject(job, process_info.hProcess)) {
    const DWORD code = GetLastError();

    const bool terminated =
        terminate_and_reap(false, code);

    std::wstring message =
        L"AssignProcessToJobObject failed: " +
        std::to_wstring(code);

    if (!terminated && error != nullptr && !error->empty()) {
      message += L"; ";
      message += *error;
    }

    return fail(message);
  }

  if (ResumeThread(process_info.hThread) == static_cast<DWORD>(-1)) {
    const DWORD code = GetLastError();

    const bool terminated =
        terminate_and_reap(true, code);

    std::wstring message =
        L"ResumeThread failed: " +
        std::to_wstring(code);

    if (!terminated && error != nullptr && !error->empty()) {
      message += L"; ";
      message += *error;
    }

    return fail(message);
  }

  CloseHandle(process_info.hThread);
  process_info.hThread = nullptr;

  const DWORD wait_result =
      WaitForSingleObject(process_info.hProcess, timeout_ms);

  if (wait_result == WAIT_TIMEOUT) {
    const bool terminated =
        terminate_and_reap(true, ERROR_TIMEOUT);

    std::wstring message = L"Process execution timed out.";

    if (!terminated && error != nullptr && !error->empty()) {
      message += L" ";
      message += *error;
    }

    return fail(message);
  }

  if (wait_result != WAIT_OBJECT_0) {
    const DWORD code = GetLastError();

    const bool terminated =
        terminate_and_reap(true, code);

    std::wstring message =
        L"WaitForSingleObject failed: " +
        std::to_wstring(code);

    if (!terminated && error != nullptr && !error->empty()) {
      message += L"; ";
      message += *error;
    }

    return fail(message);
  }

  DWORD actual_exit_code = 0;

  if (!GetExitCodeProcess(
          process_info.hProcess,
          &actual_exit_code)) {
    const DWORD code = GetLastError();

    // WAIT_OBJECT_0 уже подтвердил завершение процесса.
    close_process_handles();
    close_job();

    return fail(
        L"GetExitCodeProcess failed: " +
        std::to_wstring(code));
  }

  close_process_handles();
  close_job();

  if (exit_code != nullptr) {
    *exit_code = actual_exit_code;
  }

  return true;
}