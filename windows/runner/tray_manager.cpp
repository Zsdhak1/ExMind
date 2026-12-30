#ifndef PSAPI_VERSION
#define PSAPI_VERSION 2
#endif

#include "tray_manager.h"

#include <flutter/standard_method_codec.h>
#include <psapi.h>
#include <shellapi.h>

#include <algorithm>
#include <cwctype>
#include <vector>

#include "resource.h"

namespace {

constexpr wchar_t kChannelName[] = L"exmind/desktop_tray";
constexpr wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";
constexpr wchar_t kWindowTitle[] = L"ExMind";
constexpr wchar_t kRunRegistrySubKey[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunRegistryValueName[] = L"ExMind";

std::wstring GetCurrentExecutablePath() {
  std::wstring buf(MAX_PATH, L'\0');
  for (;;) {
    DWORD written = GetModuleFileNameW(nullptr, buf.data(),
                                       static_cast<DWORD>(buf.size()));
    if (written == 0) {
      return {};
    }
    if (written < buf.size() - 1) {
      buf.resize(written);
      return buf;
    }
    if (buf.size() >= 32768) {
      return {};
    }
    buf.resize(buf.size() * 2);
  }
}

std::wstring ToLowerCopy(std::wstring value) {
  std::transform(value.begin(), value.end(), value.begin(), [](wchar_t ch) {
    return static_cast<wchar_t>(std::towlower(ch));
  });
  return value;
}

void CopyTruncatedWide(wchar_t* dest,
                       size_t dest_count,
                       const std::wstring& src) {
  if (dest == nullptr || dest_count == 0) return;
  const size_t max_copy = dest_count - 1;
  const size_t n = std::min(max_copy, src.size());
  if (n > 0) {
    wcsncpy_s(dest, dest_count, src.c_str(), n);
  }
  dest[n] = L'\0';
}

std::optional<bool> LookupBool(const flutter::EncodableMap& map,
                               const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return std::nullopt;
  if (const auto* val = std::get_if<bool>(&it->second)) {
    return *val;
  }
  return std::nullopt;
}

std::optional<std::string> LookupString(const flutter::EncodableMap& map,
                                        const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return std::nullopt;
  if (const auto* val = std::get_if<std::string>(&it->second)) {
    return *val;
  }
  return std::nullopt;
}

std::optional<int64_t> LookupInt(const flutter::EncodableMap& map,
                                 const char* key) {
  auto it = map.find(flutter::EncodableValue(key));
  if (it == map.end()) return std::nullopt;
  if (const auto* val32 = std::get_if<int32_t>(&it->second)) {
    return static_cast<int64_t>(*val32);
  }
  if (const auto* val64 = std::get_if<int64_t>(&it->second)) {
    return *val64;
  }
  return std::nullopt;
}

}  // namespace

TrayManager::TrayManager(HINSTANCE hinstance)
    : hinstance_(hinstance),
      wm_taskbar_created_(RegisterWindowMessageW(L"TaskbarCreated")),
      wm_wake_instance_(RegisterWindowMessageW(kWakeMessageName)) {
  if (hinstance_ != nullptr) {
    tray_icon_ = static_cast<HICON>(LoadImageW(
        hinstance_, MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
        GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON),
        LR_DEFAULTCOLOR));
    if (tray_icon_ == nullptr) {
      tray_icon_ = LoadIconW(hinstance_, MAKEINTRESOURCEW(IDI_APP_ICON));
    }
  }
}

TrayManager::~TrayManager() {
  OnDestroy();
  if (tray_icon_ != nullptr) {
    DestroyIcon(tray_icon_);
    tray_icon_ = nullptr;
  }
}

// static
bool TrayManager::NotifyExistingInstance(bool start_hidden) {
  if (start_hidden) {
    return false;
  }
  const UINT wake_msg = RegisterWindowMessageW(kWakeMessageName);
  HWND existing = FindWindowW(kWindowClassName, kWindowTitle);
  if (existing == nullptr || wake_msg == 0) {
    return false;
  }
  DWORD pid = 0;
  GetWindowThreadProcessId(existing, &pid);
  if (pid != 0) {
    AllowSetForegroundWindow(pid);
  }
  return PostMessageW(existing, wake_msg, 0, 0) != FALSE;
}

void TrayManager::Attach(HWND hwnd,
                         flutter::BinaryMessenger* messenger,
                         bool start_hidden) {
  hwnd_ = hwnd;
  if (messenger != nullptr) {
    channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, "exmind/desktop_tray",
        &flutter::StandardMethodCodec::GetInstance());
    channel_->SetMethodCallHandler(
        [this](const auto& call, auto result) {
          HandleMethodCall(call, std::move(result));
        });
  }
  if (start_hidden) {
    is_hidden_ = true;
    EnsureTrayIcon();
  }
  (void)kChannelName;
}

void TrayManager::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& method_call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = method_call.method_name();
  const auto* args =
      std::get_if<flutter::EncodableMap>(method_call.arguments());

  if (method == "configure") {
    if (args != nullptr) {
      if (const auto keep = LookupBool(*args, "keepAliveOnClose")) {
        keep_alive_on_close_ = *keep;
      }
      if (const auto tip = LookupString(*args, "tooltip")) {
        tooltip_ = Utf8ToWide(*tip);
      }
      if (const auto url = LookupString(*args, "mcpUrl")) {
        mcp_url_ = Utf8ToWide(*url);
      }
      if (const auto running = LookupBool(*args, "mcpRunning")) {
        mcp_running_ = *running;
      }
    }
    if (tray_added_) {
      UpdateTrayTooltip();
    }
    result->Success();
    return;
  }

  if (method == "hideToTray") {
    bool show_balloon = false;
    std::wstring title;
    std::wstring message;
    if (args != nullptr) {
      if (const auto b = LookupBool(*args, "showBalloon")) {
        show_balloon = *b;
      }
      if (const auto t = LookupString(*args, "balloonTitle")) {
        title = Utf8ToWide(*t);
      }
      if (const auto m = LookupString(*args, "balloonMessage")) {
        message = Utf8ToWide(*m);
      }
    }
    HideWindowNow(show_balloon, title, message);
    result->Success();
    return;
  }

  if (method == "showBalloon") {
    std::wstring title;
    std::wstring message;
    if (args != nullptr) {
      if (const auto t = LookupString(*args, "balloonTitle")) {
        title = Utf8ToWide(*t);
      }
      if (const auto m = LookupString(*args, "balloonMessage")) {
        message = Utf8ToWide(*m);
      }
    }
    EnsureTrayIcon(true, title, message);
    result->Success();
    return;
  }

  if (method == "showWindow") {
    ShowWindowNow();
    result->Success();
    return;
  }

  if (method == "trimMemory") {
    const int64_t bytes = TrimWorkingSetBytes();
    result->Success(flutter::EncodableValue(bytes));
    return;
  }

  if (method == "getMemoryUsageBytes") {
    const int64_t bytes = GetWorkingSetBytes();
    result->Success(flutter::EncodableValue(bytes));
    return;
  }

  if (method == "getLaunchAtStartup") {
    result->Success(flutter::EncodableValue(GetLaunchAtStartup()));
    return;
  }

  if (method == "setLaunchAtStartup") {
    bool enabled = false;
    if (args != nullptr) {
      if (const auto val = LookupBool(*args, "enabled")) {
        enabled = *val;
      }
    }
    result->Success(flutter::EncodableValue(SetLaunchAtStartup(enabled)));
    return;
  }

  if (method == "removeTrayIcon") {
    RemoveTrayIcon();
    result->Success();
    return;
  }

  if (method == "quitApp") {
    QuitNow();
    result->Success();
    return;
  }

  if (method == "registerQuickCaptureHotKey") {
    bool enabled = true;
    UINT modifiers = MOD_CONTROL | MOD_ALT;
    UINT vk = 0x4E;  // 'N'
    std::string label = "Ctrl+Alt+N";
    if (args != nullptr) {
      if (const auto val = LookupBool(*args, "enabled")) {
        enabled = *val;
      }
      if (const auto mods = LookupInt(*args, "modifiers")) {
        modifiers = static_cast<UINT>(*mods);
      }
      if (const auto key = LookupInt(*args, "vk")) {
        vk = static_cast<UINT>(*key);
      }
      if (const auto lbl = LookupString(*args, "label")) {
        label = *lbl;
      }
    }

    UnregisterQuickCaptureHotKey();
    hotkey_modifiers_ = modifiers;
    hotkey_vk_ = vk;
    hotkey_label_ = Utf8ToWide(label);

    bool registered = false;
    bool conflict = false;
    int64_t error_code = 0;

    if (enabled && hwnd_ != nullptr && modifiers != 0 && vk != 0) {
      if (RegisterHotKey(hwnd_, kQuickCaptureHotKeyId,
                         modifiers | MOD_NOREPEAT, vk) != FALSE) {
        hotkey_registered_ = true;
        registered = true;
      } else {
        const DWORD err = GetLastError();
        error_code = static_cast<int64_t>(err);
        conflict = (err == ERROR_HOTKEY_ALREADY_REGISTERED);
      }
    }

    flutter::EncodableMap response;
    response[flutter::EncodableValue("registered")] =
        flutter::EncodableValue(registered);
    response[flutter::EncodableValue("conflict")] =
        flutter::EncodableValue(conflict);
    response[flutter::EncodableValue("errorCode")] =
        flutter::EncodableValue(error_code);
    response[flutter::EncodableValue("label")] = flutter::EncodableValue(label);
    result->Success(flutter::EncodableValue(response));
    return;
  }

  if (method == "showQuickCaptureOverlay") {
    ShowQuickCaptureOverlayNow();
    result->Success();
    return;
  }

  if (method == "hideQuickCaptureOverlay") {
    bool return_to_tray = true;
    if (args != nullptr) {
      if (const auto val = LookupBool(*args, "returnToTray")) {
        return_to_tray = *val;
      }
    }
    HideQuickCaptureOverlayNow(return_to_tray);
    result->Success();
    return;
  }

  result->NotImplemented();
}

std::optional<LRESULT> TrayManager::HandleMessage(HWND hwnd,
                                                  UINT message,
                                                  WPARAM wparam,
                                                  LPARAM lparam) noexcept {
  if (message == WM_CLOSE) {
    if (!force_quit_ && keep_alive_on_close_) {
      HideWindowNow(false, L"", L"");
      if (channel_) {
        channel_->InvokeMethod("onWindowHiddenToTray", nullptr);
      }
      return 0;
    }
    RemoveTrayIcon();
    return std::nullopt;
  }

  if (message == WM_QUERYENDSESSION) {
    return TRUE;
  }

  if (message == WM_ENDSESSION) {
    if (wparam != 0) {
      force_quit_ = true;
      RemoveTrayIcon();
    }
    return 0;
  }

  if (wm_taskbar_created_ != 0 && message == wm_taskbar_created_) {
    if (tray_added_) {
      tray_added_ = false;
      EnsureTrayIcon();
    }
    return 0;
  }

  if (wm_wake_instance_ != 0 && message == wm_wake_instance_) {
    if (channel_) {
      channel_->InvokeMethod("onShowWindowRequested", nullptr);
    } else {
      ShowWindowNow();
    }
    return 0;
  }

  if (message == kTrayCallbackMessage) {
    const UINT evt = LOWORD(static_cast<DWORD_PTR>(lparam));
    if (evt == WM_LBUTTONUP || evt == WM_LBUTTONDBLCLK) {
      if (channel_) {
        channel_->InvokeMethod("onShowWindowRequested", nullptr);
      } else {
        ShowWindowNow();
      }
      return 0;
    }
    if (evt == WM_RBUTTONUP || evt == WM_CONTEXTMENU) {
      ShowContextMenu();
      return 0;
    }
    return 0;
  }

  if (message == WM_HOTKEY &&
      static_cast<int>(wparam) == kQuickCaptureHotKeyId) {
    if (channel_) {
      channel_->InvokeMethod("onQuickCaptureRequested", nullptr);
    } else {
      ShowQuickCaptureOverlayNow();
    }
    return 0;
  }

  if (message == WM_COMMAND && HIWORD(wparam) == 0) {
    const UINT cmd = LOWORD(wparam);
    switch (cmd) {
      case kMenuQuickCapture:
        if (channel_) {
          channel_->InvokeMethod("onQuickCaptureRequested", nullptr);
        } else {
          ShowQuickCaptureOverlayNow();
        }
        return 0;
      case kMenuShowWindow:
        if (channel_) {
          channel_->InvokeMethod("onShowWindowRequested", nullptr);
        } else {
          ShowWindowNow();
        }
        return 0;
      case kMenuCopyMcpUrl:
        CopyMcpUrlToClipboard();
        if (channel_ && !is_hidden_) {
          channel_->InvokeMethod("onMcpUrlCopied", nullptr);
        }
        return 0;
      case kMenuTrimMemory:
        if (channel_) {
          channel_->InvokeMethod("onTrimMemoryRequested", nullptr);
        } else {
          TrimWorkingSetBytes();
        }
        return 0;
      case kMenuQuitApp:
        if (channel_) {
          SetTimer(hwnd, kForceQuitTimerId, 3000, nullptr);
          channel_->InvokeMethod("onQuitRequested", nullptr);
        } else {
          QuitNow();
        }
        return 0;
      default:
        break;
    }
  }

  if (message == WM_TIMER && wparam == kForceQuitTimerId) {
    KillTimer(hwnd, kForceQuitTimerId);
    QuitNow();
    return 0;
  }

  return std::nullopt;
}

void TrayManager::OnDestroy() {
  UnregisterQuickCaptureHotKey();
  if (hwnd_ != nullptr) {
    KillTimer(hwnd_, kForceQuitTimerId);
  }
  RemoveTrayIcon();
  channel_.reset();
  hwnd_ = nullptr;
}

void TrayManager::EnsureTrayIcon(bool show_balloon,
                                 const std::wstring& balloon_title,
                                 const std::wstring& balloon_message) {
  if (hwnd_ == nullptr) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
  nid.uCallbackMessage = kTrayCallbackMessage;
  nid.hIcon = tray_icon_;
  CopyTruncatedWide(nid.szTip, sizeof(nid.szTip) / sizeof(wchar_t), tooltip_);

  if (show_balloon && !balloon_message.empty()) {
    nid.uFlags |= NIF_INFO;
    nid.dwInfoFlags = NIIF_INFO;
    CopyTruncatedWide(nid.szInfoTitle,
                      sizeof(nid.szInfoTitle) / sizeof(wchar_t), balloon_title);
    CopyTruncatedWide(nid.szInfo, sizeof(nid.szInfo) / sizeof(wchar_t),
                      balloon_message);
  }

  if (!tray_added_) {
    if (Shell_NotifyIconW(NIM_ADD, &nid) != FALSE) {
      tray_added_ = true;
      nid.uVersion = NOTIFYICON_VERSION_4;
      Shell_NotifyIconW(NIM_SETVERSION, &nid);
    }
  } else {
    Shell_NotifyIconW(NIM_MODIFY, &nid);
  }
}

void TrayManager::UpdateTrayTooltip() {
  if (!tray_added_ || hwnd_ == nullptr) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  nid.uFlags = NIF_TIP;
  CopyTruncatedWide(nid.szTip, sizeof(nid.szTip) / sizeof(wchar_t), tooltip_);
  Shell_NotifyIconW(NIM_MODIFY, &nid);
}

void TrayManager::RemoveTrayIcon() {
  if (!tray_added_ || hwnd_ == nullptr) return;
  NOTIFYICONDATAW nid{};
  nid.cbSize = sizeof(nid);
  nid.hWnd = hwnd_;
  nid.uID = kTrayIconId;
  Shell_NotifyIconW(NIM_DELETE, &nid);
  tray_added_ = false;
}

void TrayManager::ShowContextMenu() {
  if (hwnd_ == nullptr) return;
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) return;

  std::wstring quick_capture_label = L"快速捕获";
  if (!hotkey_label_.empty()) {
    quick_capture_label += L" (" + hotkey_label_ + L")";
  }
  AppendMenuW(menu, MF_STRING, kMenuQuickCapture, quick_capture_label.c_str());
  AppendMenuW(menu, MF_STRING, kMenuShowWindow, L"打开 ExMind 主窗口");
  SetMenuDefaultItem(menu, kMenuShowWindow, FALSE);

  std::wstring status_line = mcp_running_ ? L"本地 MCP：运行中" : L"本地 MCP：未运行";
  if (mcp_running_ && !mcp_url_.empty()) {
    const size_t last_colon = mcp_url_.rfind(L':');
    const size_t slash_after = last_colon == std::wstring::npos
                                   ? std::wstring::npos
                                   : mcp_url_.find(L'/', last_colon);
    if (last_colon != std::wstring::npos && slash_after != std::wstring::npos &&
        slash_after > last_colon + 1) {
      status_line += L" (:" +
                     mcp_url_.substr(last_colon + 1, slash_after - last_colon - 1) +
                     L")";
    }
  }
  AppendMenuW(menu, MF_STRING | MF_GRAYED | MF_DISABLED, kMenuMcpStatus,
              status_line.c_str());
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuCopyMcpUrl, L"复制 MCP 接口地址");
  AppendMenuW(menu, MF_STRING, kMenuTrimMemory, L"立即释放后台内存");
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuQuitApp, L"退出 ExMind");

  POINT pt{};
  GetCursorPos(&pt);
  SetForegroundWindow(hwnd_);
  TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN | TPM_LEFTALIGN, pt.x,
                 pt.y, 0, hwnd_, nullptr);
  PostMessageW(hwnd_, WM_NULL, 0, 0);
  DestroyMenu(menu);
}

void TrayManager::CopyMcpUrlToClipboard() const {
  if (hwnd_ == nullptr || mcp_url_.empty()) return;
  if (!OpenClipboard(hwnd_)) return;
  EmptyClipboard();
  const size_t bytes = (mcp_url_.size() + 1) * sizeof(wchar_t);
  HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, bytes);
  if (mem != nullptr) {
    void* locked = GlobalLock(mem);
    if (locked != nullptr) {
      memcpy(locked, mcp_url_.c_str(), bytes);
      GlobalUnlock(mem);
      SetClipboardData(CF_UNICODETEXT, mem);
    } else {
      GlobalFree(mem);
    }
  }
  CloseClipboard();
}

void TrayManager::ShowWindowNow() {
  if (hwnd_ == nullptr) return;
  if (quick_capture_overlay_active_) {
    quick_capture_overlay_active_ = false;
    SetWindowPos(hwnd_, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    if (has_saved_window_placement_) {
      SetWindowPlacement(hwnd_, &saved_window_placement_);
      has_saved_window_placement_ = false;
    }
  }
  is_hidden_ = false;
  ShowWindow(hwnd_, IsIconic(hwnd_) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(hwnd_);
}

void TrayManager::ShowQuickCaptureOverlayNow() {
  if (hwnd_ == nullptr) return;
  if (!quick_capture_overlay_active_ && is_hidden_) {
    saved_window_placement_.length = sizeof(WINDOWPLACEMENT);
    has_saved_window_placement_ =
        GetWindowPlacement(hwnd_, &saved_window_placement_) != FALSE;

    POINT cursor{};
    GetCursorPos(&cursor);
    HMONITOR monitor = MonitorFromPoint(cursor, MONITOR_DEFAULTTOPRIMARY);
    MONITORINFO mi{};
    mi.cbSize = sizeof(MONITORINFO);
    RECT work_area{0, 0, 1280, 720};
    if (GetMonitorInfoW(monitor, &mi) != FALSE) {
      work_area = mi.rcWork;
    }

    HDC hdc = GetDC(hwnd_);
    const int dpi = hdc != nullptr ? GetDeviceCaps(hdc, LOGPIXELSX) : 96;
    if (hdc != nullptr) {
      ReleaseDC(hwnd_, hdc);
    }
    const double scale = dpi > 0 ? static_cast<double>(dpi) / 96.0 : 1.0;
    const int bar_width = std::min(
        static_cast<int>(600.0 * scale),
        static_cast<int>(work_area.right - work_area.left - 32));
    const int bar_height = static_cast<int>(210.0 * scale);
    const int x =
        work_area.left + ((work_area.right - work_area.left - bar_width) / 2);
    const int y = work_area.top + static_cast<int>(72.0 * scale);

    quick_capture_overlay_active_ = true;
    SetWindowPos(hwnd_, HWND_TOPMOST, x, y, bar_width, bar_height,
                 SWP_SHOWWINDOW);
    is_hidden_ = false;
    SetForegroundWindow(hwnd_);
    return;
  }

  ShowWindow(hwnd_, IsIconic(hwnd_) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(hwnd_);
}

void TrayManager::HideQuickCaptureOverlayNow(bool return_to_tray) {
  if (hwnd_ == nullptr) return;
  if (quick_capture_overlay_active_) {
    quick_capture_overlay_active_ = false;
    SetWindowPos(hwnd_, HWND_NOTOPMOST, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE);
    if (has_saved_window_placement_) {
      SetWindowPlacement(hwnd_, &saved_window_placement_);
      has_saved_window_placement_ = false;
    }
  }
  if (return_to_tray) {
    ShowWindow(hwnd_, SW_HIDE);
    is_hidden_ = true;
  }
}

void TrayManager::UnregisterQuickCaptureHotKey() {
  if (hotkey_registered_ && hwnd_ != nullptr) {
    UnregisterHotKey(hwnd_, kQuickCaptureHotKeyId);
  }
  hotkey_registered_ = false;
}

void TrayManager::HideWindowNow(bool show_balloon,
                                const std::wstring& balloon_title,
                                const std::wstring& balloon_message) {
  if (hwnd_ == nullptr) return;
  EnsureTrayIcon(show_balloon, balloon_title, balloon_message);
  ShowWindow(hwnd_, SW_HIDE);
  is_hidden_ = true;
}

void TrayManager::QuitNow() {
  force_quit_ = true;
  if (hwnd_ != nullptr) {
    KillTimer(hwnd_, kForceQuitTimerId);
  }
  RemoveTrayIcon();
  if (hwnd_ != nullptr) {
    DestroyWindow(hwnd_);
  }
}

// static
int64_t TrayManager::GetWorkingSetBytes() {
  PROCESS_MEMORY_COUNTERS counters{};
  counters.cb = sizeof(counters);
  if (K32GetProcessMemoryInfo(GetCurrentProcess(), &counters,
                              sizeof(counters)) != FALSE) {
    return static_cast<int64_t>(counters.WorkingSetSize);
  }
  return 0;
}

// static
int64_t TrayManager::TrimWorkingSetBytes() {
  SetProcessWorkingSetSizeEx(GetCurrentProcess(), static_cast<SIZE_T>(-1),
                             static_cast<SIZE_T>(-1), 0);
  return GetWorkingSetBytes();
}

// static
bool TrayManager::GetLaunchAtStartup() {
  const std::wstring exe_path = GetCurrentExecutablePath();
  if (exe_path.empty()) return false;
  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kRunRegistrySubKey, 0, KEY_READ, &key) !=
      ERROR_SUCCESS) {
    return false;
  }
  wchar_t value[2048]{};
  DWORD type = 0;
  DWORD size = sizeof(value);
  const LSTATUS status =
      RegQueryValueExW(key, kRunRegistryValueName, nullptr, &type,
                       reinterpret_cast<LPBYTE>(value), &size);
  RegCloseKey(key);
  if (status != ERROR_SUCCESS || (type != REG_SZ && type != REG_EXPAND_SZ)) {
    return false;
  }
  const std::wstring stored = ToLowerCopy(std::wstring(value));
  const std::wstring target = ToLowerCopy(exe_path);
  return stored.find(target) != std::wstring::npos;
}

// static
bool TrayManager::SetLaunchAtStartup(bool enabled) {
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kRunRegistrySubKey, 0, nullptr, 0,
                      KEY_SET_VALUE, nullptr, &key, nullptr) != ERROR_SUCCESS) {
    return false;
  }
  LSTATUS status = ERROR_SUCCESS;
  if (enabled) {
    const std::wstring exe_path = GetCurrentExecutablePath();
    if (exe_path.empty()) {
      RegCloseKey(key);
      return false;
    }
    const std::wstring command = L"\"" + exe_path + L"\" --background";
    const DWORD bytes =
        static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t));
    status = RegSetValueExW(key, kRunRegistryValueName, 0, REG_SZ,
                            reinterpret_cast<const BYTE*>(command.c_str()),
                            bytes);
  } else {
    status = RegDeleteValueW(key, kRunRegistryValueName);
    if (status == ERROR_FILE_NOT_FOUND) {
      status = ERROR_SUCCESS;
    }
  }
  RegCloseKey(key);
  return status == ERROR_SUCCESS;
}

// static
std::wstring TrayManager::Utf8ToWide(const std::string& input) {
  if (input.empty()) return {};
  const int needed = MultiByteToWideChar(
      CP_UTF8, 0, input.data(), static_cast<int>(input.size()), nullptr, 0);
  if (needed <= 0) return {};
  std::wstring out(static_cast<size_t>(needed), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, input.data(), static_cast<int>(input.size()),
                      out.data(), needed);
  return out;
}
