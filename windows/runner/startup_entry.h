#ifndef RUNNER_STARTUP_ENTRY_H_
#define RUNNER_STARTUP_ENTRY_H_

#include <windows.h>

#include <filesystem>

// Starting with Windows: the App has the entry, never a core.  The App then
// starts those of its cores that are set to start with it.  A core shows and
// changes the same entry for its web panel; it gets the command to write in
// DICENEXT_APP_AUTOSTART (server/src/platform/autostart_win.h).
namespace startup_entry {

// Passed by the entry: stay in the tray instead of opening the window.
inline constexpr char kTrayArgument[] = "--tray";

// Before the cores start: tells them about the entry, points it to this App
// when the App was moved, and takes over one that starts a core in |cores| by
// itself, written by earlier versions.
void Prepare(const std::filesystem::path& main_core);

bool Enabled();
bool SetEnabled(bool enabled);

}  // namespace startup_entry

#endif  // RUNNER_STARTUP_ENTRY_H_
