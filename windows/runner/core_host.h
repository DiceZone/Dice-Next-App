#ifndef RUNNER_CORE_HOST_H_
#define RUNNER_CORE_HOST_H_

#include <windows.h>

#include <atomic>
#include <map>
#include <memory>
#include <mutex>
#include <string>

// Runs one Dice!Next core.
//
// The core and everything it starts (the launcher, a core restarted after an
// update, protocol clients) run in a job object that is closed when the App
// exits, so no core outlives the App, even after a crash.  To stop it the App
// first signals a named event, and the core shuts down cleanly.
class CoreProcess {
 public:
  // |root| is the folder with dice-next.exe, which also holds the core's data.
  CoreProcess(std::wstring root, std::wstring stop_event_name);

  // Starts the core unless it runs already.  Returns whether it runs.
  bool Start();

  // Tells the core to stop without waiting for it.
  void RequestStop();

  // Asks the core to stop, waits up to |timeout_ms| for it to exit, then ends
  // whatever is left in the job.  Safe to call more than once.
  void Stop(DWORD timeout_ms = 15000);

  // Stops the core (if still alive) and starts a fresh one in a new job object.
  // Safe to call from a background thread.
  bool Restart(DWORD stop_timeout_ms = 10000);

  // Makes every later start fail, because the App is quitting.
  void Close() { closed_ = true; }

  // Whether the core process is currently alive in the job object.
  bool IsRunning() const;

  const std::wstring& root() const { return root_; }

 private:
  bool CoreRunningLocked() const;
  bool StartLocked();
  void StopLocked(DWORD timeout_ms);

  const std::wstring root_;
  const std::wstring stop_event_name_;
  std::atomic<bool> closed_{false};
  mutable std::mutex op_mutex_;
  mutable std::mutex state_mutex_;
  HANDLE job_ = nullptr;
  HANDLE stop_event_ = nullptr;
};

// The cores of this App: the one that ships next to it, in core\, and those
// the user added, in cores\.  The latter are looked after by Dart
// (lib/platform/bundled_core_host.dart), which passes their folder.
class CoreHost {
 public:
  static CoreHost& Instance();

  // Looks for the core next to the App and starts it, unless the user turned
  // that off (core\.app-no-autostart).
  void StartWithApp();

  // Whether this App installation ships with a core next to it.
  bool bundled() const;

  // The core |id|, "main" for the one next to the App.  An added core is known
  // from the first call that names its |root|.  Null for an unknown core and
  // while the App quits.
  std::shared_ptr<CoreProcess> Find(const std::string& id,
                                    const std::wstring& root = {});

  // Stops all cores at the same time.
  void StopAll(DWORD timeout_ms = 15000);

 private:
  CoreHost() = default;

  mutable std::mutex mutex_;
  std::map<std::string, std::shared_ptr<CoreProcess>> cores_;
  bool closing_ = false;
};

#endif  // RUNNER_CORE_HOST_H_
