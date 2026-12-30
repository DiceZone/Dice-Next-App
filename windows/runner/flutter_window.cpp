#include "flutter_window.h"

#include <commctrl.h>
#include <dxgi.h>
#include <flutter/standard_method_codec.h>
#include <shobjidl.h>
#include <windowsx.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdint>
#include <optional>
#include <string>
#include <thread>

#include "core_host.h"
#include "flutter/generated_plugin_registrant.h"
#include "startup_entry.h"
#include "utils.h"

namespace {

// These logical dimensions match WindowsCaptionBar in Flutter.
constexpr int kTitleBarHeight = 38;
constexpr int kTitleBarControlsWidth = 3 * 44;
constexpr UINT kMsgCoreDone = WM_APP + 42;
// These two exports are part of the pinned Flutter Windows multi-view ABI.
struct ViewControllerProperties {
  int width;
  int height;
};

using EngineForId = FlutterDesktopEngineRef (*)(int64_t);
using CreateViewController = FlutterDesktopViewControllerRef (*)(
    FlutterDesktopEngineRef, const ViewControllerProperties*);

constexpr UINT kNcUahDrawCaption = 0x00AE;
constexpr UINT kNcUahDrawFrame = 0x00AF;

LRESULT MainFrameHitTest(HWND window, LPARAM location, int leading_width) {
  RECT client;
  if (!window || !::GetClientRect(window, &client)) return HTCLIENT;
  POINT point{GET_X_LPARAM(location), GET_Y_LPARAM(location)};
  ::ScreenToClient(window, &point);
  const UINT dpi = ::GetDpiForWindow(window);
  if (!::IsZoomed(window)) {
    const int padding = ::GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
    const int horizontal = ::GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi) + padding;
    const int vertical = ::GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) + padding;
    const bool left = point.x < horizontal;
    const bool right = point.x >= client.right - horizontal;
    const bool top = point.y < vertical;
    const bool bottom = point.y >= client.bottom - vertical;
    if (top) return left ? HTTOPLEFT : right ? HTTOPRIGHT : HTTOP;
    if (bottom) return left ? HTBOTTOMLEFT : right ? HTBOTTOMRIGHT : HTBOTTOM;
    if (left) return HTLEFT;
    if (right) return HTRIGHT;
  }
  const int height = ::MulDiv(kTitleBarHeight, dpi, 96);
  const int controls_width = ::MulDiv(kTitleBarControlsWidth, dpi, 96);
  if (point.y >= 0 && point.y < height &&
      point.x >= ::MulDiv(leading_width, dpi, 96) &&
      point.x < client.right - controls_width) {
    return HTCAPTION;
  }
  return HTCLIENT;
}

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

flutter::EncodableMap HardwareInfo() {
  using Value = flutter::EncodableValue;
  flutter::EncodableMap fields;
  MEMORYSTATUSEX memory{};
  memory.dwLength = sizeof(memory);
  if (::GlobalMemoryStatusEx(&memory)) {
    fields[Value("ramBytes")] = Value(static_cast<int64_t>(memory.ullTotalPhys));
    fields[Value("availableBytes")] = Value(static_cast<int64_t>(memory.ullAvailPhys));
  }
  auto read = [&](const char* key, const wchar_t* subkey, const wchar_t* name) {
    wchar_t text[512]{};
    DWORD size = sizeof(text);
    if (::RegGetValueW(HKEY_LOCAL_MACHINE, subkey, name, RRF_RT_REG_SZ, nullptr,
                       text, &size) == ERROR_SUCCESS) {
      fields[Value(key)] = Value(Utf8(text));
    }
  };
  const auto bios = L"HARDWARE\\DESCRIPTION\\System\\BIOS";
  read("manufacturer", bios, L"SystemManufacturer");
  read("model", bios, L"SystemProductName");
  read("board", bios, L"BaseBoardProduct");
  read("cpu", L"HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0",
       L"ProcessorNameString");
  DISPLAY_DEVICEW display{};
  display.cb = sizeof(display);
  for (DWORD i = 0; ::EnumDisplayDevicesW(nullptr, i, &display, 0); ++i) {
    if (!(display.StateFlags & DISPLAY_DEVICE_PRIMARY_DEVICE)) continue;
    fields[Value("gpu")] = Value(Utf8(display.DeviceString));
    break;
  }
  return fields;
}

std::wstring Utf16(const std::string& text) {
  if (text.empty()) return {};
  const int length = static_cast<int>(text.size());
  const int size = ::MultiByteToWideChar(CP_UTF8, 0, text.data(), length, nullptr, 0);
  std::wstring out(size, L'\0');
  if (size > 0) ::MultiByteToWideChar(CP_UTF8, 0, text.data(), length, out.data(), size);
  return out;
}

// The string |key| of a call whose arguments are a map, or an empty one.
std::string StringArgument(
    const flutter::MethodCall<flutter::EncodableValue>& call, const char* key) {
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  if (!args) return {};
  const auto found = args->find(flutter::EncodableValue(key));
  const auto* text = found == args->end()
                         ? nullptr
                         : std::get_if<std::string>(&found->second);
  return text ? *text : std::string();
}

HRESULT PickLocalFile(HWND owner, const std::string& title,
                      const std::string& filter_pattern, std::string* path) {
  Microsoft::WRL::ComPtr<IFileOpenDialog> dialog;
  HRESULT hr = ::CoCreateInstance(__uuidof(FileOpenDialog), nullptr,
                                   CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog));
  if (FAILED(hr)) return hr;

  FILEOPENDIALOGOPTIONS options;
  hr = dialog->GetOptions(&options);
  if (SUCCEEDED(hr)) hr = dialog->SetOptions(options | FOS_FORCEFILESYSTEM);
  if (FAILED(hr)) return hr;

  const auto wide_title = Utf16(title);
  if (!wide_title.empty()) dialog->SetTitle(wide_title.c_str());
  const auto wide_filter = Utf16(filter_pattern);
  if (!wide_filter.empty()) {
    const COMDLG_FILTERSPEC filter{wide_title.c_str(), wide_filter.c_str()};
    hr = dialog->SetFileTypes(1, &filter);
    if (FAILED(hr)) return hr;
  }

  hr = dialog->Show(owner);
  if (FAILED(hr)) return hr;
  Microsoft::WRL::ComPtr<IShellItem> file;
  hr = dialog->GetResult(&file);
  if (FAILED(hr)) return hr;
  PWSTR wide_path = nullptr;
  hr = file->GetDisplayName(SIGDN_FILESYSPATH, &wide_path);
  if (SUCCEEDED(hr)) *path = Utf8FromUtf16(wide_path);
  ::CoTaskMemFree(wide_path);
  return hr;
}

}  // namespace

LRESULT CALLBACK FlutterWindow::MainViewHitTest(
    HWND child, UINT message, WPARAM wparam, LPARAM lparam, UINT_PTR subclass_id,
    DWORD_PTR reference) {
  auto* window = reinterpret_cast<FlutterWindow*>(reference);
  if (message == WM_NCHITTEST &&
      MainFrameHitTest(window->GetHandle(), lparam,
                       window->caption_leading_width_) != HTCLIENT) {
    return HTTRANSPARENT;
  }
  if (message == WM_NCDESTROY) {
    ::RemoveWindowSubclass(child, MainViewHitTest, subclass_id);
  }
  return ::DefSubclassProc(child, message, wparam, lparam);
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             FlutterWindow* settings_owner)
    : project_(project), settings_owner_(settings_owner) {}

FlutterWindow::~FlutterWindow() { Destroy(); }

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();
  if (settings_owner_) {
    HMODULE flutter = ::GetModuleHandleW(L"flutter_windows.dll");
    const auto create_view = reinterpret_cast<CreateViewController>(
        ::GetProcAddress(flutter, "FlutterDesktopEngineCreateViewController"));
    if (!create_view || !settings_owner_->engine_) return false;
    const ViewControllerProperties properties{frame.right - frame.left,
                                               frame.bottom - frame.top};
    settings_view_ = create_view(settings_owner_->engine_, &properties);
    if (!settings_view_) return false;
    SetChildContent(FlutterDesktopViewGetHWND(
        FlutterDesktopViewControllerGetView(settings_view_)));
    ConfigureFrame();
    return true;
  }

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
#ifdef _DEBUG
  Microsoft::WRL::ComPtr<IDXGIAdapter> adapter;
  DXGI_ADAPTER_DESC graphics{};
  if (flutter_controller_->engine()->GetGraphicsAdapter(adapter.GetAddressOf()) &&
      SUCCEEDED(adapter->GetDesc(&graphics))) {
    std::fprintf(stderr, "Dice!Next graphics adapter: %s\n",
                 Utf8FromUtf16(graphics.Description).c_str());
  }
#endif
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
        if (method == "hardwareInfo") {
          result->Success(flutter::EncodableValue(HardwareInfo()));
        } else if (method == "coreInfo") {
          CoreHost& host = CoreHost::Instance();
          const auto core = host.Find(StringArgument(call, "id"));
          flutter::EncodableMap info;
          info[flutter::EncodableValue("bundled")] =
              flutter::EncodableValue(host.bundled());
          info[flutter::EncodableValue("running")] =
              flutter::EncodableValue(core && core->IsRunning());
          info[flutter::EncodableValue("root")] = flutter::EncodableValue(
              core ? Utf8(core->root()) : std::string());
          result->Success(flutter::EncodableValue(info));
        } else if (method == "startCore" || method == "stopCore" ||
                   method == "restartCore") {
          auto core =
              CoreHost::Instance().Find(StringArgument(call, "id"),
                                        Utf16(StringArgument(call, "root")));
          if (!core) {
            result->Success(flutter::EncodableValue(false));
            return;
          }
          const WPARAM request = ++last_core_request_;
          core_results_[request] = std::move(result);
          HWND hwnd = GetHandle();
          std::thread([hwnd, core, method, request]() {
            bool ok = true;
            if (method == "startCore") {
              ok = core->Start();
            } else if (method == "restartCore") {
              ok = core->Restart();
            } else {
              core->Stop();
            }
            ::PostMessageW(hwnd, kMsgCoreDone, request, ok ? 1 : 0);
          }).detach();
        } else if (method == "setFrameStyle" ||
                   method == "setSettingsFrameStyle") {
          auto* window =
              method == "setFrameStyle" ? this : settings_window_.get();
          const auto* style = std::get_if<flutter::EncodableMap>(call.arguments());
          if (window && style) {
            const auto radius_arg = style->find(flutter::EncodableValue("radius"));
            const auto colors_arg = style->find(flutter::EncodableValue("colors"));
            const auto* radius = radius_arg == style->end()
                                     ? nullptr
                                     : std::get_if<double>(&radius_arg->second);
            const auto* args = colors_arg == style->end()
                                   ? nullptr
                                   : std::get_if<flutter::EncodableList>(&colors_arg->second);
            if (!radius || !std::isfinite(*radius) || !args || args->size() != 5) {
              result->Error("invalid-frame-style", "Expected radius and five colors");
              return;
            }
            std::array<uint32_t, 5> colors;
            for (size_t i = 0; i < colors.size(); ++i) {
              if (!std::holds_alternative<int32_t>((*args)[i]) &&
                  !std::holds_alternative<int64_t>((*args)[i])) {
                result->Error("invalid-frame-colors", "Expected ARGB integers");
                return;
              }
              colors[i] = static_cast<uint32_t>((*args)[i].LongValue());
            }
            window->frame_.SetStyle(*radius, colors);
          }
          result->Success();
        } else if (method == "setCloseToTray") {
          const auto* on = std::get_if<bool>(call.arguments());
          close_to_tray_ = on && *on;
          // There is no icon to open the window from.
          if (!close_to_tray_ && start_in_tray_) ShowAndFocus();
          result->Success();
        } else if (method == "startsWithWindows") {
          result->Success(flutter::EncodableValue(startup_entry::Enabled()));
        } else if (method == "setStartsWithWindows") {
          const auto* on = std::get_if<bool>(call.arguments());
          result->Success(flutter::EncodableValue(
              startup_entry::SetEnabled(on && *on)));
        } else if (method == "show") {
          ShowAndFocus();
          result->Success();
        } else if (!settings_owner_ && method == "isWindowMaximized") {
          result->Success(flutter::EncodableValue(::IsZoomed(GetHandle()) != FALSE));
        } else if (!settings_owner_ && method == "setCaptionLeadingWidth") {
          const auto* width = std::get_if<int32_t>(call.arguments());
          caption_leading_width_ = width ? std::clamp(*width, 0, 1000) : 0;
          result->Success();
        } else if (!settings_owner_ && method == "minimizeWindow") {
          ::PostMessageW(GetHandle(), WM_SYSCOMMAND, SC_MINIMIZE, 0);
          result->Success();
        } else if (!settings_owner_ && method == "toggleWindowMaximized") {
          ::PostMessageW(GetHandle(), WM_SYSCOMMAND,
                         ::IsZoomed(GetHandle()) ? SC_RESTORE : SC_MAXIMIZE, 0);
          result->Success();
        } else if (!settings_owner_ && method == "closeWindow") {
          ::PostMessageW(GetHandle(), WM_CLOSE, 0, 0);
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
  HWND child = flutter_controller_->view()->GetNativeWindow();
  SetChildContent(child);
  // Let Win32 handle drag and resize through the Flutter child HWND.
  ::SetWindowSubclass(child, MainViewHitTest, 1,
                      reinterpret_cast<DWORD_PTR>(this));
  ConfigureFrame();

  flutter_controller_->engine()->SetNextFrameCallback([this]() {
    if (!start_in_tray_) Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::ConfigureFrame() {
  frame_.Attach(GetHandle(), settings_owner_ != nullptr);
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
    const auto& method = call.method_name();
    if (method == "mainViewId") {
      HMODULE flutter = ::GetModuleHandleW(L"flutter_windows.dll");
      const auto engine_for_id = reinterpret_cast<EngineForId>(
          ::GetProcAddress(flutter, "FlutterDesktopEngineForId"));
      const auto* id = std::get_if<int64_t>(call.arguments());
      if (engine_for_id && id) engine_ = engine_for_id(*id);
      if (engine_) {
        result->Success(flutter::EncodableValue(
            static_cast<int64_t>(flutter_controller_->view_id())));
      } else {
        result->Success();
      }
      return;
    }
    if (method == "openSettings") {
      if (const auto id = OpenSettings()) {
        result->Success(flutter::EncodableValue(*id));
      } else {
        result->Success();
      }
      return;
    }

    auto* panel = settings_window_.get();
    if (method == "pickFile") {
      const auto* args = std::get_if<flutter::EncodableList>(call.arguments());
      if (!args || args->size() != 3 ||
          (!std::holds_alternative<int32_t>((*args)[0]) &&
           !std::holds_alternative<int64_t>((*args)[0])) ||
          !std::holds_alternative<std::string>((*args)[1]) ||
          !std::holds_alternative<std::string>((*args)[2])) {
        result->Error("invalid-picker-request", "Expected view ID, title and filter");
        return;
      }
      if (!panel || !panel->settings_view_ ||
          (*args)[0].LongValue() != FlutterDesktopViewControllerGetViewId(
                                      panel->settings_view_)) {
        result->Success();
        return;
      }
      // file_selector_windows anchors its modal dialog to the engine's
      // implicit view. Anchor settings dialogs to the settings HWND instead.
      std::string path;
      const HRESULT status = PickLocalFile(
          panel->GetHandle(), std::get<std::string>((*args)[1]),
          std::get<std::string>((*args)[2]), &path);
      if (status == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
        result->Success();
      } else if (FAILED(status) || path.empty()) {
        result->Error("file-picker-error", "Could not open the selected file");
      } else {
        result->Success(flutter::EncodableValue(path));
      }
      return;
    }
    if (method == "presentSettings") {
      const int64_t id = call.arguments()->LongValue();
      if (panel && panel->settings_view_ &&
          id == FlutterDesktopViewControllerGetViewId(panel->settings_view_)) {
        panel->ShowAndFocus();
      }
    } else if (method == "closeSettings") {
      if (panel && panel->GetHandle()) {
        ::PostMessageW(panel->GetHandle(), WM_CLOSE, 0, 0);
      }
    } else if (method == "dragStart") {
      if (panel) panel->BeginSettingsDrag(call.arguments());
    } else if (method == "dragMove") {
      if (panel) panel->UpdateSettingsDrag(panel->GetHandle());
    } else if (method == "dragEnd") {
      if (panel) panel->settings_drag_active_ = false;
    } else {
      result->NotImplemented();
      return;
    }
    result->Success();
  });
}

std::optional<int64_t> FlutterWindow::OpenSettings() {
  if (settings_window_ && settings_window_->settings_view_) {
    settings_window_->ShowAndFocus();
    return FlutterDesktopViewControllerGetViewId(settings_window_->settings_view_);
  }
  settings_window_ = std::make_unique<FlutterWindow>(project_, this);
  if (!settings_window_->Create(L"Dice!Next Settings", Point(0, 0),
                                Size(900, 640), true)) {
    settings_window_.reset();
    return std::nullopt;
  }
  RECT parent, panel;
  if (::GetWindowRect(GetHandle(), &parent) &&
      ::GetWindowRect(settings_window_->GetHandle(), &panel)) {
    ::SetWindowPos(settings_window_->GetHandle(), nullptr,
                   parent.left + ((parent.right - parent.left) - (panel.right - panel.left)) / 2,
                   parent.top + ((parent.bottom - parent.top) - (panel.bottom - panel.top)) / 2,
                   0, 0, SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
  }
  return FlutterDesktopViewControllerGetViewId(settings_window_->settings_view_);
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

void FlutterWindow::OnDestroy() {
  settings_drag_active_ = false;
  frame_.Detach();
  if (settings_view_) {
    const auto id = FlutterDesktopViewControllerGetViewId(settings_view_);
    auto view = settings_view_;
    settings_view_ = nullptr;
    FlutterDesktopViewControllerDestroy(view);
    if (settings_owner_ && settings_owner_->settings_channel_) {
      settings_owner_->settings_channel_->InvokeMethod(
          "settingsClosed", std::make_unique<flutter::EncodableValue>(id));
    }
  }
  settings_window_.reset();
  settings_channel_.reset();
  core_results_.clear();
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
  if (message == WM_NCCALCSIZE) {
    // Let Flutter fill the frame. A maximized Win32 rect extends past the
    // monitor work area, so limit the drawable area to the current monitor.
    if (!settings_owner_ && wparam && ::IsZoomed(hwnd)) {
      auto& bounds = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam)->rgrc[0];
      MONITORINFO monitor{sizeof(monitor)};
      if (::GetMonitorInfoW(::MonitorFromRect(&bounds, MONITOR_DEFAULTTONEAREST),
                            &monitor)) {
        bounds.left = std::max(bounds.left, monitor.rcWork.left);
        bounds.top = std::max(bounds.top, monitor.rcWork.top);
        bounds.right = std::min(bounds.right, monitor.rcWork.right);
        bounds.bottom = std::min(bounds.bottom, monitor.rcWork.bottom);
      }
    }
    return 0;
  }
  // WindowFrame turns off the DWM frame, so Windows would paint its old-style
  // frame over the content. DefWindowProc does so on every focus change, even
  // with an lparam of -1, and on the two undocumented theme messages.
  if (message == WM_NCACTIVATE) return TRUE;
  if (message == WM_NCPAINT || message == kNcUahDrawCaption ||
      message == kNcUahDrawFrame) {
    return 0;
  }
  if (!settings_owner_ && message == WM_NCHITTEST) {
    return MainFrameHitTest(hwnd, lparam, caption_leading_width_);
  }
  if (message == WM_WINDOWPOSCHANGED) frame_.Update();
  if (!settings_owner_ && message == WM_SIZE && channel_) {
    const bool maximized = ::IsZoomed(hwnd);
    if (maximized != window_maximized_) {
      window_maximized_ = maximized;
      channel_->InvokeMethod("windowMaximizedChanged",
          std::make_unique<flutter::EncodableValue>(maximized));
    }
  }
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (settings_view_) {
    LRESULT result = 0;
    if (FlutterDesktopViewControllerHandleTopLevelWindowProc(
            settings_view_, hwnd, message, wparam, lparam, &result)) {
      return result;
    }
  }

  switch (message) {
    case kMsgCoreDone:
      if (auto pending = core_results_.extract(wparam)) {
        pending.mapped()->Success(flutter::EncodableValue(lparam != 0));
      }
      return 0;
    case WM_FONTCHANGE:
      if (flutter_controller_) flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_CLOSE:
      // The close button keeps the App and its core running in the tray.
      if (close_to_tray_ && !quitting_) {
        if (settings_window_ && settings_window_->GetHandle()) {
          ::ShowWindow(settings_window_->GetHandle(), SW_HIDE);
        }
        ::ShowWindow(hwnd, SW_HIDE);
        return 0;
      }
      break;
    case WM_ENDSESSION:
      // Windows is signing out or shutting down: let the core save and stop.
      if (wparam) CoreHost::Instance().StopAll(5000);
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
