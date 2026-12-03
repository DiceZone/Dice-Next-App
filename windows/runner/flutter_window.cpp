#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cmath>
#include <optional>
#include <string>

#include "core_host.h"
#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr int kSettingsCornerRadius = 12;

std::string Utf8(const std::wstring& text) {
  if (text.empty()) return {};
  const int size = ::WideCharToMultiByte(CP_UTF8, 0, text.c_str(),
                                         static_cast<int>(text.size()), nullptr,
                                         0, nullptr, nullptr);
  std::string out(size, '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, text.c_str(), static_cast<int>(text.size()),
                        out.data(), size, nullptr, nullptr);
  return out;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             FlutterWindow* settings_owner)
    : project_(project), settings_owner_(settings_owner) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  RegisterSettingsChannel();

  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "dicenext/desktop",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const std::string& method = call.method_name();
        if (method == "coreInfo") {
          const CoreHost& host = CoreHost::Instance();
          flutter::EncodableMap info;
          info[flutter::EncodableValue("bundled")] =
              flutter::EncodableValue(host.started());
          info[flutter::EncodableValue("root")] =
              flutter::EncodableValue(Utf8(host.root()));
          result->Success(flutter::EncodableValue(info));
        } else if (method == "setCloseToTray") {
          const auto* on = std::get_if<bool>(call.arguments());
          close_to_tray_ = on && *on;
          result->Success();
        } else if (method == "show") {
          ShowAndFocus();
          result->Success();
        } else if (method == "quit") {
          quitting_ = true;
          result->Success();
          // Closed from the message loop, not from inside this callback.
          ::PostMessage(GetHandle(), WM_CLOSE, 0, 0);
        } else {
          result->NotImplemented();
        }
      });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  if (settings_owner_) UpdateSettingsRegion(GetHandle());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (settings_owner_) ShowAndFocus();
    else Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::ShowAndFocus() {
  HWND window = GetHandle();
  if (!window) return;
  ::ShowWindow(window, ::IsIconic(window) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(window);
}

void FlutterWindow::RegisterSettingsChannel() {
  settings_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "zone.dice.dicenext/windows_settings",
          &flutter::StandardMethodCodec::GetInstance());
  settings_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (!settings_owner_ && call.method_name() == "open") {
      const auto* request = std::get_if<flutter::EncodableMap>(call.arguments());
      result->Success(flutter::EncodableValue(request && OpenSettings(*request)));
    } else if (call.method_name() == "close") {
      auto* window = settings_owner_ ? this : settings_window_.get();
      if (window && window->GetHandle()) ::PostMessageW(window->GetHandle(), WM_CLOSE, 0, 0);
      result->Success();
    } else if (settings_owner_ && call.method_name() == "request") {
      result->Success(settings_owner_->settings_request_);
    } else if (settings_owner_ && call.method_name() == "dragStart") {
      BeginSettingsDrag(call.arguments());
      result->Success();
    } else if (settings_owner_ && call.method_name() == "dragMove") {
      UpdateSettingsDrag(GetHandle());
      result->Success();
    } else if (settings_owner_ && call.method_name() == "dragEnd") {
      settings_drag_active_ = false;
      result->Success();
    } else {
      result->NotImplemented();
    }
  });
}

bool FlutterWindow::OpenSettings(const flutter::EncodableMap& request) {
  const auto it = request.find(flutter::EncodableValue("replace"));
  const auto* replace = it == request.end() ? nullptr : std::get_if<bool>(&it->second);
  if (settings_window_ && settings_window_->GetHandle()) {
    if (replace && *replace) {
      settings_request_ = flutter::EncodableValue(request);
      settings_window_->settings_channel_->InvokeMethod(
          "requestChanged", std::make_unique<flutter::EncodableValue>(settings_request_));
    }
    settings_window_->ShowAndFocus();
    return true;
  }
  settings_request_ = flutter::EncodableValue(request);
  flutter::DartProject settings_project = project_;
  settings_project.set_dart_entrypoint_arguments({"--settings-window"});
  settings_project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);
  settings_window_ = std::make_unique<FlutterWindow>(settings_project, this);
  if (!settings_window_->Create(L"Dice!Next Settings", Point(0, 0),
                                Size(900, 640), GetHandle(), true)) {
    settings_window_.reset();
    return false;
  }
  RECT parent, panel;
  if (::GetWindowRect(GetHandle(), &parent) &&
      ::GetWindowRect(settings_window_->GetHandle(), &panel)) {
    ::SetWindowPos(settings_window_->GetHandle(), nullptr,
                   parent.left + ((parent.right - parent.left) - (panel.right - panel.left)) / 2,
                   parent.top + ((parent.bottom - parent.top) - (panel.bottom - panel.top)) / 2,
                   0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
  }
  return true;
}

void FlutterWindow::BeginSettingsDrag(const flutter::EncodableValue* arguments) {
  settings_drag_active_ = false;
  const auto* offset = std::get_if<flutter::EncodableList>(arguments);
  if (!GetHandle() || !offset || offset->size() != 2) return;
  const auto* x = std::get_if<double>(&(*offset)[0]);
  const auto* y = std::get_if<double>(&(*offset)[1]);
  if (!x || !y || !std::isfinite(*x) || !std::isfinite(*y)) return;
  const auto dpi = ::GetDpiForWindow(GetHandle());
  const double scale = dpi ? static_cast<double>(dpi) / 96.0 : 1.0;
  settings_drag_offset_ = {std::lround(*x * scale), std::lround(*y * scale)};
  settings_drag_active_ = true;
}

void FlutterWindow::UpdateSettingsDrag(HWND window) {
  POINT cursor;
  RECT bounds;
  if (!settings_drag_active_ || !window || !::GetCursorPos(&cursor) ||
      !::GetWindowRect(window, &bounds)) return;
  const int x = cursor.x - settings_drag_offset_.x;
  const int y = cursor.y - settings_drag_offset_.y;
  if (x != bounds.left || y != bounds.top) {
    ::SetWindowPos(window, nullptr, x, y, 0, 0,
                   SWP_NOZORDER | SWP_NOSIZE | SWP_NOACTIVATE);
  }
  ::SetCursor(::LoadCursor(nullptr, IDC_ARROW));
}

void FlutterWindow::UpdateSettingsRegion(HWND window) {
  RECT bounds;
  if (!::GetWindowRect(window, &bounds)) return;
  const SIZE size{bounds.right - bounds.left, bounds.bottom - bounds.top};
  const UINT dpi = ::GetDpiForWindow(window);
  if (size.cx == settings_region_size_.cx && size.cy == settings_region_size_.cy &&
      dpi == settings_region_dpi_) return;
  const int diameter = ::MulDiv(kSettingsCornerRadius * 2, dpi ? dpi : 96, 96);
  HRGN region = ::CreateRoundRectRgn(0, 0, size.cx, size.cy, diameter, diameter);
  if (!region) return;
  settings_region_size_ = size;
  settings_region_dpi_ = dpi;
  if (!::SetWindowRgn(window, region, TRUE)) {
    ::DeleteObject(region);
    settings_region_size_ = {};
    settings_region_dpi_ = 0;
  }
}

void FlutterWindow::OnDestroy() {
  settings_drag_active_ = false;
  if (settings_owner_ && settings_channel_ && settings_owner_->settings_channel_) {
    settings_owner_->settings_channel_->InvokeMethod("closed", nullptr);
  }
  settings_channel_.reset();
  settings_window_.reset();
  channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_ACTIVATE:
      // An owned window can't fall behind its owner. Keep the settings view
      // alive and hide it until the user opens Settings again.
      if (LOWORD(wparam) != WA_INACTIVE && settings_window_) {
        HWND settings = settings_window_->GetHandle();
        if (settings && ::IsWindowVisible(settings)) {
          ::ShowWindow(settings, SW_HIDE);
        }
      }
      break;
    case WM_SIZE:
      if (settings_owner_) UpdateSettingsRegion(hwnd);
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_CLOSE:
      // The close button keeps the App and its core running in the tray.
      if (close_to_tray_ && !quitting_) {
        ::ShowWindow(hwnd, SW_HIDE);
        return 0;
      }
      break;
    case WM_ENDSESSION:
      // Windows is signing out or shutting down: let the core save and stop.
      if (wparam) CoreHost::Instance().Stop(5000);
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
