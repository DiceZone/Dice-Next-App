#ifndef RUNNER_WINDOW_FRAME_H_
#define RUNNER_WINDOW_FRAME_H_

#include <windows.h>

#include <array>
#include <cstdint>

// A window region masks the Flutter child HWND to the selected radius. The
// click-through layered window paints the antialiased edge and shadow together.
class WindowFrame {
 public:
  ~WindowFrame();
  void Attach(HWND window, bool draw_border);
  void Update();
  void SetStyle(double radius, const std::array<uint32_t, 5>& colors);
  void Detach();

 private:
  bool DrawFrame(const RECT& bounds, int radius, int shadow_margin);

  HWND window_ = nullptr;
  HWND edge_ = nullptr;
  bool draw_border_ = false;
  bool clipped_ = false;
  bool edge_ready_ = false;
  bool updating_ = false;
  SIZE size_{};
  double radius_ = 12.0;
  int radius_pixels_ = -1;
  int shadow_margin_ = 0;
  bool style_dirty_ = true;
  std::array<uint32_t, 5> colors_{
      0xffededf1, 0xffededf1, 0xfff6f6fa, 0xfff6f6fa, 0xffe1e2e7};
};

#endif  // RUNNER_WINDOW_FRAME_H_
