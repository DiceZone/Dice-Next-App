#include "core_host.h"

#include <algorithm>
#include <cwctype>
#include <filesystem>
#include <vector>

namespace {

std::filesystem::path ExecutableDirectory() {
  std::vector<wchar_t> buffer(32768);
  const DWORD length = ::GetModuleFileNameW(
      nullptr, buffer.data(), static_cast<DWORD>(buffer.size()));
  if (length == 0 || length >= buffer.size()) return {};
  return std::filesystem::path(std::wstring(buffer.data(), length))
      .parent_path();
}

std::wstring Lower(std::wstring value) {
  std::transform(value.begin(), value.end(), value.begin(), ::towlower);
  return value;
}

}  // namespace

CoreHost& CoreHost::Instance() {
  static CoreHost host;
  return host;
}

bool CoreHost::Start() {
  std::lock_guard<std::mutex> op_lock(op_mutex_);
  return StartLocked();
}

bool CoreHost::StartLocked() {
  {
    std::lock_guard<std::mutex> lock(state_mutex_);
    if (job_) {
      if (CoreRunningLocked()) return true;
      // The previous core exited or crashed; clean up the empty job so a fresh
      // instance can be started cleanly.
      ::CloseHandle(job_);
      ::CloseHandle(stop_event_);
      job_ = nullptr;
      stop_event_ = nullptr;
    }
  }
  std::vector<wchar_t> bundled(32768);
  const DWORD bundled_length = ::GetEnvironmentVariableW(
      L"DICENEXT_BUNDLED_CORE_DIR", bundled.data(),
      static_cast<DWORD>(bundled.size()));
  const std::filesystem::path root =
      bundled_length && bundled_length < bundled.size()
          ? std::filesystem::path(bundled.data())
          : ExecutableDirectory() / L"core";
  const std::filesystem::path launcher = root / L"dice-next.exe";
  std::error_code ec;
  if (!std::filesystem::is_regular_file(launcher, ec) ||
      !std::filesystem::is_regular_file(root / L"app" / L"dice-next-core.exe",
                                        ec)) {
    return false;
  }

  {
    std::lock_guard<std::mutex> lock(state_mutex_);
    bundled_ = true;
    root_ = root.wstring();
  }

  // The core writes its real address here once it listens.
  std::filesystem::remove(root / L".panel-url", ec);

  HANDLE job = ::CreateJobObjectW(nullptr, nullptr);
  if (!job) return false;
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
  limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  ::SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits,
                            sizeof(limits));

  const std::wstring event_name =
      L"Local\\DiceNextAppStop-" + std::to_wstring(::GetCurrentProcessId());
  HANDLE stop_event = ::CreateEventW(nullptr, TRUE, FALSE, event_name.c_str());
  if (!stop_event) {
    ::CloseHandle(job);
    return false;
  }
  // Ensure the named event starts unsignaled even if a previous handle briefly
  // lingered before closing.
  ::ResetEvent(stop_event);
  // Inherited by the launcher, the core and a core restarted after an update.
  ::SetEnvironmentVariableW(L"DICENEXT_APP_STOP_EVENT", event_name.c_str());

  std::wstring command = L"\"" + launcher.wstring() + L"\"";
  std::vector<wchar_t> mutable_command(command.begin(), command.end());
  mutable_command.push_back(L'\0');
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process{};
  if (!::CreateProcessW(launcher.c_str(), mutable_command.data(), nullptr,
                        nullptr, FALSE, CREATE_NO_WINDOW | CREATE_SUSPENDED,
                        nullptr, root.c_str(), &startup, &process)) {
    ::CloseHandle(stop_event);
    ::CloseHandle(job);
    return false;
  }
  ::AssignProcessToJobObject(job, process.hProcess);
  ::ResumeThread(process.hThread);
  ::CloseHandle(process.hThread);
  ::CloseHandle(process.hProcess);

  {
    std::lock_guard<std::mutex> lock(state_mutex_);
    job_ = job;
    stop_event_ = stop_event;
    root_ = root.wstring();
    bundled_ = true;
  }
  return true;
}

bool CoreHost::IsRunning() const {
  std::lock_guard<std::mutex> lock(state_mutex_);
  return CoreRunningLocked();
}

bool CoreHost::bundled() const {
  std::lock_guard<std::mutex> lock(state_mutex_);
  return bundled_;
}

bool CoreHost::started() const {
  std::lock_guard<std::mutex> lock(state_mutex_);
  return job_ != nullptr;
}

std::wstring CoreHost::root() const {
  std::lock_guard<std::mutex> lock(state_mutex_);
  return root_;
}

bool CoreHost::CoreRunningLocked() const {
  if (!job_) return false;
  std::vector<char> buffer(sizeof(JOBOBJECT_BASIC_PROCESS_ID_LIST) +
                           sizeof(ULONG_PTR) * 1024);
  auto* list = reinterpret_cast<JOBOBJECT_BASIC_PROCESS_ID_LIST*>(buffer.data());
  if (!::QueryInformationJobObject(job_, JobObjectBasicProcessIdList, list,
                                   static_cast<DWORD>(buffer.size()),
                                   nullptr)) {
    return false;
  }
  for (DWORD i = 0; i < list->NumberOfProcessIdsInList; ++i) {
    HANDLE process =
        ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE,
                      static_cast<DWORD>(list->ProcessIdList[i]));
    if (!process) continue;
    wchar_t path[MAX_PATH * 4];
    DWORD size = static_cast<DWORD>(std::size(path));
    const bool named = ::QueryFullProcessImageNameW(process, 0, path, &size);
    ::CloseHandle(process);
    if (!named) continue;
    const std::wstring name =
        Lower(std::filesystem::path(std::wstring(path, size)).filename());
    if (name == L"dice-next-core.exe" || name == L"dice-next.exe") return true;
  }
  return false;
}

void CoreHost::Stop(DWORD timeout_ms) {
  std::lock_guard<std::mutex> op_lock(op_mutex_);
  StopLocked(timeout_ms);
}

void CoreHost::StopLocked(DWORD timeout_ms) {
  HANDLE stop_event = nullptr;
  {
    std::lock_guard<std::mutex> lock(state_mutex_);
    if (!job_) return;
    stop_event = stop_event_;
  }
  if (stop_event) ::SetEvent(stop_event);
  const ULONGLONG deadline = ::GetTickCount64() + timeout_ms;
  while (IsRunning() && ::GetTickCount64() < deadline) ::Sleep(100);
  // Ends protocol clients the core left behind, or a core that did not stop.
  std::lock_guard<std::mutex> lock(state_mutex_);
  if (job_) {
    ::CloseHandle(job_);
    job_ = nullptr;
  }
  if (stop_event_) {
    ::CloseHandle(stop_event_);
    stop_event_ = nullptr;
  }
}

bool CoreHost::Restart(DWORD stop_timeout_ms) {
  std::lock_guard<std::mutex> op_lock(op_mutex_);
  StopLocked(stop_timeout_ms);
  return StartLocked();
}
