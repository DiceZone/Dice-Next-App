#include "startup_entry.h"

#include <shellapi.h>

#include <optional>
#include <string>
#include <vector>

namespace {

constexpr wchar_t kRunKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kAppValue[] = L"DiceNextApp";
// A core that runs without the App.
constexpr wchar_t kCoreValue[] = L"DiceNext";

// The file the user starts: the single-file App unpacks this program elsewhere.
std::filesystem::path AppPath() {
  std::vector<wchar_t> buffer(32768);
  const DWORD size = static_cast<DWORD>(buffer.size());
  DWORD length =
      ::GetEnvironmentVariableW(L"DICENEXT_APP_LAUNCHER", buffer.data(), size);
  if (!length || length >= size) {
    length = ::GetModuleFileNameW(nullptr, buffer.data(), size);
  }
  if (!length || length >= size) return {};
  return std::wstring(buffer.data(), length);
}

std::wstring Command() {
  const std::string argument = startup_entry::kTrayArgument;
  return L"\"" + AppPath().wstring() + L"\" " +
         std::wstring(argument.begin(), argument.end());
}

// The program an entry starts.
std::optional<std::filesystem::path> EntryProgram(const wchar_t* name) {
  std::vector<wchar_t> buffer(32768);
  DWORD bytes = static_cast<DWORD>(buffer.size() * sizeof(wchar_t));
  if (::RegGetValueW(HKEY_CURRENT_USER, kRunKey, name, RRF_RT_REG_SZ, nullptr,
                     buffer.data(), &bytes) != ERROR_SUCCESS ||
      !buffer[0]) {
    return std::nullopt;
  }
  int count = 0;
  wchar_t** arguments = ::CommandLineToArgvW(buffer.data(), &count);
  if (!arguments) return std::nullopt;
  std::filesystem::path program = count ? arguments[0] : L"";
  ::LocalFree(arguments);
  return program;
}

bool SameText(const std::wstring& a, const std::wstring& b) {
  return ::CompareStringOrdinal(a.c_str(), -1, b.c_str(), -1, TRUE) ==
         CSTR_EQUAL;
}

bool IsWithin(const std::filesystem::path& path,
              const std::filesystem::path& folder) {
  const std::wstring prefix = folder.lexically_normal().wstring() + L"\\";
  return SameText(path.lexically_normal().wstring().substr(0, prefix.size()),
                  prefix);
}

bool Remove(const wchar_t* name) {
  const LSTATUS status =
      ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRunKey, name);
  return status == ERROR_SUCCESS || status == ERROR_FILE_NOT_FOUND;
}

}  // namespace

namespace startup_entry {

void Prepare(const std::filesystem::path& main_core) {
  ::SetEnvironmentVariableW(L"DICENEXT_APP_AUTOSTART", Command().c_str());

  std::error_code ec;
  const auto app = EntryProgram(kAppValue);
  if (app && !std::filesystem::exists(*app, ec)) SetEnabled(true);

  const auto core = EntryProgram(kCoreValue);
  if (core && (IsWithin(*core, main_core) ||
               IsWithin(*core, main_core.parent_path() / L"cores")) &&
      SetEnabled(true)) {
    Remove(kCoreValue);
  }
}

bool Enabled() {
  const auto program = EntryProgram(kAppValue);
  return program && SameText(program->wstring(), AppPath().wstring());
}

bool SetEnabled(bool enabled) {
  if (!enabled) return Remove(kAppValue);
  const std::wstring command = Command();
  return ::RegSetKeyValueW(
             HKEY_CURRENT_USER, kRunKey, kAppValue, REG_SZ, command.c_str(),
             static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t))) ==
         ERROR_SUCCESS;
}

}  // namespace startup_entry
