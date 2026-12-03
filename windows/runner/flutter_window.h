#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/encodable_value.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project,
                         FlutterWindow* settings_owner = nullptr);
  virtual ~FlutterWindow();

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
  flutter::EncodableValue settings_request_;
  POINT settings_drag_offset_{};
  bool settings_drag_active_ = false;
  SIZE settings_region_size_{};
  UINT settings_region_dpi_ = 0;
  void RegisterSettingsChannel();
  bool OpenSettings(const flutter::EncodableMap& request);
  void BeginSettingsDrag(const flutter::EncodableValue* arguments);
  void UpdateSettingsDrag(HWND window);
  void UpdateSettingsRegion(HWND window);

  // Set once the tray icon exists: the close button then hides the window.
  bool close_to_tray_ = false;
  // Set by the tray's quit item: the next close really closes.
  bool quitting_ = false;

  void ShowAndFocus();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
