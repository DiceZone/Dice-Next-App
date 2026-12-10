#ifndef RUNNER_CORE_HOST_H_
#define RUNNER_CORE_HOST_H_

#include <windows.h>

#include <mutex>
#include <string>

// Runs the Dice!Next core that ships next to the App, in core\.
//
// The core and everything it starts (the launcher, a core restarted after an
// update, protocol clients) run in a job object that is closed when the App
// exits, so no core outlives the App, even after a crash.  On a normal quit
// the App first signals a named event, and the core shuts down cleanly.
class CoreHost {
 public:
  static CoreHost& Instance();

  // Starts core\dice-next.exe when the package contains it.  Returns whether
  // a core was started.
  bool Start();

  // Asks the core to stop, waits up to |timeout_ms| for it to exit, then ends
  // whatever is left in the job.  Safe to call more than once.
  void Stop(DWORD timeout_ms = 15000);

  // Stops any running core instance (if still alive) and starts a fresh one
  // in a new job object. Safe to call from a background thread.
  bool Restart(DWORD stop_timeout_ms = 10000);

  // Whether the bundled core process is currently alive in the job object.
  bool IsRunning() const;

  // Whether this App installation ships with a bundled core next to it.
  bool bundled() const;

  bool started() const;
  std::wstring root() const;

 private:
  CoreHost() = default;
  bool CoreRunningLocked() const;
  bool StartLocked();
  void StopLocked(DWORD timeout_ms);

  mutable std::mutex op_mutex_;
  mutable std::mutex state_mutex_;
  HANDLE job_ = nullptr;
  HANDLE stop_event_ = nullptr;
  std::wstring root_;
  bool bundled_ = false;
};

#endif  // RUNNER_CORE_HOST_H_
