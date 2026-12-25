#ifndef AETHER_WINDOW_HIT_GEOMETRY_H_
#define AETHER_WINDOW_HIT_GEOMETRY_H_

#include <windows.h>

#include <algorithm>
#include <cmath>
#include <vector>

namespace aether_window {

struct Box {
  double l = 0, t = 0, r = 0, b = 0;
  bool Contains(double x, double y) const {
    return x >= l && x < r && y >= t && y < b;
  }
};

struct HitGeometry {
  double height = 0;
  double scale = 1;
  Box maximize{};
  std::vector<Box> exclusions;

  int HitPoint(long px, long py, long width, long height_px, bool zoomed,
               double dpi) const {
    if (px < 0 || py < 0 || px >= width || py >= height_px) return HTCLIENT;
    if (!zoomed) {
      const long edge = (std::max)(5L, std::lround(6 * dpi));
      const long top_edge = (std::max)(4L, std::lround(4 * dpi));
      const long c = (std::max)(10L, std::lround(10 * dpi));
      const long r = width - px;
      const long b = height_px - py;
      if (px < c && py < c) return HTTOPLEFT;
      if (r <= top_edge && py < top_edge) return HTTOPRIGHT;
      if (px < c && b <= c) return HTBOTTOMLEFT;
      if (r <= c && b <= c) return HTBOTTOMRIGHT;
      if (px < edge) return HTLEFT;
      if (py < top_edge) return HTTOP;
      if (b <= edge) return HTBOTTOM;
      const long right_edge = (py < height * scale) ? top_edge : edge;
      if (r <= right_edge) return HTRIGHT;
    }
    const double x = px / scale;
    const double y = py / scale;
    if (maximize.Contains(x, y)) return HTMAXBUTTON;
    for (const auto& box : exclusions) {
      if (box.Contains(x, y)) return HTCLIENT;
    }
    return y < height ? HTCAPTION : HTCLIENT;
  }
};

}  // namespace aether_window

#endif  // AETHER_WINDOW_HIT_GEOMETRY_H_
