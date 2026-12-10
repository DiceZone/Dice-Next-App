#include "crash_log.h"

#include <windows.h>
#include <shlobj.h>

#include <cstdio>
#include <filesystem>
#include <string>

namespace {

std::wstring log_path;
LPTOP_LEVEL_EXCEPTION_FILTER previous_filter = nullptr;

LONG WINAPI LogUnhandledException(EXCEPTION_POINTERS* exception) {
  if (exception != nullptr && exception->ExceptionRecord != nullptr) {
    HANDLE file = ::CreateFileW(log_path.c_str(), GENERIC_WRITE, FILE_SHARE_READ,
                                nullptr, CREATE_NEW, FILE_ATTRIBUTE_NORMAL,
                                nullptr);
    if (file != INVALID_HANDLE_VALUE) {
      const auto* record = exception->ExceptionRecord;
      char message[192];
      int length = std::snprintf(
          message, sizeof(message),
          "Unhandled Windows exception: 0x%08lX\r\nInstruction address: %p\r\n",
          record->ExceptionCode, record->ExceptionAddress);
      if (length > 0 && static_cast<size_t>(length) < sizeof(message)) {
        DWORD written;
        ::WriteFile(file, message, static_cast<DWORD>(length), &written, nullptr);
      }
      ::CloseHandle(file);
    }
  }
  return previous_filter ? previous_filter(exception) : EXCEPTION_CONTINUE_SEARCH;
}

}  // namespace

void InstallCrashLog() {
  PWSTR app_data = nullptr;
  if (FAILED(::SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr,
                                    &app_data))) {
    return;
  }
  // These components match the CompanyName and ProductName in Runner.rc,
  // which path_provider uses for Dart's application support directory.
  auto directory = std::filesystem::path(app_data) / L"zone.dice" /
                   L"dice_next_app" / L"error-logs";
  ::CoTaskMemFree(app_data);
  std::error_code error;
  std::filesystem::create_directories(directory, error);
  if (error) return;

  FILETIME time;
  ::GetSystemTimeAsFileTime(&time);
  ULARGE_INTEGER ticks;
  ticks.LowPart = time.dwLowDateTime;
  ticks.HighPart = time.dwHighDateTime;
  const auto milliseconds = (ticks.QuadPart - 116444736000000000ULL) / 10000;
  log_path = (directory / (L"native-windows-" + std::to_wstring(milliseconds) +
                           L"-" + std::to_wstring(::GetCurrentProcessId()) +
                           L".log"))
                 .wstring();
  previous_filter = ::SetUnhandledExceptionFilter(LogUnhandledException);
}
