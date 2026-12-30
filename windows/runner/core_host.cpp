#include "core_host.h"

#include <algorithm>
#include <cwctype>
#include <filesystem>
#include <vector>

#include "startup_entry.h"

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

bool IsCoreFolder(const std::filesystem::path& root) {
  std::error_code ec;
  return std::filesystem::is_regular_file(root / L"dice-next.exe", ec) &&
         std::filesystem::is_regular_file(root / L"app" / L"dice-next-core.exe",
                                          ec);
}

// This App's environment with |name| set to |value|, as CreateProcess takes it.
std::vector<wchar_t> EnvironmentWith(const std::wstring& name,
                                     const std::wstring& value) {
  std::vector<std::wstring> variables;
  if (wchar_t* block = ::GetEnvironmentStringsW()) {
    for (const wchar_t* entry = block; *entry; entry += ::wcslen(entry) + 1) {
      if (::_wcsnicmp(entry, name.c_str(), name.size()) != 0 ||
          entry[name.size()] != L'=') {
        variables.emplace_back(entry);
      }
    }
    ::FreeEnvironmentStringsW(block);
  }
  variables.push_back(name + L"=" + value);
  // The block has to be sorted by name.
  std::sort(variables.begin(), variables.end(),
            [](const std::wstring& a, const std::wstring& b) {
              return ::CompareStringOrdinal(a.c_str(), -1, b.c_str(), -1,
                                            TRUE) == CSTR_LESS_THAN;
            });
  std::vector<wchar_t> result;
  for (const auto& variable : variables) {
    result.insert(result.end(), variable.begin(), variable.end());
    result.push_back(L'\0');
  }
  result.push_back(L'\0');
  return result;
}

}  // namespace

CoreProcess::CoreProcess(std::wstring root, std::wstring stop_event_name)
    : root_(std::move(root)), stop_event_name_(std::move(stop_event_name)) {}

bool CoreProcess::Start() {
  std::lock_guard<std::mutex> op_lock(op_mutex_);
  return StartLocked();
}

bool CoreProcess::StartLocked() {
  if (closed_) return false;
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
  const std::filesystem::path root(root_);
  const std::filesystem::path launcher = root / L"dice-next.exe";
  if (!IsCoreFolder(root)) return false;

  std::error_code ec;
  // The core writes its real address here once it listens.
  std::filesystem::remove(root / L".panel-url", ec);

  HANDLE job = ::CreateJobObjectW(nullptr, nullptr);
  if (!job) return false;
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits{};
  limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  ::SetInformationJobObject(job, JobObjectExtendedLimitInformation, &limits,
                            sizeof(limits));

  HANDLE stop_event =
      ::CreateEventW(nullptr, TRUE, FALSE, stop_event_name_.c_str());
  if (!stop_event) {
    ::CloseHandle(job);
    return false;
  }
  // Ensure the named event starts unsignaled even if a previous handle briefly
  // lingered before closing.
  ::ResetEvent(stop_event);
  // Inherited by the launcher, the core and a core restarted after an update.
  // Passed to this core only: the others wait for events of their own.
  std::vector<wchar_t> environment =
      EnvironmentWith(L"DICENEXT_APP_STOP_EVENT", stop_event_name_);

  std::wstring command = L"\"" + launcher.wstring() + L"\"";
  std::vector<wchar_t> mutable_command(command.begin(), command.end());
  mutable_command.push_back(L'\0');
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process{};
  if (!::CreateProcessW(launcher.c_str(), mutable_command.data(), nullptr,
                        nullptr, FALSE,
                        CREATE_NO_WINDOW | CREATE_SUSPENDED |
                            CREATE_UNICODE_ENVIRONMENT,
                        environment.data(), root.c_str(), &startup,
                        &process)) {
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
  }
  return true;
}

bool CoreProcess::IsRunning() const {
  std::lock_guard<std::mutex> lock(state_mutex_);
  return CoreRunningLocked();
}

bool CoreProcess::CoreRunningLocked() const {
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

void CoreProcess::RequestStop() {
  std::lock_guard<std::mutex> lock(state_mutex_);
  if (stop_event_) ::SetEvent(stop_event_);
}

void CoreProcess::Stop(DWORD timeout_ms) {
  std::lock_guard<std::mutex> op_lock(op_mutex_);
  StopLocked(timeout_ms);
}

void CoreProcess::StopLocked(DWORD timeout_ms) {
  {
    std::lock_guard<std::mutex> lock(state_mutex_);
    if (!job_) return;
  }
  RequestStop();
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

bool CoreProcess::Restart(DWORD stop_timeout_ms) {
  std::lock_guard<std::mutex> op_lock(op_mutex_);
  StopLocked(stop_timeout_ms);
  return StartLocked();
}

CoreHost& CoreHost::Instance() {
  static CoreHost host;
  return host;
}

namespace {

constexpr char kMainCore[] = "main";

// Unique per App process and core.  Cores of any version read the name from
// their environment.
std::wstring StopEventName(const std::string& id) {
  std::wstring name =
      L"Local\\DiceNextAppStop-" + std::to_wstring(::GetCurrentProcessId());
  if (id != kMainCore) name += L"-" + std::wstring(id.begin(), id.end());
  return name;
}

}  // namespace

void CoreHost::StartWithApp() {
  std::vector<wchar_t> bundled(32768);
  const DWORD bundled_length = ::GetEnvironmentVariableW(
      L"DICENEXT_BUNDLED_CORE_DIR", bundled.data(),
      static_cast<DWORD>(bundled.size()));
  const std::filesystem::path root =
      bundled_length && bundled_length < bundled.size()
          ? std::filesystem::path(bundled.data())
          : ExecutableDirectory() / L"core";
  if (!IsCoreFolder(root)) return;
  startup_entry::Prepare(root);
  const auto core = std::make_shared<CoreProcess>(root.wstring(),
                                                  StopEventName(kMainCore));
  {
    std::lock_guard<std::mutex> lock(mutex_);
    cores_[kMainCore] = core;
  }
  std::error_code ec;
  if (!std::filesystem::exists(root / L".app-no-autostart", ec)) core->Start();
}

bool CoreHost::bundled() const {
  std::lock_guard<std::mutex> lock(mutex_);
  return cores_.count(kMainCore) != 0;
}

std::shared_ptr<CoreProcess> CoreHost::Find(const std::string& id,
                                            const std::wstring& root) {
  std::lock_guard<std::mutex> lock(mutex_);
  if (closing_) return nullptr;
  const auto found = cores_.find(id);
  if (found != cores_.end()) return found->second;
  if (id == kMainCore || id.empty() || root.empty() ||
      id.find_first_not_of("0123456789") != std::string::npos) {
    return nullptr;
  }
  const auto core = std::make_shared<CoreProcess>(root, StopEventName(id));
  cores_[id] = core;
  return core;
}

void CoreHost::StopAll(DWORD timeout_ms) {
  std::map<std::string, std::shared_ptr<CoreProcess>> cores;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    closing_ = true;
    cores = cores_;
  }
  const ULONGLONG deadline = ::GetTickCount64() + timeout_ms;
  for (const auto& [id, core] : cores) {
    core->Close();
    core->RequestStop();
  }
  // They shut down side by side; each wait only covers what is left.
  for (const auto& [id, core] : cores) {
    const ULONGLONG now = ::GetTickCount64();
    core->Stop(now < deadline ? static_cast<DWORD>(deadline - now) : 0);
  }
}
