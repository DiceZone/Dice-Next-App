#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "core_host.h"
#include "crash_log.h"
#include "flutter_window.h"
#include "startup_entry.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const auto tray_argument =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                startup_entry::kTrayArgument);
  const bool start_in_tray = tray_argument != command_line_arguments.end();
  if (start_in_tray) command_line_arguments.erase(tray_argument);

  // One App per user: a second start brings the running window forward.
  HANDLE single_instance =
      ::CreateMutexW(nullptr, TRUE, L"Local\\DiceNextApp.SingleInstance");
  if (single_instance && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND running = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Dice!Next");
    if (running && !start_in_tray) {
      ::ShowWindow(running, ::IsIconic(running) ? SW_RESTORE : SW_SHOW);
      ::SetForegroundWindow(running);
    }
    return EXIT_SUCCESS;
  }

  InstallCrashLog();

  // Start the bundled core first; the App waits for its address.
  CoreHost::Instance().StartWithApp();

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  // Avoid an ANGLE index-buffer crash in the Windows Impeller renderer.
  // The independent settings window inherits the same renderer choice.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);

#ifdef _DEBUG
  // Reproduce Windows GPU issues on different adapters without changing the
  // system's graphics settings.
  wchar_t high_performance[2]{};
  if (::GetEnvironmentVariableW(L"DICENEXT_DEBUG_HIGH_PERFORMANCE_GPU",
                                high_performance, 2) == 1 &&
      high_performance[0] == L'1') {
    project.set_gpu_preference(flutter::GpuPreference::HighPerformancePreference);
  }
#endif

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  window.set_start_in_tray(start_in_tray);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Dice!Next", origin, size)) {
    CoreHost::Instance().StopAll();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  CoreHost::Instance().StopAll();
  ::CoUninitialize();
  if (single_instance) ::CloseHandle(single_instance);
  return EXIT_SUCCESS;
}
