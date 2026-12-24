#pragma once

#include <flutter_linux/flutter_linux.h>
#include <gtk/gtk.h>

#include <memory>
#include <string>

#include "sada_core/capture_controller.h"

/// Native Linux integration layer bridging Flutter MethodChannel/EventChannel to
/// `sada_core`, X11/Wayland global shortcuts, AppIndicator3 tray, libnotify,
/// non-focus-stealing recording pill, clipboard/auto-paste, and native file dialogs.
class SadaLinuxBridge {
public:
  SadaLinuxBridge(GtkApplication* app, GtkWindow* window, FlBinaryMessenger* messenger);
  ~SadaLinuxBridge();

  SadaLinuxBridge(const SadaLinuxBridge&) = delete;
  SadaLinuxBridge& operator=(const SadaLinuxBridge&) = delete;

  void ToggleCaptureFromExternal();
  void ShowMainWindow();
  bool ShouldMinimizeToTray() const;
  void QuitApplication();

  void OnHotkeyCallback(bool is_press);

private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};
