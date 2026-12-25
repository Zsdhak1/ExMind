#include "../hit_geometry.h"

#include <cstdio>
#include <cstdlib>

namespace {

int failures = 0;

void Expect(int actual, int expected, const char* label) {
  if (actual != expected) {
    std::fprintf(stderr, "FAIL [%s]: expected %d, got %d\n", label, expected,
                 actual);
    failures++;
  }
}

}  // namespace

int main() {
  aether_window::HitGeometry g;
  g.height = 38;
  g.scale = 2.0;
  g.maximize = {308, 0, 354, 38};
  g.exclusions = {{50, 0, 150, 38}, {262, 0, 400, 38}};

  // Resize edges at 200% DPI (800x600 physical)
  Expect(g.HitPoint(2, 100, 800, 600, false, 2.0), HTLEFT, "left");
  Expect(g.HitPoint(798, 100, 800, 600, false, 2.0), HTRIGHT, "right");
  Expect(g.HitPoint(250, 7, 800, 600, false, 2.0), HTTOP, "top");
  Expect(g.HitPoint(250, 590, 800, 600, false, 2.0), HTBOTTOM, "bottom");
  Expect(g.HitPoint(19, 19, 800, 600, false, 2.0), HTTOPLEFT, "topLeft");
  Expect(g.HitPoint(792, 7, 800, 600, false, 2.0), HTTOPRIGHT, "topRight");
  Expect(g.HitPoint(19, 581, 800, 600, false, 2.0), HTBOTTOMLEFT, "bottomLeft");
  Expect(g.HitPoint(782, 581, 800, 600, false, 2.0), HTBOTTOMRIGHT,
         "bottomRight");

  // Compact top and close-button right edges
  Expect(g.HitPoint(792, 10, 800, 600, false, 2.0), HTRIGHT, "close edge");
  Expect(g.HitPoint(791, 10, 800, 600, false, 2.0), HTCLIENT, "close inside");
  Expect(g.HitPoint(789, 100, 800, 600, false, 2.0), HTRIGHT, "below titlebar");
  Expect(g.HitPoint(250, 8, 800, 600, false, 2.0), HTCLIENT, "below top edge");
  Expect(g.HitPoint(250, 3, 800, 600, false, 0.5), HTTOP, "low dpi top");

  // Zoomed disables resize and Snap wins over button exclusion
  Expect(g.HitPoint(1, 1, 800, 600, true, 2.0), HTCAPTION, "zoomed corner");
  Expect(g.HitPoint(799, 599, 800, 600, true, 2.0), HTCLIENT, "zoomed bottom");
  Expect(g.HitPoint(650, 30, 800, 600, false, 2.0), HTMAXBUTTON, "max normal");
  Expect(g.HitPoint(650, 0, 800, 600, true, 2.0), HTMAXBUTTON, "max zoomed");

  // Caption vs exclusions vs body
  Expect(g.HitPoint(150, 30, 800, 600, false, 2.0), HTCLIENT, "slot exclusion");
  Expect(g.HitPoint(350, 30, 800, 600, false, 2.0), HTCAPTION, "caption");
  Expect(g.HitPoint(350, 76, 800, 600, false, 2.0), HTCLIENT, "below bar");
  Expect(g.HitPoint(-1, 10, 800, 600, false, 2.0), HTCLIENT, "out of bounds");

  if (failures > 0) {
    std::fprintf(stderr, "%d hit_geometry checks failed.\n", failures);
    return EXIT_FAILURE;
  }
  std::printf("All 21 C++ hit_geometry checks passed!\n");
  return EXIT_SUCCESS;
}
