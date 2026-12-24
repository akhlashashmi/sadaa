#ifndef RUNNER_SADA_WINDOWS_BRIDGE_H_
#define RUNNER_SADA_WINDOWS_BRIDGE_H_

#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

#include <flutter/binary_messenger.h>

#include <memory>

// Native Windows bridge connecting Flutter MethodChannel/EventChannel to:
// - sada_core (WASAPI capture/playback via miniaudio, whisper.cpp, sherpa-onnx, spool)
// - Global hotkeys (RegisterHotKey + optional WH_KEYBOARD_LL for Push-to-Talk)
// - System tray icon (Shell_NotifyIconW) & balloon notifications
// - Non-focus-stealing layered GDI+ waveform recording pill (WS_EX_NOACTIVATE)
// - UTF-16 clipboard & optional SendInput auto-paste
// - Native Open/Save ZIP dialogs & HKCU Run autostart
class SadaWindowsBridge {
 public:
  static constexpr UINT kMsgTray = WM_APP + 101;
  static constexpr UINT kMsgRunTask = WM_APP + 102;
  static constexpr UINT kMsgExternalToggle = WM_APP + 103;
  static constexpr UINT kMsgExternalActivate = WM_APP + 104;

  SadaWindowsBridge(HWND host_hwnd, flutter::BinaryMessenger* messenger);
  ~SadaWindowsBridge();

  SadaWindowsBridge(const SadaWindowsBridge&) = delete;
  SadaWindowsBridge& operator=(const SadaWindowsBridge&) = delete;

  // Returns true if message was fully handled by the bridge.
  bool HandleWindowMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);

  bool ShouldMinimizeToTray() const;
  void ShowMainWindow();
  void ToggleCaptureFromExternal();
  void QuitApplication();

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

#endif  // RUNNER_SADA_WINDOWS_BRIDGE_H_
