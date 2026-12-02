#ifndef RUNNER_CORE_HOST_H_
#define RUNNER_CORE_HOST_H_

#include <windows.h>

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

  bool started() const { return job_ != nullptr; }
  const std::wstring& root() const { return root_; }

 private:
  CoreHost() = default;
  bool CoreRunning() const;

  HANDLE job_ = nullptr;
  HANDLE stop_event_ = nullptr;
  std::wstring root_;
};

#endif  // RUNNER_CORE_HOST_H_
