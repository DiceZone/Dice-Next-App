#include "window_frame.h"

#include <dwmapi.h>

#include <algorithm>
#include <cmath>
#include <cstring>

namespace {

constexpr int kShadowMargin = 24;

double EdgeCoverage(int x, int y, int radius) {
  return std::clamp(radius + 0.5 - std::hypot(
      radius - x - 0.5, radius - y - 0.5), 0.0, 1.0);
}

void DrawShadow(uint32_t* pixels, int stride, int width, int height,
                int radius, int margin) {
  const double sigma = margin / 3.5;
  const double offset = margin / 7.0;
  const auto paint = [&](int x, int y) {
    const double dx = std::abs(x + 0.5 - width / 2.0) - width / 2.0 + radius;
    const double dy =
        std::abs(y + 0.5 - offset - height / 2.0) - height / 2.0 + radius;
    const double distance = std::max(
        0.0, std::hypot(std::max(dx, 0.0), std::max(dy, 0.0)) - radius);
    const double falloff = distance / sigma;
    const double opacity = std::max(0.0, std::exp(-0.5 * falloff * falloff) - 0.025);
    const auto alpha = static_cast<uint32_t>(std::lround(26 * opacity));
    pixels[(y + margin) * stride + x + margin] = alpha << 24;
  };

  for (int y = -margin; y < height + margin; ++y) {
    if (y < 0 || y >= height) {
      for (int x = -margin; x < width + margin; ++x) paint(x, y);
      continue;
    }
    const int corner_y = std::min(y, height - y - 1);
    int inset = 0;
    if (corner_y < radius) {
      while (inset < radius && EdgeCoverage(inset, corner_y, radius) < 1.0) {
        ++inset;
      }
    }
    for (int x = -margin; x < inset; ++x) paint(x, y);
    for (int x = width - inset; x < width + margin; ++x) paint(x, y);
  }
}

uint32_t Premultiply(uint32_t color, double coverage) {
  const auto alpha = static_cast<uint32_t>(std::lround(coverage * 255));
  const auto channel = [color, alpha](int shift) {
    return (((color >> shift) & 255) * alpha + 127) / 255;
  };
  return alpha << 24 | channel(16) << 16 | channel(8) << 8 | channel(0);
}

HRGN OpaqueRegion(int width, int height, int radius) {
  HRGN region = ::CreateRectRgn(0, radius, width, height - radius);
  HRGN strip = ::CreateRectRgn(0, 0, 0, 0);
  if (!region || !strip) {
    if (region) ::DeleteObject(region);
    if (strip) ::DeleteObject(strip);
    return nullptr;
  }
  for (int y = 0; y < radius; ++y) {
    int left = 0;
    while (left < radius && EdgeCoverage(left, y, radius) < 1.0) ++left;
    ::SetRectRgn(strip, left, y, width - left, y + 1);
    ::CombineRgn(region, region, strip, RGN_OR);
    ::SetRectRgn(strip, left, height - y - 1, width - left, height - y);
    ::CombineRgn(region, region, strip, RGN_OR);
  }
  ::DeleteObject(strip);
  return region;
}

}  // namespace

WindowFrame::~WindowFrame() { Detach(); }

void WindowFrame::Attach(HWND window, bool draw_border) {
  const DWMNCRENDERINGPOLICY policy = DWMNCRP_DISABLED;
  ::DwmSetWindowAttribute(window, DWMWA_NCRENDERING_POLICY, &policy, sizeof(policy));
  // Windows 11's built-in presets cannot express the configured radius.
  const DWM_WINDOW_CORNER_PREFERENCE preference = DWMWCP_DONOTROUND;
  ::DwmSetWindowAttribute(window, DWMWA_WINDOW_CORNER_PREFERENCE,
                          &preference, sizeof(preference));
  window_ = window;
  draw_border_ = draw_border;
  edge_ = ::CreateWindowExW(WS_EX_LAYERED | WS_EX_TRANSPARENT | WS_EX_NOACTIVATE |
                                WS_EX_TOOLWINDOW,
                            L"STATIC", nullptr, WS_POPUP,
                            0, 0, 0, 0, window_, nullptr, nullptr, nullptr);
  Update();
}

void WindowFrame::Detach() {
  window_ = nullptr;
  if (edge_ && ::IsWindow(edge_)) ::DestroyWindow(edge_);
  edge_ = nullptr;
  clipped_ = false;
  edge_ready_ = false;
  radius_pixels_ = -1;
  style_dirty_ = true;
}

void WindowFrame::SetStyle(double radius, const std::array<uint32_t, 5>& colors) {
  radius = std::clamp(radius, 0.0, 28.0);
  if (radius == radius_ && colors == colors_) return;
  style_dirty_ = style_dirty_ || colors != colors_;
  radius_ = radius;
  colors_ = colors;
  Update();
}

void WindowFrame::Update() {
  if (!window_ || updating_) return;
  if (::IsIconic(window_) || ::IsZoomed(window_)) {
    if (edge_) ::ShowWindow(edge_, SW_HIDE);
    if (clipped_ && ::IsZoomed(window_)) {
      updating_ = true;
      if (::SetWindowRgn(window_, nullptr, TRUE)) {
        clipped_ = false;
        radius_pixels_ = -1;
      }
      updating_ = false;
    }
    return;
  }
  RECT bounds;
  if (!::GetWindowRect(window_, &bounds)) return;
  const SIZE size{bounds.right - bounds.left, bounds.bottom - bounds.top};
  const UINT dpi = ::GetDpiForWindow(window_);
  if (!dpi || size.cx < 2 || size.cy < 2) return;
  const bool visible = ::IsWindowVisible(window_) != FALSE;
  const int radius = std::min<int>(
      std::lround(radius_ * dpi / 96.0), std::min(size.cx, size.cy) / 2);
  const int shadow_margin = ::MulDiv(kShadowMargin, dpi, 96);
  const bool geometry_changed =
      size.cx != size_.cx || size.cy != size_.cy || radius != radius_pixels_;

  if (geometry_changed || shadow_margin != shadow_margin_ || style_dirty_) {
    // Prepare the region and its antialiased edge even while the window is
    // hidden so the first activation already has the correct frame.
    const bool edge_ready = edge_ && DrawFrame(bounds, radius, shadow_margin);
    if ((geometry_changed || edge_ready != edge_ready_) &&
        (radius > 0 || clipped_)) {
      HRGN region = nullptr;
      if (radius > 0) {
        region = edge_ready
                     ? OpaqueRegion(size.cx, size.cy, radius)
                     : ::CreateRoundRectRgn(0, 0, size.cx, size.cy,
                                            radius * 2, radius * 2);
        if (!region) return;
      }
      updating_ = true;
      const bool applied = ::SetWindowRgn(window_, region, visible) != 0;
      updating_ = false;
      if (!applied) {
        if (region) ::DeleteObject(region);
        if (edge_) ::ShowWindow(edge_, SW_HIDE);
        return;
      }
      clipped_ = radius > 0;
    }
    edge_ready_ = edge_ready;
    size_ = size;
    radius_pixels_ = radius;
    shadow_margin_ = shadow_margin;
    style_dirty_ = false;
  } else if (edge_ready_) {
    ::SetWindowPos(edge_, nullptr, bounds.left - shadow_margin_,
                   bounds.top - shadow_margin_, 0, 0,
                   SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
  }
  const bool show_edge = edge_ready_ && visible;
  if (edge_ && show_edge != (::IsWindowVisible(edge_) != FALSE)) {
    ::ShowWindow(edge_, show_edge ? SW_SHOWNOACTIVATE : SW_HIDE);
  }
}

bool WindowFrame::DrawFrame(const RECT& bounds, int radius, int shadow_margin) {
  const int width = bounds.right - bounds.left;
  const int height = bounds.bottom - bounds.top;
  SIZE size{width + shadow_margin * 2, height + shadow_margin * 2};
  BITMAPINFO info{};
  info.bmiHeader.biSize = sizeof(info.bmiHeader);
  info.bmiHeader.biWidth = size.cx;
  info.bmiHeader.biHeight = -size.cy;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  HDC dc = ::CreateCompatibleDC(nullptr);
  if (!dc) return false;
  void* bits = nullptr;
  HBITMAP bitmap = ::CreateDIBSection(dc, &info, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (!bitmap) {
    ::DeleteDC(dc);
    return false;
  }
  const auto previous = ::SelectObject(dc, bitmap);
  auto* pixels = static_cast<uint32_t*>(bits);
  std::memset(pixels, 0, static_cast<size_t>(size.cx) * size.cy * sizeof(uint32_t));
  DrawShadow(pixels, size.cx, width, height, radius, shadow_margin);
  const auto pixel_at = [&](int x, int y) -> uint32_t& {
    return pixels[(y + shadow_margin) * size.cx + x + shadow_margin];
  };

  if (draw_border_) {
    const auto border = Premultiply(colors_[4], 1.0);
    for (int x = radius; x < width - radius; ++x) {
      pixel_at(x, 0) = border;
      pixel_at(x, height - 1) = border;
    }
    for (int y = radius; y < height - radius; ++y) {
      pixel_at(0, y) = border;
      pixel_at(width - 1, y) = border;
    }
  }
  for (int y = 0; y < radius; ++y) {
    for (int x = 0; x < radius; ++x) {
      const double coverage = EdgeCoverage(x, y, radius);
      if (coverage == 0.0) continue;
      const double border = draw_border_
          ? std::min(coverage, 1.0 - EdgeCoverage(x - 1, y - 1, radius - 1))
          : 0.0;
      if (coverage == 1.0 && border == 0.0) continue;
      for (int corner = 0; corner < 4; ++corner) {
        const int column = corner % 2 == 0 ? x : width - x - 1;
        const int row = corner < 2 ? y : height - y - 1;
        const auto color = border > 0.0 ? colors_[4] : colors_[corner];
        auto& pixel = pixel_at(column, row);
        const auto edge = Premultiply(color, coverage == 1.0 ? border : coverage);
        const auto shadow_alpha = ((pixel >> 24) * (255 - (edge >> 24)) + 127) / 255;
        pixel = edge + (shadow_alpha << 24);
      }
    }
  }
  POINT dest{bounds.left - shadow_margin, bounds.top - shadow_margin};
  POINT source{};
  BLENDFUNCTION blend{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
  const bool ready = ::UpdateLayeredWindow(edge_, nullptr, &dest, &size, dc,
                                           &source, 0, &blend, ULW_ALPHA) != 0;
  ::SelectObject(dc, previous);
  ::DeleteObject(bitmap);
  ::DeleteDC(dc);
  return ready;
}
