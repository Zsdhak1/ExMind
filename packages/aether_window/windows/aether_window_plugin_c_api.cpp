#include "include/aether_window/aether_window_plugin_c_api.h"
#include "hit_geometry.h"

#include <flutter/method_channel.h>
#include <flutter/plugin_registrar_windows.h>
#include <flutter/standard_method_codec.h>
#include <windowsx.h>
#include <commctrl.h>
#include <dwmapi.h>

#include <memory>
#include <vector>

namespace {
using Value = flutter::EncodableValue;
using Map = flutter::EncodableMap;
using List = flutter::EncodableList;
using aether_window::Box;
using aether_window::HitGeometry;

bool ReadBox(const Value& v, Box& box) {
  auto list = std::get_if<List>(&v);
  if (!list || list->size() != 4) return false;
  for (const auto& n : *list) {
    if (!std::holds_alternative<double>(n)) return false;
  }
  box = {std::get<double>((*list)[0]), std::get<double>((*list)[1]),
         std::get<double>((*list)[2]), std::get<double>((*list)[3])};
  return true;
}

struct Regions {
  HitGeometry geometry;

  bool Parse(const Value& v) {
    auto m = std::get_if<Map>(&v);
    if (!m) return false;
    auto field = [m](const char* key) -> const Value* {
      auto it = m->find(Value(key));
      return it == m->end() ? nullptr : &it->second;
    };
    auto h = std::get_if<double>(field("titleBarHeight"));
    auto d = std::get_if<double>(field("dpr"));
    auto boxes = std::get_if<List>(field("interactiveRects"));
    auto button = field("maximizeButtonRect");
    if (!h || !d || !(*d > 0) || !boxes || !button ||
        !ReadBox(*button, geometry.maximize)) return false;
    geometry.height = *h;
    geometry.scale = *d;
    for (const auto& item : *boxes) {
      Box box{};
      if (!ReadBox(item, box)) return false;
      geometry.exclusions.push_back(box);
    }
    return true;
  }

  int Hit(HWND hwnd, LPARAM pos) const {
    POINT p{GET_X_LPARAM(pos), GET_Y_LPARAM(pos)};
    RECT rc{};
    if (!ScreenToClient(hwnd, &p) || !GetClientRect(hwnd, &rc)) {
      return HTCLIENT;
    }
    return geometry.HitPoint(p.x, p.y, rc.right - rc.left, rc.bottom - rc.top,
                             IsZoomed(hwnd) != FALSE,
                             GetDpiForWindow(hwnd) / 96.0);
  }
};

class Chrome final : public flutter::Plugin {
 public:
  explicit Chrome(flutter::PluginRegistrarWindows* registrar)
      : view_(registrar->GetView()->GetNativeWindow()),
        root_(nullptr),
        channel_(registrar->messenger(), "aether_window",
                 &flutter::StandardMethodCodec::GetInstance()) {
    channel_.SetMethodCallHandler([this](const auto& call, auto result) {
      const auto& name = call.method_name();
      const auto* arg = call.arguments();
      if (name == "attach") {
        result->Success(Value(Attach()));
        return;
      }
      if (!attached_) {
        result->Success();
        return;
      }
      if (name == "detach") {
        Detach();
      } else if (name == "setHitRegions") {
        Regions next;
        if (!arg || !next.Parse(*arg)) {
          result->Error("geometry", "Invalid hit regions");
          return;
        }
        regions_ = std::move(next);
      } else if (name == "setDarkMode") {
        auto dark = std::get_if<bool>(arg);
        Attribute(20, dark && *dark ? 1 : 0);
      } else if (name == "setCornerPreference") {
        auto n = std::get_if<int32_t>(arg);
        if (n) Attribute(33, *n);
      } else if (name == "setBackdrop") {
        auto n = std::get_if<int32_t>(arg);
        if (n) {
          backdrop_ = *n;
          ExtendFrame(backdrop_ > 1 ? -1 : 1);
          Attribute(38, *n);
        }
      } else if (name == "minimize") {
        PostMessage(root_, WM_SYSCOMMAND, SC_MINIMIZE, 0);
      } else if (name == "toggleMaximize") {
        if (fullscreen_) {
          SetFullScreen(false);
        } else {
          PostMessage(root_, WM_SYSCOMMAND,
                      IsZoomed(root_) ? SC_RESTORE : SC_MAXIMIZE, 0);
        }
      } else if (name == "setFullScreen") {
        auto enabled = std::get_if<bool>(arg);
        if (enabled) SetFullScreen(*enabled);
      } else if (name == "toggleFullScreen") {
        SetFullScreen(!fullscreen_);
      } else if (name == "setAlwaysOnTop") {
        auto enabled = std::get_if<bool>(arg);
        if (enabled) SetAlwaysOnTop(*enabled);
      } else if (name == "close") {
        PostMessage(root_, WM_CLOSE, 0, 0);
      } else if (name == "startDrag") {
        ReleaseCapture();
        PostMessage(root_, WM_NCLBUTTONDOWN, HTCAPTION, GetMessagePos());
      } else {
        result->NotImplemented();
        return;
      }
      result->Success();
    });
  }

  ~Chrome() override {
    channel_.SetMethodCallHandler(nullptr);
    Detach();
  }

 private:
  void Attribute(DWORD id, int value) {
    // Unsupported attributes return E_INVALIDARG on earlier Windows builds.
    if (FAILED(DwmSetWindowAttribute(root_, id, &value, sizeof(value)))) return;
  }

  void FrameChanged() {
    SetWindowPos(root_, nullptr, 0, 0, 0, 0, SWP_FRAMECHANGED | SWP_NOMOVE |
                 SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
  }

  void ExtendFrame(int value) {
    const MARGINS margins =
        value < 0 ? MARGINS{-1, -1, -1, -1} : MARGINS{0, 0, value, 0};
    DwmExtendFrameIntoClientArea(root_, &margins);
  }

  void SetFullScreen(bool enabled) {
    if (!root_ || fullscreen_ == enabled) return;
    if (enabled) {
      saved_fs_style_ = GetWindowLongPtr(root_, GWL_STYLE);
      saved_placement_ = {sizeof(WINDOWPLACEMENT)};
      GetWindowPlacement(root_, &saved_placement_);
      MONITORINFO mi{sizeof(mi)};
      if (!GetMonitorInfo(MonitorFromWindow(root_, MONITOR_DEFAULTTOPRIMARY),
                          &mi)) {
        return;
      }
      fullscreen_ = true;
      SetWindowLongPtr(root_, GWL_STYLE,
                       saved_fs_style_ & ~(WS_CAPTION | WS_THICKFRAME));
      SetWindowPos(root_, always_on_top_ ? HWND_TOPMOST : HWND_TOP,
                   mi.rcMonitor.left, mi.rcMonitor.top,
                   mi.rcMonitor.right - mi.rcMonitor.left,
                   mi.rcMonitor.bottom - mi.rcMonitor.top,
                   SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
    } else {
      fullscreen_ = false;
      SetWindowLongPtr(root_, GWL_STYLE, saved_fs_style_);
      SetWindowPlacement(root_, &saved_placement_);
      SetWindowPos(root_, always_on_top_ ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0,
                   0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOOWNERZORDER |
                       SWP_FRAMECHANGED | SWP_NOACTIVATE);
    }
    SyncViewSize();
    Publish();
  }

  void SetAlwaysOnTop(bool enabled) {
    if (!root_) return;
    always_on_top_ = enabled;
    SetWindowPos(root_, enabled ? HWND_TOPMOST : HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    Publish();
  }

  void SyncViewSize() {
    if (!root_ || !view_ || view_ == root_) return;
    RECT rc{};
    if (GetClientRect(root_, &rc)) {
      MoveWindow(view_, 0, 0, rc.right - rc.left, rc.bottom - rc.top, TRUE);
    }
  }

  void SetMaxState(bool hovered, bool pressed) {
    if (max_hovered_ == hovered && max_pressed_ == pressed) return;
    max_hovered_ = hovered;
    max_pressed_ = pressed;
    Publish();
  }

  bool Attach() {
    if (attached_) return true;
    // Registration precedes SetChildContent in the Flutter runner.
    root_ = GetAncestor(view_, GA_ROOT);
    if (!root_ || root_ == view_) return false;
    const auto data = reinterpret_cast<DWORD_PTR>(this);
    if (!SetWindowSubclass(root_, Proc, data, data)) return false;
    if (view_ != root_ && !SetWindowSubclass(view_, Proc, data, data)) {
      RemoveWindowSubclass(root_, Proc, data);
      return false;
    }
    attached_ = true;
    style_ = GetWindowLongPtr(root_, GWL_STYLE);
    SetWindowLongPtr(root_, GWL_STYLE, style_ | WS_CAPTION | WS_THICKFRAME |
                     WS_MINIMIZEBOX | WS_MAXIMIZEBOX | WS_SYSMENU);
    Attribute(33, 2);
    ExtendFrame(backdrop_ > 1 ? -1 : 1);
    FrameChanged();
    SyncViewSize();
    Publish();
    return true;
  }

  void Detach() {
    if (!attached_) return;
    attached_ = false;
    const auto id = reinterpret_cast<UINT_PTR>(this);
    if (view_ && view_ != root_) RemoveWindowSubclass(view_, Proc, id);
    RemoveWindowSubclass(root_, Proc, id);
    if (fullscreen_) {
      fullscreen_ = false;
      SetWindowPlacement(root_, &saved_placement_);
    }
    if (always_on_top_) {
      always_on_top_ = false;
      SetWindowPos(root_, HWND_NOTOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    }
    SetWindowLongPtr(root_, GWL_STYLE, style_);
    Attribute(33, 0);
    Attribute(38, 0);
    backdrop_ = 0;
    ExtendFrame(0);
    FrameChanged();
    SyncViewSize();
    max_hovered_ = false;
    max_pressed_ = false;
    nc_tracking_ = false;
    regions_ = {};
  }

  void Publish(UINT dpi = 0) {
    if (!root_) return;
    Map state{
        {Value("maximized"), Value(IsZoomed(root_) != FALSE)},
        {Value("minimized"), Value(IsIconic(root_) != FALSE)},
        {Value("fullscreen"), Value(fullscreen_)},
        {Value("alwaysOnTop"), Value(always_on_top_)},
        {Value("active"), Value(GetActiveWindow() == root_)},
        {Value("maximizeHovered"), Value(max_hovered_)},
        {Value("maximizePressed"), Value(max_pressed_)},
        {Value("dpi"), Value(static_cast<int>(dpi ? dpi : GetDpiForWindow(root_)))}};
    channel_.InvokeMethod("stateChanged", std::make_unique<Value>(state));
  }

  static LRESULT CALLBACK Proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp,
                               UINT_PTR id, DWORD_PTR data) {
    auto self = reinterpret_cast<Chrome*>(data);
    if (msg == WM_NCDESTROY) {
      RemoveWindowSubclass(hwnd, Proc, id);
      if (hwnd == self->view_) self->view_ = nullptr;
      if (hwnd == self->root_) {
        if (self->view_) RemoveWindowSubclass(self->view_, Proc, id);
        self->attached_ = false;
        self->root_ = nullptr;
      }
    } else if (msg == WM_NCHITTEST) {
      const int hit = self->fullscreen_
                          ? HTCLIENT
                          : self->regions_.Hit(self->root_, lp);
      // The embedded Flutter child otherwise consumes the entire client rect.
      if (hwnd == self->root_) return hit;
      if (hit != HTCLIENT) return HTTRANSPARENT;
    } else if (hwnd == self->root_) {
      if (msg == WM_NCCALCSIZE) {
        if (wp && !self->fullscreen_ && IsZoomed(hwnd)) {
          auto& rect = reinterpret_cast<NCCALCSIZE_PARAMS*>(lp)->rgrc[0];
          const UINT dpi = GetDpiForWindow(hwnd);
          const int pad = GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
          InflateRect(&rect, -GetSystemMetricsForDpi(SM_CXSIZEFRAME, dpi) - pad,
                      -GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) - pad);
        }
        return 0;
      }
      if ((msg == WM_NCLBUTTONDOWN || msg == WM_NCLBUTTONDBLCLK) &&
          wp == HTMAXBUTTON) {
        self->SetMaxState(true, true);
        return 0;
      }
      if (msg == WM_NCLBUTTONUP && wp == HTMAXBUTTON) {
        const bool toggle = self->max_pressed_;
        self->SetMaxState(false, false);
        if (toggle) {
          PostMessage(hwnd, WM_SYSCOMMAND,
                      IsZoomed(hwnd) ? SC_RESTORE : SC_MAXIMIZE, 0);
        }
        return 0;
      }
      if (msg == WM_NCMOUSEMOVE) {
        if (wp == HTMAXBUTTON) {
          if (!self->nc_tracking_) {
            TRACKMOUSEEVENT tme{sizeof(tme), TME_NONCLIENT | TME_LEAVE, hwnd, 0};
            self->nc_tracking_ = TrackMouseEvent(&tme) != FALSE;
          }
          const bool down =
              self->max_pressed_ && (GetKeyState(VK_LBUTTON) & 0x8000) != 0;
          self->SetMaxState(true, down);
        } else {
          self->SetMaxState(false, false);
        }
      } else if (msg == WM_NCMOUSELEAVE) {
        self->nc_tracking_ = false;
        self->SetMaxState(false, false);
      } else if (msg == WM_CAPTURECHANGED) {
        self->SetMaxState(self->max_hovered_, false);
      } else if (msg == WM_SIZE || msg == WM_ACTIVATE || msg == WM_DPICHANGED) {
        if (msg == WM_ACTIVATE && LOWORD(wp) == WA_INACTIVE) {
          self->max_hovered_ = false;
          self->max_pressed_ = false;
          self->nc_tracking_ = false;
        }
        self->Publish(msg == WM_DPICHANGED ? LOWORD(wp) : 0);
      }
    }
    // Keep default non-client mouse handling for Snap, drag and double click.
    return DefSubclassProc(hwnd, msg, wp, lp);
  }

  HWND view_, root_;
  LONG_PTR style_ = 0;
  LONG_PTR saved_fs_style_ = 0;
  WINDOWPLACEMENT saved_placement_{sizeof(WINDOWPLACEMENT)};
  bool attached_ = false;
  bool fullscreen_ = false;
  bool always_on_top_ = false;
  bool max_hovered_ = false;
  bool max_pressed_ = false;
  bool nc_tracking_ = false;
  int backdrop_ = 0;
  Regions regions_;
  flutter::MethodChannel<Value> channel_;
};
}  // namespace

void AetherWindowPluginCApiRegisterWithRegistrar(FlutterDesktopPluginRegistrarRef ref) {
  auto registrar = flutter::PluginRegistrarManager::GetInstance()
                       ->GetRegistrar<flutter::PluginRegistrarWindows>(ref);
  if (registrar->GetView()) registrar->AddPlugin(std::make_unique<Chrome>(registrar));
}
