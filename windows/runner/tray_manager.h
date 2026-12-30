#ifndef RUNNER_TRAY_MANAGER_H_
#define RUNNER_TRAY_MANAGER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <optional>
#include <string>

// Manages the Windows notification area (system tray) icon, native context menu,
// single-instance wake notification, startup registry entry, and physical
// working-set memory trimming so ExMind can stay alive headless for local MCP.
class TrayManager {
 public:
  static constexpr wchar_t kSingleInstanceMutexName[] =
      L"Local\\ExMind_Desktop_SingleInstance_v1";
  static constexpr wchar_t kWakeMessageName[] =
      L"ExMind.WakeExistingInstance.v1";

  explicit TrayManager(HINSTANCE hinstance);
  ~TrayManager();

  // Notifies an already-running ExMind window to restore itself (unless
  // |start_hidden| is true). Returns true if the message was posted.
  static bool NotifyExistingInstance(bool start_hidden);

  // Registers the MethodChannel and initializes tray state for |hwnd|.
  void Attach(HWND hwnd,
              flutter::BinaryMessenger* messenger,
              bool start_hidden);

  // Intercepts tray, close, end-session, command, timer, taskbar-restart, and
  // single-instance wake messages.
  std::optional<LRESULT> HandleMessage(HWND hwnd,
                                       UINT message,
                                       WPARAM wparam,
                                       LPARAM lparam) noexcept;

  // Tears down timer, tray icon, and channel during window destruction.
  void OnDestroy();

 private:
  static constexpr UINT kTrayIconId = 1;
  static constexpr UINT kTrayCallbackMessage = WM_APP + 0x201;
  static constexpr UINT_PTR kForceQuitTimerId = 0x4501;
  static constexpr int kQuickCaptureHotKeyId = 0x4510;
  static constexpr UINT kMenuShowWindow = 41001;
  static constexpr UINT kMenuMcpStatus = 41002;
  static constexpr UINT kMenuCopyMcpUrl = 41003;
  static constexpr UINT kMenuTrimMemory = 41004;
  static constexpr UINT kMenuQuitApp = 41005;
  static constexpr UINT kMenuQuickCapture = 41006;

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& method_call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  void EnsureTrayIcon(bool show_balloon = false,
                      const std::wstring& balloon_title = L"",
                      const std::wstring& balloon_message = L"");
  void UpdateTrayTooltip();
  void RemoveTrayIcon();
  void ShowContextMenu();
  void CopyMcpUrlToClipboard() const;
  void ShowWindowNow();
  void HideWindowNow(bool show_balloon,
                     const std::wstring& balloon_title,
                     const std::wstring& balloon_message);
  void ShowQuickCaptureOverlayNow();
  void HideQuickCaptureOverlayNow(bool return_to_tray);
  void UnregisterQuickCaptureHotKey();
  void QuitNow();

  static int64_t GetWorkingSetBytes();
  static int64_t TrimWorkingSetBytes();
  static bool GetLaunchAtStartup();
  static bool SetLaunchAtStartup(bool enabled);
  static std::wstring Utf8ToWide(const std::string& input);

  HINSTANCE hinstance_ = nullptr;
  HWND hwnd_ = nullptr;
  HICON tray_icon_ = nullptr;
  bool tray_added_ = false;
  bool keep_alive_on_close_ = true;
  bool force_quit_ = false;
  bool is_hidden_ = false;
  bool mcp_running_ = false;
  bool hotkey_registered_ = false;
  UINT hotkey_modifiers_ = 0;
  UINT hotkey_vk_ = 0;
  std::wstring hotkey_label_ = L"Ctrl+Alt+N";
  bool quick_capture_overlay_active_ = false;
  bool has_saved_window_placement_ = false;
  WINDOWPLACEMENT saved_window_placement_{};
  std::wstring tooltip_ = L"ExMind";
  std::wstring mcp_url_ = L"http://127.0.0.1:47831/mcp";
  UINT wm_taskbar_created_ = 0;
  UINT wm_wake_instance_ = 0;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_TRAY_MANAGER_H_
