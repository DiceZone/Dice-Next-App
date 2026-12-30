#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <map>
#include <memory>
#include <string>

#include "win32_window.h"
#include "window_frame.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project,
                         FlutterWindow* settings_owner = nullptr);
  virtual ~FlutterWindow();

  // Keeps the window hidden until the user opens it from the tray.
  void set_start_in_tray(bool value) { start_in_tray_ = value; }

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // "dicenext/desktop": tray actions and the bundled core.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> settings_channel_;
  FlutterWindow* settings_owner_;
  std::unique_ptr<FlutterWindow> settings_window_;
  FlutterDesktopEngineRef engine_ = nullptr;
  FlutterDesktopViewControllerRef settings_view_ = nullptr;
  POINT settings_drag_offset_{};
  bool settings_drag_active_ = false;
  void RegisterSettingsChannel();
  std::optional<int64_t> OpenSettings();
  void ConfigureFrame();
  void BeginSettingsDrag(const flutter::EncodableValue* arguments);
  void UpdateSettingsDrag(HWND window);

  static LRESULT CALLBACK MainViewHitTest(HWND child, UINT message,
                                          WPARAM wparam, LPARAM lparam,
                                          UINT_PTR subclass_id, DWORD_PTR reference);
  int caption_leading_width_ = 0;
  bool window_maximized_ = false;
  WindowFrame frame_;
  // Set once the tray icon exists: the close button then hides the window.
  bool close_to_tray_ = false;
  bool start_in_tray_ = false;
  // Set by the tray's quit item: the next close really closes.
  bool quitting_ = false;
  // Calls to start or stop a core, answered once a thread has done it.
  std::map<WPARAM,
           std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>>
      core_results_;
  WPARAM last_core_request_ = 0;

  void ShowAndFocus();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
