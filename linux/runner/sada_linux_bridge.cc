#include "sada_linux_bridge.h"

#include <X11/XKBlib.h>
#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <cairo.h>
#include <gdk/gdk.h>
#include <gio/gio.h>
#include <libayatana-appindicator/app-indicator.h>
#include <libnotify/notify.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fstream>
#include <mutex>
#include <sstream>
#include <string>
#include <vector>

#include "sada_core/hardware_profiler.h"
#include "sada_core/json_value.h"

namespace fs = std::filesystem;

namespace {

constexpr const char* kMethodChannel = "com.localecho.app/native_bridge";
constexpr const char* kEventChannel = "com.localecho.app/capture_events";
constexpr const char* kAppId = "dev.akhlasahmed.sadaa";

std::atomic<bool> g_x11_grab_error{false};

int X11GrabErrorHandler(Display*, XErrorEvent* ev) {
  if (ev && (ev->error_code == BadAccess || ev->error_code == BadValue)) {
    g_x11_grab_error.store(true);
  }
  return 0;
}

std::string ResolveDataRoot() {
  const char* xdg = std::getenv("XDG_DATA_HOME");
  fs::path base;
  if (xdg && xdg[0] != '\0') {
    base = fs::path(xdg);
  } else {
    const char* home = std::getenv("HOME");
    base = fs::path(home ? home : "/tmp") / ".local" / "share";
  }
  fs::path root = base / kAppId;
  std::error_code ec;
  fs::create_directories(root, ec);
  return root.string();
}

std::string ResolveAutostartPath() {
  const char* xdg = std::getenv("XDG_CONFIG_HOME");
  fs::path base;
  if (xdg && xdg[0] != '\0') {
    base = fs::path(xdg);
  } else {
    const char* home = std::getenv("HOME");
    base = fs::path(home ? home : "/tmp") / ".config";
  }
  return (base / "autostart" / (std::string(kAppId) + ".desktop")).string();
}

std::string ResolveExecutablePath() {
  char buf[4096] = {};
  const ssize_t n = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
  if (n > 0) {
    buf[n] = '\0';
    return std::string(buf);
  }
  return "sada";
}

std::string ResolveIconsDir() {
  fs::path exe = fs::path(ResolveExecutablePath()).parent_path();
  fs::path bundled = exe / "data" / "icons";
  std::error_code ec;
  if (fs::is_directory(bundled, ec)) return bundled.string();
  return "";
}

std::string DetectDisplayServer() {
  const char* session = std::getenv("XDG_SESSION_TYPE");
  const char* wayland = std::getenv("WAYLAND_DISPLAY");
  if ((session && std::string(session) == "wayland") ||
      (wayland && wayland[0] != '\0')) {
    return "wayland";
  }
  const char* display = std::getenv("DISPLAY");
  if (display && display[0] != '\0') {
    return "x11";
  }
  return "unknown";
}

bool CommandExists(const char* name) {
  const char* path_env = std::getenv("PATH");
  if (!path_env) return false;
  std::istringstream iss(path_env);
  std::string dir;
  std::error_code ec;
  while (std::getline(iss, dir, ':')) {
    if (dir.empty()) continue;
    fs::path candidate = fs::path(dir) / name;
    if (fs::exists(candidate, ec) && !fs::is_directory(candidate, ec)) {
      return true;
    }
  }
  return false;
}

bool ParseAccelerator(const std::string& accel, unsigned int& out_mods, KeySym& out_sym) {
  out_mods = 0;
  out_sym = NoSymbol;
  std::istringstream iss(accel);
  std::string token;
  std::string key_name;

  while (std::getline(iss, token, '+')) {
    while (!token.empty() && token.front() == ' ') token.erase(token.begin());
    while (!token.empty() && token.back() == ' ') token.pop_back();
    std::string lower = token;
    std::transform(lower.begin(), lower.end(), lower.begin(),
                   [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
    if (lower == "ctrl" || lower == "control") {
      out_mods |= ControlMask;
    } else if (lower == "shift") {
      out_mods |= ShiftMask;
    } else if (lower == "alt") {
      out_mods |= Mod1Mask;
    } else if (lower == "super" || lower == "meta" || lower == "win") {
      out_mods |= Mod4Mask;
    } else if (!token.empty()) {
      key_name = token;
    }
  }

  if (key_name.empty()) return false;
  if (key_name == "Space") out_sym = XK_space;
  else if (key_name == "Enter") out_sym = XK_Return;
  else if (key_name == "Tab") out_sym = XK_Tab;
  else if (key_name == "Backslash") out_sym = XK_backslash;
  else if (key_name == "Slash") out_sym = XK_slash;
  else if (key_name == "Period") out_sym = XK_period;
  else if (key_name == "Comma") out_sym = XK_comma;
  else if (key_name == "Semicolon") out_sym = XK_semicolon;
  else if (key_name.size() == 1) {
    char ch = static_cast<char>(std::tolower(static_cast<unsigned char>(key_name[0])));
    out_sym = XStringToKeysym(std::string(1, ch).c_str());
  } else {
    out_sym = XStringToKeysym(key_name.c_str());
  }
  return out_sym != NoSymbol;
}

std::string FormatDuration(int64_t ms) {
  int64_t secs = std::max<int64_t>(0, ms / 1000);
  int64_t mins = secs / 60;
  secs %= 60;
  char buf[32];
  std::snprintf(buf, sizeof(buf), "%02lld:%02lld",
                static_cast<long long>(mins), static_cast<long long>(secs));
  return std::string(buf);
}

FlValue* SpoolRecordToFlValue(const sada_core::SpoolRecord& r) {
  FlValue* map = fl_value_new_map();
  fl_value_set_string_take(map, "id", fl_value_new_string(r.id.c_str()));
  fl_value_set_string_take(map, "audioPath", fl_value_new_string(r.audio_path.c_str()));
  fl_value_set_string_take(map, "durationMs", fl_value_new_int(r.duration_ms));
  fl_value_set_string_take(map, "fileSizeBytes", fl_value_new_int(r.file_size_bytes));
  fl_value_set_string_take(map, "createdAt", fl_value_new_int(r.created_at_ms));
  fl_value_set_string_take(map, "updatedAt", fl_value_new_int(r.updated_at_ms));
  fl_value_set_string_take(map, "state", fl_value_new_string(r.state.c_str()));
  fl_value_set_string_take(map, "retryCount", fl_value_new_int(r.retry_count));
  if (r.has_error) {
    fl_value_set_string_take(map, "lastError", fl_value_new_string(r.last_error.c_str()));
  }
  if (r.has_model_id) {
    fl_value_set_string_take(map, "modelId", fl_value_new_string(r.model_id.c_str()));
  }
  if (r.has_transcript) {
    fl_value_set_string_take(map, "transcriptText", fl_value_new_string(r.transcript_text.c_str()));
  }
  if (r.has_primary_tag) {
    fl_value_set_string_take(map, "primaryTag", fl_value_new_string(r.primary_tag.c_str()));
  }
  FlValue* tags = fl_value_new_list();
  for (const auto& t : r.tags) {
    fl_value_append_take(tags, fl_value_new_string(t.c_str()));
  }
  fl_value_set_string_take(map, "tags", tags);
  return map;
}

}  // namespace

struct SadaLinuxBridge::Impl {
  GtkApplication* app = nullptr;
  GtkWindow* window = nullptr;
  FlMethodChannel* method_channel = nullptr;
  FlEventChannel* event_channel = nullptr;
  bool event_listening = false;
  bool quitting = false;

  std::string data_root;
  std::string icons_dir;
  std::string display_server;
  std::unique_ptr<sada_core::CaptureController> controller;

  // Tray
  AppIndicator* indicator = nullptr;
  GtkWidget* tray_toggle_item = nullptr;

  // X11 global hotkey
  Display* x11_display = nullptr;
  KeyCode grabbed_keycode = 0;
  unsigned int grabbed_mods = 0;
  guint x11_source_id = 0;
  bool hotkey_registered = false;
  std::string hotkey_error;

  // Compact non-focus-stealing recording pill (X11 popup)
  GtkWidget* pill_window = nullptr;
  GtkWidget* pill_area = nullptr;
  int64_t pill_elapsed_ms = 0;
  double pill_amp = 0.0;

  std::mutex event_mutex;

  void InitChannels(FlBinaryMessenger* messenger) {
    g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
    method_channel = fl_method_channel_new(messenger, kMethodChannel, FL_METHOD_CODEC(codec));
    fl_method_channel_set_method_call_handler(method_channel, MethodCallCb, this, nullptr);

    event_channel = fl_event_channel_new(messenger, kEventChannel, FL_METHOD_CODEC(codec));
    fl_event_channel_set_stream_handlers(event_channel, EventListenCb, EventCancelCb, this, nullptr);
  }

  void PostUiEvent(FlValue* val) {
    if (!event_listening || !event_channel) {
      fl_value_unref(val);
      return;
    }
    struct Payload {
      Impl* self;
      FlValue* value;
    };
    auto* p = new Payload{this, val};
    g_idle_add(
        [](gpointer data) -> gboolean {
          std::unique_ptr<Payload> payload(static_cast<Payload*>(data));
          if (payload->self->event_listening && payload->self->event_channel) {
            g_autoptr(GError) err = nullptr;
            fl_event_channel_send(payload->self->event_channel, payload->value, nullptr, &err);
          }
          fl_value_unref(payload->value);
          return G_SOURCE_REMOVE;
        },
        p);
  }

  void InitController() {
    data_root = ResolveDataRoot();
    icons_dir = ResolveIconsDir();
    display_server = DetectDisplayServer();

    sada_core::ControllerCallbacks cbs;
    cbs.on_capture_started = [this](const std::string& id, const std::string& path, int64_t created) {
      FlValue* map = fl_value_new_map();
      fl_value_set_string_take(map, "type", fl_value_new_string("capture_started"));
      fl_value_set_string_take(map, "recordingId", fl_value_new_string(id.c_str()));
      fl_value_set_string_take(map, "audioPath", fl_value_new_string(path.c_str()));
      fl_value_set_string_take(map, "createdAt", fl_value_new_int(created));
      PostUiEvent(map);

      g_idle_add(
          [](gpointer d) -> gboolean {
            auto* s = static_cast<Impl*>(d);
            s->UpdateTrayState(true);
            s->ShowPill(true);
            return G_SOURCE_REMOVE;
          },
          this);
    };

    cbs.on_capture_tick = [this](const std::string& id, int64_t dur_ms, double amp) {
      FlValue* map = fl_value_new_map();
      fl_value_set_string_take(map, "type", fl_value_new_string("capture_tick"));
      fl_value_set_string_take(map, "recordingId", fl_value_new_string(id.c_str()));
      fl_value_set_string_take(map, "durationMs", fl_value_new_int(dur_ms));
      fl_value_set_string_take(map, "amplitude", fl_value_new_float(amp));
      PostUiEvent(map);

      struct TickData {
        Impl* self;
        int64_t ms;
        double amp;
      };
      g_idle_add(
          [](gpointer d) -> gboolean {
            std::unique_ptr<TickData> td(static_cast<TickData*>(d));
            td->self->pill_elapsed_ms = td->ms;
            td->self->pill_amp = std::max(td->amp, td->self->pill_amp * 0.65);
            if (td->self->pill_area) {
              gtk_widget_queue_draw(td->self->pill_area);
            }
            return G_SOURCE_REMOVE;
          },
          new TickData{this, dur_ms, amp});
    };

    cbs.on_capture_stopped = [this](const sada_core::CaptureStopResult& r) {
      FlValue* map = fl_value_new_map();
      fl_value_set_string_take(map, "type", fl_value_new_string("capture_stopped"));
      fl_value_set_string_take(map, "recordingId", fl_value_new_string(r.id.c_str()));
      fl_value_set_string_take(map, "audioPath", fl_value_new_string(r.audio_path.c_str()));
      fl_value_set_string_take(map, "durationMs", fl_value_new_int(r.duration_ms));
      fl_value_set_string_take(map, "fileSizeBytes", fl_value_new_int(r.file_size_bytes));
      fl_value_set_string_take(map, "createdAt", fl_value_new_int(r.created_at_ms));
      PostUiEvent(map);

      g_idle_add(
          [](gpointer d) -> gboolean {
            auto* s = static_cast<Impl*>(d);
            s->UpdateTrayState(false);
            s->ShowPill(false);
            s->SendNotification("Sadaa", "Saved — transcribing offline…");
            return G_SOURCE_REMOVE;
          },
          this);
    };

    cbs.on_capture_aborted = [this](const std::string& reason) {
      FlValue* map = fl_value_new_map();
      fl_value_set_string_take(map, "type", fl_value_new_string("capture_aborted"));
      fl_value_set_string_take(map, "message", fl_value_new_string(reason.c_str()));
      PostUiEvent(map);

      g_idle_add(
          [](gpointer d) -> gboolean {
            auto* s = static_cast<Impl*>(d);
            s->UpdateTrayState(false);
            s->ShowPill(false);
            return G_SOURCE_REMOVE;
          },
          this);
    };

    cbs.on_error = [this](const std::string& err) {
      FlValue* map = fl_value_new_map();
      fl_value_set_string_take(map, "type", fl_value_new_string("error"));
      fl_value_set_string_take(map, "message", fl_value_new_string(err.c_str()));
      PostUiEvent(map);
    };

    cbs.on_queue_updated = [this](const std::string& id) {
      FlValue* map = fl_value_new_map();
      fl_value_set_string_take(map, "type", fl_value_new_string("transcription_updated"));
      fl_value_set_string_take(map, "recordingId", fl_value_new_string(id.c_str()));
      PostUiEvent(map);
    };

    cbs.on_transcription_completed = [this](const sada_core::SpoolRecord& rec) {
      struct DoneData {
        Impl* self;
        std::string text;
      };
      g_idle_add(
          [](gpointer d) -> gboolean {
            std::unique_ptr<DoneData> dd(static_cast<DoneData*>(d));
            const auto cfg = dd->self->controller->config().snapshot();
            if (cfg.auto_copy_on_complete && !dd->text.empty()) {
              dd->self->CopyToClipboard(dd->text);
              if (cfg.auto_paste_on_complete) {
                dd->self->TryAutoPaste();
              }
            }
            const std::string snippet = dd->text.size() > 140
                ? dd->text.substr(0, 140) + "…"
                : (dd->text.empty() ? "Empty transcript" : dd->text);
            dd->self->SendNotification("Transcript Ready", snippet.c_str());
            return G_SOURCE_REMOVE;
          },
          new DoneData{this, rec.transcript_text});
    };

    cbs.on_playback_tick = [this](int64_t pos_ms, int64_t dur_ms) {
      FlValue* map = fl_value_new_map();
      fl_value_set_string_take(map, "type", fl_value_new_string("playback_tick"));
      fl_value_set_string_take(map, "positionMs", fl_value_new_int(pos_ms));
      fl_value_set_string_take(map, "durationMs", fl_value_new_int(dur_ms));
      PostUiEvent(map);
    };

    cbs.on_playback_completed = [this](int64_t dur_ms) {
      FlValue* map = fl_value_new_map();
      fl_value_set_string_take(map, "type", fl_value_new_string("playback_completed"));
      fl_value_set_string_take(map, "positionMs", fl_value_new_int(dur_ms));
      fl_value_set_string_take(map, "durationMs", fl_value_new_int(dur_ms));
      PostUiEvent(map);
    };

    controller = std::make_unique<sada_core::CaptureController>(data_root, std::move(cbs));
    controller->start_background();

    notify_init("Sadaa");
    InitTray();
    CreateRecordingPill();

    const auto cfg = controller->config().snapshot();
    std::string hk_err;
    RegisterHotkey(cfg.hotkey, hk_err);
  }

  void InitTray() {
    if (icons_dir.empty()) return;
    indicator = app_indicator_new(
        kAppId,
        "sada",
        APP_INDICATOR_CATEGORY_APPLICATION_STATUS);
    app_indicator_set_icon_theme_path(indicator, icons_dir.c_str());
    app_indicator_set_status(indicator, APP_INDICATOR_STATUS_ACTIVE);
    app_indicator_set_title(indicator, "Sadaa");

    GtkWidget* menu = gtk_menu_new();
    tray_toggle_item = gtk_menu_item_new_with_label("Start Recording");
    g_signal_connect(
        tray_toggle_item,
        "activate",
        G_CALLBACK(+[](GtkMenuItem*, gpointer d) {
          static_cast<Impl*>(d)->controller->toggle_capture();
        }),
        this);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), tray_toggle_item);

    GtkWidget* open_item = gtk_menu_item_new_with_label("Open Sadaa");
    g_signal_connect(
        open_item,
        "activate",
        G_CALLBACK(+[](GtkMenuItem*, gpointer d) {
          static_cast<Impl*>(d)->ShowWindow();
        }),
        this);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), open_item);

    gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());

    GtkWidget* quit_item = gtk_menu_item_new_with_label("Quit");
    g_signal_connect(
        quit_item,
        "activate",
        G_CALLBACK(+[](GtkMenuItem*, gpointer d) {
          auto* s = static_cast<Impl*>(d);
          s->quitting = true;
          s->controller->shutdown();
          g_application_quit(G_APPLICATION(s->app));
        }),
        this);
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), quit_item);

    gtk_widget_show_all(menu);
    app_indicator_set_menu(indicator, GTK_MENU(menu));
  }

  void UpdateTrayState(bool recording) {
    if (!indicator) return;
    app_indicator_set_icon_full(
        indicator,
        recording ? "sada-recording" : "sada",
        recording ? "Sadaa Recording" : "Sada Ready");
    if (tray_toggle_item) {
      gtk_menu_item_set_label(
          GTK_MENU_ITEM(tray_toggle_item),
          recording ? "Stop & Transcribe" : "Start Recording");
    }
  }

  void CreateRecordingPill() {
    pill_window = gtk_window_new(GTK_WINDOW_POPUP);
    gtk_window_set_decorated(GTK_WINDOW(pill_window), FALSE);
    gtk_window_set_skip_taskbar_hint(GTK_WINDOW(pill_window), TRUE);
    gtk_window_set_skip_pager_hint(GTK_WINDOW(pill_window), TRUE);
    gtk_window_set_keep_above(GTK_WINDOW(pill_window), TRUE);
    gtk_window_set_accept_focus(GTK_WINDOW(pill_window), FALSE);
    gtk_window_set_default_size(GTK_WINDOW(pill_window), 116, 38);
    gtk_widget_set_app_paintable(pill_window, TRUE);

    GdkScreen* screen = gtk_widget_get_screen(pill_window);
    GdkVisual* visual = gdk_screen_get_rgba_visual(screen);
    if (visual) {
      gtk_widget_set_visual(pill_window, visual);
    }

    pill_area = gtk_drawing_area_new();
    gtk_widget_set_size_request(pill_area, 116, 38);
    g_signal_connect(pill_area, "draw", G_CALLBACK(DrawPillCb), this);
    gtk_container_add(GTK_CONTAINER(pill_window), pill_area);

    gtk_widget_add_events(pill_window, GDK_BUTTON_PRESS_MASK);
    g_signal_connect(
        pill_window,
        "button-press-event",
        G_CALLBACK(+[](GtkWidget*, GdkEventButton*, gpointer d) -> gboolean {
          static_cast<Impl*>(d)->controller->stop_capture();
          return TRUE;
        }),
        this);
  }

  static gboolean DrawPillCb(GtkWidget*, cairo_t* cr, gpointer data) {
    auto* s = static_cast<Impl*>(data);
    const double w = 116.0;
    const double h = 38.0;
    const double r = h / 2.0;

    cairo_set_operator(cr, CAIRO_OPERATOR_SOURCE);
    cairo_set_source_rgba(cr, 0, 0, 0, 0);
    cairo_paint(cr);
    cairo_set_operator(cr, CAIRO_OPERATOR_OVER);

    // Rounded obsidian capsule with hairline border
    cairo_new_sub_path(cr);
    cairo_arc(cr, w - r, r, r - 0.75, -M_PI / 2, M_PI / 2);
    cairo_arc(cr, r, r, r - 0.75, M_PI / 2, 3 * M_PI / 2);
    cairo_close_path(cr);
    cairo_set_source_rgba(cr, 0.06, 0.06, 0.07, 0.94);
    cairo_fill_preserve(cr);
    cairo_set_source_rgba(cr, 1, 1, 1, 0.25);
    cairo_set_line_width(cr, 1.0);
    cairo_stroke(cr);

    // Live 4-bar waveform
    const double level = std::clamp(s->pill_amp, 0.08, 1.0);
    const double factors[4] = {0.52, 1.0, 0.78, 0.44};
    cairo_set_source_rgba(cr, 1, 1, 1, 1);
    for (int i = 0; i < 4; ++i) {
      const double bh = std::clamp(4.0 + 12.0 * level * factors[i], 4.0, 16.0);
      const double bx = 14.0 + i * 5.5;
      const double by = (h - bh) / 2.0;
      cairo_rectangle(cr, bx, by, 2.8, bh);
    }
    cairo_fill(cr);

    // Timer
    const std::string t = FormatDuration(s->pill_elapsed_ms);
    cairo_select_font_face(cr, "Sans", CAIRO_FONT_SLANT_NORMAL, CAIRO_FONT_WEIGHT_NORMAL);
    cairo_set_font_size(cr, 12.5);
    cairo_set_source_rgba(cr, 1, 1, 1, 1);
    cairo_move_to(cr, 42.0, 23.5);
    cairo_show_text(cr, t.c_str());

    // Compact stop square
    cairo_rectangle(cr, 92.0, 13.0, 11.0, 11.0);
    cairo_fill(cr);
    return TRUE;
  }

  void ShowPill(bool show) {
    if (!pill_window) return;
    if (!show || !controller->config().snapshot().show_overlay_pill) {
      gtk_widget_hide(pill_window);
      return;
    }
    if (display_server == "x11") {
      GdkDisplay* display = gdk_display_get_default();
      GdkMonitor* mon = display ? gdk_display_get_primary_monitor(display) : nullptr;
      if (mon) {
        GdkRectangle geo{};
        gdk_monitor_get_geometry(mon, &geo);
        gtk_window_move(
            GTK_WINDOW(pill_window),
            geo.x + (geo.width - 116) / 2,
            geo.y + geo.height - 96);
      }
      pill_elapsed_ms = 0;
      pill_amp = 0.08;
      gtk_widget_show_all(pill_window);
    }
  }

  void ShowWindow() {
    if (!window) return;
    gtk_window_deiconify(window);
    gtk_widget_show(GTK_WIDGET(window));
    gtk_window_present(window);
  }

  void SendNotification(const char* title, const char* body) {
    NotifyNotification* n = notify_notification_new(title, body, "sada");
    if (n) {
      notify_notification_set_timeout(n, 4500);
      notify_notification_show(n, nullptr);
      g_object_unref(n);
    }
  }

  void CopyToClipboard(const std::string& text) {
    GtkClipboard* cb = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
    if (cb) {
      gtk_clipboard_set_text(cb, text.c_str(), static_cast<gint>(text.size()));
      gtk_clipboard_store(cb);
    }
  }

  void TryAutoPaste() {
    if (display_server == "x11" && CommandExists("xdotool")) {
      g_spawn_command_line_async("xdotool key --clearmodifiers ctrl+v", nullptr);
    } else if (display_server == "wayland" && CommandExists("wtype")) {
      g_spawn_command_line_async("wtype -M ctrl v -m ctrl", nullptr);
    }
  }

  bool AutoPasteSupported() const {
    if (display_server == "x11") return CommandExists("xdotool");
    if (display_server == "wayland") return CommandExists("wtype");
    return false;
  }

  void UnregisterX11Hotkey() {
    if (x11_source_id != 0) {
      g_source_remove(x11_source_id);
      x11_source_id = 0;
    }
    if (x11_display && grabbed_keycode != 0) {
      Window root = DefaultRootWindow(x11_display);
      const unsigned int lock_masks[4] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};
      for (unsigned int lm : lock_masks) {
        XUngrabKey(x11_display, grabbed_keycode, grabbed_mods | lm, root);
      }
      XFlush(x11_display);
      grabbed_keycode = 0;
    }
    hotkey_registered = false;
  }

  bool RegisterHotkey(const std::string& accel, std::string& out_error) {
    UnregisterX11Hotkey();
    hotkey_error.clear();

    if (display_server == "wayland") {
      hotkey_registered = false;
      hotkey_error = "Bind \"sadaa --toggle\" in your Wayland shortcut settings.";
      out_error.clear();
      return true;
    }

    if (display_server != "x11") {
      hotkey_error = "Global hotkeys require X11 or Wayland.";
      out_error = hotkey_error;
      return false;
    }

    unsigned int mods = 0;
    KeySym sym = NoSymbol;
    if (!ParseAccelerator(accel, mods, sym)) {
      hotkey_error = "Unsupported shortcut format.";
      out_error = hotkey_error;
      return false;
    }

    if (!x11_display) {
      x11_display = XOpenDisplay(nullptr);
      if (!x11_display) {
        hotkey_error = "Failed to open X11 display for global shortcut.";
        out_error = hotkey_error;
        return false;
      }
    }

    const KeyCode kc = XKeysymToKeycode(x11_display, sym);
    if (kc == 0) {
      hotkey_error = "Key not mapped on current keyboard layout.";
      out_error = hotkey_error;
      return false;
    }

    Window root = DefaultRootWindow(x11_display);
    g_x11_grab_error.store(false);
    XErrorHandler old_handler = XSetErrorHandler(X11GrabErrorHandler);
    const unsigned int lock_masks[4] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};
    for (unsigned int lm : lock_masks) {
      XGrabKey(x11_display, kc, mods | lm, root, False, GrabModeAsync, GrabModeAsync);
    }
    XSync(x11_display, False);
    XSetErrorHandler(old_handler);

    if (g_x11_grab_error.load()) {
      for (unsigned int lm : lock_masks) {
        XUngrabKey(x11_display, kc, mods | lm, root);
      }
      XFlush(x11_display);
      hotkey_error = "Shortcut already used by another app.";
      out_error = hotkey_error;
      return false;
    }

    grabbed_keycode = kc;
    grabbed_mods = mods;
    hotkey_registered = true;

    x11_source_id = g_timeout_add(
        20,
        [](gpointer d) -> gboolean {
          auto* s = static_cast<Impl*>(d);
          if (!s->x11_display) return G_SOURCE_REMOVE;
          while (XPending(s->x11_display) > 0) {
            XEvent ev{};
            XNextEvent(s->x11_display, &ev);
            if (ev.type == KeyPress && ev.xkey.keycode == s->grabbed_keycode) {
              s->controller->handle_hotkey_down();
            } else if (ev.type == KeyRelease && ev.xkey.keycode == s->grabbed_keycode) {
              s->controller->handle_hotkey_up();
            }
          }
          return G_SOURCE_CONTINUE;
        },
        this);

    controller->config().mutate([&](sada_core::SadaConfig& c) { c.hotkey = accel; });
    return true;
  }

  void UpdateAutostart(bool enable) {
    const std::string path = ResolveAutostartPath();
    std::error_code ec;
    if (!enable) {
      fs::remove(path, ec);
      return;
    }
    fs::create_directories(fs::path(path).parent_path(), ec);
    std::ofstream ofs(path, std::ios::trunc);
    if (!ofs.is_open()) return;
    ofs << "[Desktop Entry]\n"
        << "Type=Application\n"
        << "Name=Sada\n"
        << "Exec=\"" << ResolveExecutablePath() << "\"\n"
        << "Icon=sada\n"
        << "Terminal=false\n"
        << "X-GNOME-Autostart-enabled=true\n";
  }

  FlValue* BuildDesktopStatusMap() const {
    const auto cfg = controller->config().snapshot();
    FlValue* map = fl_value_new_map();
    fl_value_set_string_take(map, "hotkey", fl_value_new_string(cfg.hotkey.c_str()));
    fl_value_set_string_take(map, "hotkeyMode", fl_value_new_string(cfg.hotkey_mode.c_str()));
    fl_value_set_string_take(map, "hotkeyRegistered", fl_value_new_bool(hotkey_registered));
    if (!hotkey_error.empty()) {
      fl_value_set_string_take(map, "hotkeyError", fl_value_new_string(hotkey_error.c_str()));
    }
    fl_value_set_string_take(map, "displayServer", fl_value_new_string(display_server.c_str()));
    fl_value_set_string_take(map, "launchAtLogin", fl_value_new_bool(cfg.launch_at_login));
    fl_value_set_string_take(map, "minimizeToTray", fl_value_new_bool(cfg.minimize_to_tray));
    fl_value_set_string_take(map, "autoCopyOnComplete", fl_value_new_bool(cfg.auto_copy_on_complete));
    fl_value_set_string_take(map, "autoPasteOnComplete", fl_value_new_bool(cfg.auto_paste_on_complete));
    fl_value_set_string_take(map, "showOverlayPill", fl_value_new_bool(cfg.show_overlay_pill));
    fl_value_set_string_take(map, "autoPasteSupported", fl_value_new_bool(AutoPasteSupported()));
    return map;
  }

  static FlMethodErrorResponse* EventListenCb(FlEventChannel*, FlValue*, gpointer user_data) {
    static_cast<Impl*>(user_data)->event_listening = true;
    return nullptr;
  }

  static FlMethodErrorResponse* EventCancelCb(FlEventChannel*, FlValue*, gpointer user_data) {
    static_cast<Impl*>(user_data)->event_listening = false;
    return nullptr;
  }

  static void MethodCallCb(FlMethodChannel*, FlMethodCall* call, gpointer user_data) {
    auto* self = static_cast<Impl*>(user_data);
    const std::string method = fl_method_call_get_name(call);
    FlValue* args = fl_method_call_get_args(call);

    auto get_str = [&](const char* key) -> std::string {
      if (!args || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return "";
      FlValue* v = fl_value_lookup_string(args, key);
      return (v && fl_value_get_type(v) == FL_VALUE_TYPE_STRING)
          ? std::string(fl_value_get_string(v))
          : "";
    };
    auto get_has = [&](const char* key) -> bool {
      return args && fl_value_get_type(args) == FL_VALUE_TYPE_MAP &&
             fl_value_lookup_string(args, key) != nullptr;
    };
    auto get_bool = [&](const char* key, bool fallback = false) -> bool {
      if (!get_has(key)) return fallback;
      FlValue* v = fl_value_lookup_string(args, key);
      return fl_value_get_type(v) == FL_VALUE_TYPE_BOOL ? fl_value_get_bool(v) : fallback;
    };
    auto get_int = [&](const char* key, int64_t fallback = 0) -> int64_t {
      if (!get_has(key)) return fallback;
      FlValue* v = fl_value_lookup_string(args, key);
      return fl_value_get_type(v) == FL_VALUE_TYPE_INT ? fl_value_get_int(v) : fallback;
    };

    if (method == "getDeviceProfile") {
      const auto p = sada_core::HardwareProfiler::detect();
      g_autoptr(FlValue) res = fl_value_new_map();
      fl_value_set_string_take(res, "isArm64", fl_value_new_bool(p.is_arm64));
      fl_value_set_string_take(res, "isDesktop", fl_value_new_bool(p.is_desktop));
      fl_value_set_string_take(res, "hasAvx2", fl_value_new_bool(p.has_avx2));
      fl_value_set_string_take(res, "hasNeon", fl_value_new_bool(p.has_neon));
      fl_value_set_string_take(res, "hasFp16", fl_value_new_bool(p.has_fp16));
      fl_value_set_string_take(res, "hasDotProd", fl_value_new_bool(p.has_dotprod));
      fl_value_set_string_take(res, "totalRamMb", fl_value_new_int(p.total_ram_mb));
      fl_value_set_string_take(res, "cpuCores", fl_value_new_int(p.cpu_cores));
      fl_value_set_string_take(res, "socModel", fl_value_new_string(p.cpu_model.c_str()));
      fl_value_set_string_take(res, "arch", fl_value_new_string(p.arch.c_str()));
      fl_value_set_string_take(res, "osName", fl_value_new_string(p.os_name.c_str()));
      fl_method_call_respond_success(call, res, nullptr);
      return;
    }

    if (method == "startCapture") {
      std::string id, err;
      if (self->controller->start_capture(id, err)) {
        g_autoptr(FlValue) res = fl_value_new_string(id.c_str());
        fl_method_call_respond_success(call, res, nullptr);
      } else {
        fl_method_call_respond_error(call, "START_CAPTURE_ERROR", err.c_str(), nullptr, nullptr);
      }
      return;
    }

    if (method == "stopCapture") {
      const auto r = self->controller->stop_capture();
      g_autoptr(FlValue) res = fl_value_new_map();
      fl_value_set_string_take(res, "id", fl_value_new_string(r.id.c_str()));
      fl_value_set_string_take(res, "audioPath", fl_value_new_string(r.audio_path.c_str()));
      fl_value_set_string_take(res, "durationMs", fl_value_new_int(r.duration_ms));
      fl_value_set_string_take(res, "fileSizeBytes", fl_value_new_int(r.file_size_bytes));
      fl_value_set_string_take(res, "createdAt", fl_value_new_int(r.created_at_ms));
      fl_method_call_respond_success(call, res, nullptr);
      return;
    }

    if (method == "isCapturing") {
      g_autoptr(FlValue) res = fl_value_new_bool(self->controller->is_capturing());
      fl_method_call_respond_success(call, res, nullptr);
      return;
    }

    if (method == "syncNativeConfig") {
      self->controller->config().mutate([&](sada_core::SadaConfig& c) {
        if (get_has("modelPath")) c.model_path = get_str("modelPath");
        if (get_has("engineType")) c.engine_type = get_str("engineType");
        if (get_has("threads")) c.threads = static_cast<int>(get_int("threads", c.threads));
        if (get_has("deleteAudioAfterTranscribe")) {
          c.delete_audio_after_transcribe = get_bool("deleteAudioAfterTranscribe", c.delete_audio_after_transcribe);
        }
        if (get_has("language")) c.language = get_str("language");
        if (get_has("highAccuracy")) c.high_accuracy = get_bool("highAccuracy", c.high_accuracy);
        if (get_has("dbPath")) c.db_path = get_str("dbPath");
      });
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    if (method == "enqueueTranscription") {
      self->controller->config().mutate([&](sada_core::SadaConfig& c) {
        if (get_has("modelPath")) c.model_path = get_str("modelPath");
        if (get_has("engineType")) c.engine_type = get_str("engineType");
        if (get_has("threads")) c.threads = static_cast<int>(get_int("threads", c.threads));
      });
      self->controller->wake_worker();
      g_autoptr(FlValue) res = fl_value_new_bool(TRUE);
      fl_method_call_respond_success(call, res, nullptr);
      return;
    }

    if (method == "enqueueRecordingJob") {
      self->controller->config().mutate([&](sada_core::SadaConfig& c) {
        if (get_has("modelPath")) c.model_path = get_str("modelPath");
        if (get_has("engineType")) c.engine_type = get_str("engineType");
        if (get_has("threads")) c.threads = static_cast<int>(get_int("threads", c.threads));
      });
      sada_core::SpoolRecord rec;
      rec.id = get_str("id");
      rec.audio_path = get_str("audioPath");
      rec.duration_ms = get_int("durationMs");
      rec.file_size_bytes = get_int("fileSizeBytes");
      rec.created_at_ms = get_int("createdAt", sada_core::now_epoch_ms());
      rec.state = "queued";
      if (!rec.id.empty() && !rec.audio_path.empty()) {
        self->controller->enqueue_recording_job(rec);
      }
      g_autoptr(FlValue) res = fl_value_new_bool(TRUE);
      fl_method_call_respond_success(call, res, nullptr);
      return;
    }

    if (method == "drainQueueEvents") {
      const auto snap = self->controller->spool().drain_snapshot();
      g_autoptr(FlValue) res = fl_value_new_map();
      FlValue* pending = fl_value_new_list();
      for (const auto& r : snap.pending) fl_value_append_take(pending, SpoolRecordToFlValue(r));
      FlValue* completed = fl_value_new_list();
      for (const auto& r : snap.completed) fl_value_append_take(completed, SpoolRecordToFlValue(r));
      fl_value_set_string_take(res, "pending", pending);
      fl_value_set_string_take(res, "completed", completed);
      fl_method_call_respond_success(call, res, nullptr);
      return;
    }

    if (method == "ackCompletedEvents") {
      std::vector<std::string> ids;
      if (get_has("ids")) {
        FlValue* list = fl_value_lookup_string(args, "ids");
        if (list && fl_value_get_type(list) == FL_VALUE_TYPE_LIST) {
          for (size_t i = 0; i < fl_value_get_length(list); ++i) {
            FlValue* item = fl_value_get_list_value(list, i);
            if (item && fl_value_get_type(item) == FL_VALUE_TYPE_STRING) {
              ids.emplace_back(fl_value_get_string(item));
            }
          }
        }
      }
      self->controller->spool().acknowledge_completed(ids);
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    if (method == "removeQueuedRecording") {
      const std::string id = get_str("id");
      if (!id.empty()) self->controller->spool().remove_everywhere(id);
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    if (method == "playAudio") {
      const std::string path = get_str("audioPath");
      int64_t dur = 0;
      std::string err;
      if (self->controller->audio().play_file(path, dur, err)) {
        g_autoptr(FlValue) res = fl_value_new_int(dur);
        fl_method_call_respond_success(call, res, nullptr);
      } else {
        fl_method_call_respond_error(call, "PLAYBACK_ERROR", err.c_str(), nullptr, nullptr);
      }
      return;
    }

    if (method == "pauseAudio") {
      self->controller->audio().pause_playback();
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    if (method == "stopAudio") {
      self->controller->audio().stop_playback();
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    if (method == "seekAudio") {
      self->controller->audio().seek_playback(get_int("positionMs"));
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    if (method == "getAudioPlaybackState") {
      const auto st = self->controller->audio().playback_state();
      g_autoptr(FlValue) res = fl_value_new_map();
      fl_value_set_string_take(res, "positionMs", fl_value_new_int(st.position_ms));
      fl_value_set_string_take(res, "durationMs", fl_value_new_int(st.duration_ms));
      fl_value_set_string_take(res, "isPlaying", fl_value_new_bool(st.is_playing));
      fl_method_call_respond_success(call, res, nullptr);
      return;
    }

    if (method == "pickBackupZip") {
      GtkFileChooserNative* dlg = gtk_file_chooser_native_new(
          "Import Sadaa Backup",
          self->window,
          GTK_FILE_CHOOSER_ACTION_OPEN,
          "Import",
          "Cancel");
      GtkFileFilter* filter = gtk_file_filter_new();
      gtk_file_filter_set_name(filter, "ZIP Backup (*.zip)");
      gtk_file_filter_add_pattern(filter, "*.zip");
      gtk_file_chooser_add_filter(GTK_FILE_CHOOSER(dlg), filter);
      if (gtk_native_dialog_run(GTK_NATIVE_DIALOG(dlg)) == GTK_RESPONSE_ACCEPT) {
        gchar* chosen = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dlg));
        if (chosen) {
          fs::path tmp_dir = fs::path("/tmp/sadaa_imports");
          std::error_code ec;
          fs::create_directories(tmp_dir, ec);
          fs::path copy_dest = tmp_dir / ("import_" + std::to_string(sada_core::now_epoch_ms()) + ".zip");
          fs::copy_file(chosen, copy_dest, fs::copy_options::overwrite_existing, ec);
          g_free(chosen);
          if (!ec) {
            g_autoptr(FlValue) res = fl_value_new_string(copy_dest.c_str());
            fl_method_call_respond_success(call, res, nullptr);
            g_object_unref(dlg);
            return;
          }
        }
      }
      g_object_unref(dlg);
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    if (method == "saveBackupZip") {
      const std::string src = get_str("sourcePath");
      const std::string suggested = get_str("suggestedName");
      GtkFileChooserNative* dlg = gtk_file_chooser_native_new(
          "Save Sadaa Backup",
          self->window,
          GTK_FILE_CHOOSER_ACTION_SAVE,
          "Save",
          "Cancel");
      gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(dlg), TRUE);
      if (!suggested.empty()) {
        gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(dlg), suggested.c_str());
      }
      if (gtk_native_dialog_run(GTK_NATIVE_DIALOG(dlg)) == GTK_RESPONSE_ACCEPT) {
        gchar* chosen = gtk_file_chooser_get_filename(GTK_FILE_CHOOSER(dlg));
        if (chosen) {
          std::error_code ec;
          fs::copy_file(src, chosen, fs::copy_options::overwrite_existing, ec);
          std::string dest_str(chosen);
          g_free(chosen);
          g_object_unref(dlg);
          if (ec) {
            fl_method_call_respond_error(call, "SAVE_ERROR", ec.message().c_str(), nullptr, nullptr);
          } else {
            g_autoptr(FlValue) res = fl_value_new_string(dest_str.c_str());
            fl_method_call_respond_success(call, res, nullptr);
          }
          return;
        }
      }
      g_object_unref(dlg);
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    if (method == "getDesktopCaptureStatus") {
      g_autoptr(FlValue) res = self->BuildDesktopStatusMap();
      fl_method_call_respond_success(call, res, nullptr);
      return;
    }

    if (method == "registerGlobalHotkey") {
      const std::string accel = get_str("accelerator");
      std::string err;
      if (self->RegisterHotkey(accel, err)) {
        fl_method_call_respond_success(call, nullptr, nullptr);
      } else {
        fl_method_call_respond_error(call, "HOTKEY_CONFLICT", err.c_str(), nullptr, nullptr);
      }
      return;
    }

    if (method == "setHotkeyMode") {
      const std::string mode = get_str("mode");
      self->controller->config().mutate([&](sada_core::SadaConfig& c) {
        c.hotkey_mode = (mode == "push_to_talk") ? "push_to_talk" : "toggle";
      });
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    if (method == "setDesktopPreferences") {
      const auto updated = self->controller->config().mutate([&](sada_core::SadaConfig& c) {
        if (get_has("launchAtLogin")) c.launch_at_login = get_bool("launchAtLogin", c.launch_at_login);
        if (get_has("minimizeToTray")) c.minimize_to_tray = get_bool("minimizeToTray", c.minimize_to_tray);
        if (get_has("autoCopyOnComplete")) {
          c.auto_copy_on_complete = get_bool("autoCopyOnComplete", c.auto_copy_on_complete);
        }
        if (get_has("autoPasteOnComplete")) {
          c.auto_paste_on_complete = get_bool("autoPasteOnComplete", c.auto_paste_on_complete);
        }
        if (get_has("showOverlayPill")) {
          c.show_overlay_pill = get_bool("showOverlayPill", c.show_overlay_pill);
        }
      });
      if (get_has("launchAtLogin")) {
        self->UpdateAutostart(updated.launch_at_login);
      }
      fl_method_call_respond_success(call, nullptr, nullptr);
      return;
    }

    fl_method_call_respond_not_implemented(call, nullptr);
  }
};

SadaLinuxBridge::SadaLinuxBridge(GtkApplication* app, GtkWindow* window, FlBinaryMessenger* messenger)
    : impl_(std::make_unique<Impl>()) {
  impl_->app = app;
  impl_->window = window;
  impl_->InitChannels(messenger);
  impl_->InitController();
}

SadaLinuxBridge::~SadaLinuxBridge() {
  if (!impl_) return;
  impl_->UnregisterX11Hotkey();
  if (impl_->x11_display) {
    XCloseDisplay(impl_->x11_display);
    impl_->x11_display = nullptr;
  }
  if (impl_->controller) {
    impl_->controller->shutdown();
  }
  if (impl_->pill_window) {
    gtk_widget_destroy(impl_->pill_window);
    impl_->pill_window = nullptr;
  }
  notify_uninit();
}

void SadaLinuxBridge::ToggleCaptureFromExternal() {
  if (impl_ && impl_->controller) {
    impl_->controller->toggle_capture();
  }
}

void SadaLinuxBridge::ShowMainWindow() {
  if (impl_) impl_->ShowWindow();
}

bool SadaLinuxBridge::ShouldMinimizeToTray() const {
  if (!impl_ || impl_->quitting || !impl_->controller) return false;
  return impl_->controller->config().snapshot().minimize_to_tray && impl_->indicator != nullptr;
}

void SadaLinuxBridge::QuitApplication() {
  if (!impl_) return;
  impl_->quitting = true;
  if (impl_->controller) impl_->controller->shutdown();
  g_application_quit(G_APPLICATION(impl_->app));
}

void SadaLinuxBridge::OnHotkeyCallback(bool is_press) {
  if (!impl_ || !impl_->controller) return;
  if (is_press) impl_->controller->handle_hotkey_down();
  else impl_->controller->handle_hotkey_up();
}
