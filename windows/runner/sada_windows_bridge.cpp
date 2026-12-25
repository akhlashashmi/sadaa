#include "sada_windows_bridge.h"

#include <commdlg.h>
#include <objidl.h>
#include <gdiplus.h>
#include <shellapi.h>
#include <shlobj.h>

#include <flutter/encodable_value.h>
#include <flutter/event_channel.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <atomic>
#include <cctype>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <functional>
#include <mutex>
#include <sstream>
#include <string>
#include <vector>

#include "resource.h"
#include "sada_core/capture_controller.h"
#include "sada_core/hardware_profiler.h"
#include "sada_core/json_value.h"

#pragma comment(lib, "gdiplus.lib")
#pragma comment(lib, "comdlg32.lib")
#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "advapi32.lib")
#pragma comment(lib, "user32.lib")
#pragma comment(lib, "gdi32.lib")

namespace fs = std::filesystem;

namespace {

constexpr const char* kMethodChannel = "com.localecho.app/native_bridge";
constexpr const char* kEventChannel = "com.localecho.app/capture_events";
constexpr int kGlobalHotkeyId = 1;
constexpr UINT kTrayIconId = 1;
constexpr UINT kMenuToggle = 1001;
constexpr UINT kMenuOpen = 1002;
constexpr UINT kMenuQuit = 1003;
constexpr UINT kMenuPortfolio = 1004;
constexpr wchar_t kPortfolioUrl[] = L"https://akhlasahmed.dev";
constexpr wchar_t kRunKeyPath[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
constexpr wchar_t kRunValueName[] = L"Sadaa";
constexpr wchar_t kPillClassName[] = L"SadaaRecordingPillWindow";
constexpr wchar_t kHotkeyClassName[] = L"SadaaHotkeyMessageWindow";

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return L"";
  int len = MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, nullptr, 0);
  if (len <= 1) return L"";
  std::wstring out(len - 1, L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.c_str(), -1, out.data(), len);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return "";
  int len = WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), -1, nullptr, 0, nullptr, nullptr);
  if (len <= 1) return "";
  std::string out(len - 1, '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.c_str(), -1, out.data(), len, nullptr, nullptr);
  return out;
}

std::string ResolveDataRoot() {
  PWSTR raw_path = nullptr;
  fs::path base;
  if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_RoamingAppData, 0, nullptr, &raw_path))) {
    base = fs::path(raw_path);
    CoTaskMemFree(raw_path);
  } else {
    base = fs::temp_directory_path();
  }
  fs::path root = base / L"dev.akhlasahmed.sadaa";
  std::error_code ec;
  fs::create_directories(root, ec);
  return WideToUtf8(root.wstring());
}

std::wstring GetExePath() {
  wchar_t buf[MAX_PATH] = {};
  GetModuleFileNameW(nullptr, buf, MAX_PATH);
  return std::wstring(buf);
}

bool ParseWindowsHotkey(const std::string& accel, UINT& out_mods, UINT& out_vk) {
  out_mods = 0;
  out_vk = 0;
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
      out_mods |= MOD_CONTROL;
    } else if (lower == "shift") {
      out_mods |= MOD_SHIFT;
    } else if (lower == "alt") {
      out_mods |= MOD_ALT;
    } else if (lower == "super" || lower == "meta" || lower == "win") {
      out_mods |= MOD_WIN;
    } else if (!token.empty()) {
      key_name = token;
    }
  }

  if (key_name.empty()) return false;
  if (key_name == "Space") out_vk = VK_SPACE;
  else if (key_name == "Enter") out_vk = VK_RETURN;
  else if (key_name == "Tab") out_vk = VK_TAB;
  else if (key_name == "Backslash") out_vk = VK_OEM_5;
  else if (key_name == "Slash") out_vk = VK_OEM_2;
  else if (key_name == "Period") out_vk = VK_OEM_PERIOD;
  else if (key_name == "Comma") out_vk = VK_OEM_COMMA;
  else if (key_name == "Semicolon") out_vk = VK_OEM_1;
  else if (key_name.size() == 1) {
    unsigned char ch = static_cast<unsigned char>(std::toupper(static_cast<unsigned char>(key_name[0])));
    if ((ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9')) {
      out_vk = ch;
    }
  } else if (key_name.size() >= 2 && (key_name[0] == 'F' || key_name[0] == 'f')) {
    int fn = std::atoi(key_name.c_str() + 1);
    if (fn >= 1 && fn <= 24) out_vk = VK_F1 + (fn - 1);
  }
  return out_vk != 0;
}

std::wstring FormatDuration(int64_t ms) {
  int64_t secs = std::max<int64_t>(0, ms / 1000);
  int64_t mins = secs / 60;
  secs %= 60;
  wchar_t buf[32];
  swprintf_s(buf, L"%02lld:%02lld",
             static_cast<long long>(mins), static_cast<long long>(secs));
  return std::wstring(buf);
}

flutter::EncodableMap SpoolRecordToMap(const sada_core::SpoolRecord& r) {
  flutter::EncodableMap m;
  m[flutter::EncodableValue("id")] = flutter::EncodableValue(r.id);
  m[flutter::EncodableValue("audioPath")] = flutter::EncodableValue(r.audio_path);
  m[flutter::EncodableValue("durationMs")] = flutter::EncodableValue(r.duration_ms);
  m[flutter::EncodableValue("fileSizeBytes")] = flutter::EncodableValue(r.file_size_bytes);
  m[flutter::EncodableValue("createdAt")] = flutter::EncodableValue(r.created_at_ms);
  m[flutter::EncodableValue("updatedAt")] = flutter::EncodableValue(r.updated_at_ms);
  m[flutter::EncodableValue("state")] = flutter::EncodableValue(r.state);
  m[flutter::EncodableValue("retryCount")] = flutter::EncodableValue(r.retry_count);
  if (r.has_error) m[flutter::EncodableValue("lastError")] = flutter::EncodableValue(r.last_error);
  if (r.has_model_id) m[flutter::EncodableValue("modelId")] = flutter::EncodableValue(r.model_id);
  if (r.has_transcript) {
    m[flutter::EncodableValue("transcriptText")] = flutter::EncodableValue(r.transcript_text);
  }
  if (r.has_primary_tag) {
    m[flutter::EncodableValue("primaryTag")] = flutter::EncodableValue(r.primary_tag);
  }
  flutter::EncodableList tags;
  for (const auto& t : r.tags) tags.emplace_back(t);
  m[flutter::EncodableValue("tags")] = flutter::EncodableValue(std::move(tags));
  return m;
}

const flutter::EncodableMap* AsMap(const flutter::EncodableValue* args) {
  return args ? std::get_if<flutter::EncodableMap>(args) : nullptr;
}

bool HasKey(const flutter::EncodableMap* m, const char* key) {
  return m && m->find(flutter::EncodableValue(key)) != m->end();
}

std::string GetString(const flutter::EncodableMap* m, const char* key, const std::string& fb = "") {
  if (!m) return fb;
  auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return fb;
  if (auto* s = std::get_if<std::string>(&it->second)) return *s;
  return fb;
}

bool GetBool(const flutter::EncodableMap* m, const char* key, bool fb = false) {
  if (!m) return fb;
  auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return fb;
  if (auto* b = std::get_if<bool>(&it->second)) return *b;
  return fb;
}

int64_t GetInt64(const flutter::EncodableMap* m, const char* key, int64_t fb = 0) {
  if (!m) return fb;
  auto it = m->find(flutter::EncodableValue(key));
  if (it == m->end()) return fb;
  if (auto* i32 = std::get_if<int32_t>(&it->second)) return *i32;
  if (auto* i64 = std::get_if<int64_t>(&it->second)) return *i64;
  return fb;
}

// Low-level hook globals for Push-to-Talk mode only.
std::atomic<HWND> g_hook_hwnd{nullptr};
HHOOK g_keyboard_hook = nullptr;
UINT g_ptt_mods = 0;
UINT g_ptt_vk = 0;
bool g_ptt_down = false;

bool AreModsDown(UINT mods) {
  if ((mods & MOD_CONTROL) && !(GetAsyncKeyState(VK_CONTROL) & 0x8000)) return false;
  if ((mods & MOD_SHIFT) && !(GetAsyncKeyState(VK_SHIFT) & 0x8000)) return false;
  if ((mods & MOD_ALT) && !(GetAsyncKeyState(VK_MENU) & 0x8000)) return false;
  if ((mods & MOD_WIN) &&
      !((GetAsyncKeyState(VK_LWIN) & 0x8000) || (GetAsyncKeyState(VK_RWIN) & 0x8000))) {
    return false;
  }
  return true;
}

LRESULT CALLBACK LowLevelKeyboardProc(int nCode, WPARAM wParam, LPARAM lparam) {
  if (nCode == HC_ACTION && g_ptt_vk != 0) {
    HWND target = g_hook_hwnd.load();
    auto* kb = reinterpret_cast<KBDLLHOOKSTRUCT*>(lparam);
    if (target && kb) {
      const bool is_down = (wParam == WM_KEYDOWN || wParam == WM_SYSKEYDOWN);
      const bool is_up = (wParam == WM_KEYUP || wParam == WM_SYSKEYUP);
      if (is_down && kb->vkCode == g_ptt_vk && AreModsDown(g_ptt_mods) && !g_ptt_down) {
        g_ptt_down = true;
        PostMessageW(target, SadaWindowsBridge::kMsgExternalToggle, 0, 0);
      } else if (is_up && g_ptt_down &&
                 (kb->vkCode == g_ptt_vk ||
                  kb->vkCode == VK_LCONTROL || kb->vkCode == VK_RCONTROL ||
                  kb->vkCode == VK_LSHIFT || kb->vkCode == VK_RSHIFT ||
                  kb->vkCode == VK_LMENU || kb->vkCode == VK_RMENU ||
                  kb->vkCode == VK_LWIN || kb->vkCode == VK_RWIN)) {
        g_ptt_down = false;
        PostMessageW(target, SadaWindowsBridge::kMsgExternalToggle, 0, 0);
      }
    }
  }
  return CallNextHookEx(g_keyboard_hook, nCode, wParam, lparam);
}

}  // namespace

struct SadaWindowsBridge::Impl {
  SadaWindowsBridge* owner = nullptr;
  HWND host_hwnd = nullptr;
  HWND hotkey_hwnd = nullptr;
  HWND pill_hwnd = nullptr;
  bool quitting = false;

  ULONG_PTR gdiplus_token = 0;
  NOTIFYICONDATAW tray_nid{};
  bool tray_added = false;
  UINT msg_taskbar_created = 0;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> method_channel;
  std::unique_ptr<flutter::EventChannel<flutter::EncodableValue>> event_channel;
  std::unique_ptr<flutter::EventSink<flutter::EncodableValue>> event_sink;
  std::mutex sink_mutex;

  std::unique_ptr<sada_core::CaptureController> controller;

  bool hotkey_registered = false;
  std::string hotkey_error;
  UINT current_mods = 0;
  UINT current_vk = 0;

  int64_t pill_elapsed_ms = 0;
  double pill_amp = 0.08;

  void PostUiTask(std::function<void()> fn) {
    if (!host_hwnd || !IsWindow(host_hwnd)) return;
    auto* heap_fn = new std::function<void()>(std::move(fn));
    if (!PostMessageW(host_hwnd, SadaWindowsBridge::kMsgRunTask, 0, reinterpret_cast<LPARAM>(heap_fn))) {
      delete heap_fn;
    }
  }

  void EmitEvent(flutter::EncodableMap map) {
    PostUiTask([this, m = std::move(map)]() {
      std::lock_guard<std::mutex> lk(sink_mutex);
      if (event_sink) {
        event_sink->Success(flutter::EncodableValue(m));
      }
    });
  }

  void InitChannels(flutter::BinaryMessenger* messenger) {
    method_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
        messenger, kMethodChannel, &flutter::StandardMethodCodec::GetInstance());
    method_channel->SetMethodCallHandler(
        [this](const auto& call, auto result) { HandleMethodCall(call, std::move(result)); });

    event_channel = std::make_unique<flutter::EventChannel<flutter::EncodableValue>>(
        messenger, kEventChannel, &flutter::StandardMethodCodec::GetInstance());
    event_channel->SetStreamHandler(
        std::make_unique<flutter::StreamHandlerFunctions<flutter::EncodableValue>>(
            [this](const flutter::EncodableValue*,
                   std::unique_ptr<flutter::EventSink<flutter::EncodableValue>>&& sink)
                -> std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> {
              std::lock_guard<std::mutex> lk(sink_mutex);
              event_sink = std::move(sink);
              return nullptr;
            },
            [this](const flutter::EncodableValue*)
                -> std::unique_ptr<flutter::StreamHandlerError<flutter::EncodableValue>> {
              std::lock_guard<std::mutex> lk(sink_mutex);
              event_sink = nullptr;
              return nullptr;
            }));
  }

  void InitCore() {
    Gdiplus::GdiplusStartupInput gsi;
    Gdiplus::GdiplusStartup(&gdiplus_token, &gsi, nullptr);

    const std::string data_root = ResolveDataRoot();

    sada_core::ControllerCallbacks cbs;
    cbs.on_capture_started = [this](const std::string& id, const std::string& path, int64_t created) {
      EmitEvent({
          {flutter::EncodableValue("type"), flutter::EncodableValue("capture_started")},
          {flutter::EncodableValue("recordingId"), flutter::EncodableValue(id)},
          {flutter::EncodableValue("audioPath"), flutter::EncodableValue(path)},
          {flutter::EncodableValue("createdAt"), flutter::EncodableValue(created)},
      });
      PostUiTask([this] {
        UpdateTrayTooltip(L"Sadaa — Recording…");
        ShowPill(true);
      });
    };

    cbs.on_capture_tick = [this](const std::string& id, int64_t dur_ms, double amp) {
      EmitEvent({
          {flutter::EncodableValue("type"), flutter::EncodableValue("capture_tick")},
          {flutter::EncodableValue("recordingId"), flutter::EncodableValue(id)},
          {flutter::EncodableValue("durationMs"), flutter::EncodableValue(dur_ms)},
          {flutter::EncodableValue("amplitude"), flutter::EncodableValue(amp)},
      });
      PostUiTask([this, dur_ms, amp] {
        pill_elapsed_ms = dur_ms;
        pill_amp = std::max(amp, pill_amp * 0.65);
        RenderPill();
      });
    };

    cbs.on_capture_stopped = [this](const sada_core::CaptureStopResult& r) {
      EmitEvent({
          {flutter::EncodableValue("type"), flutter::EncodableValue("capture_stopped")},
          {flutter::EncodableValue("recordingId"), flutter::EncodableValue(r.id)},
          {flutter::EncodableValue("audioPath"), flutter::EncodableValue(r.audio_path)},
          {flutter::EncodableValue("durationMs"), flutter::EncodableValue(r.duration_ms)},
          {flutter::EncodableValue("fileSizeBytes"), flutter::EncodableValue(r.file_size_bytes)},
          {flutter::EncodableValue("createdAt"), flutter::EncodableValue(r.created_at_ms)},
      });
      PostUiTask([this] {
        UpdateTrayTooltip(L"Sadaa — Transcribing…");
        ShowPill(false);
        ShowBalloon(L"Sadaa", L"Saved — transcribing offline…");
      });
    };

    cbs.on_capture_aborted = [this](const std::string& reason) {
      EmitEvent({
          {flutter::EncodableValue("type"), flutter::EncodableValue("capture_aborted")},
          {flutter::EncodableValue("message"), flutter::EncodableValue(reason)},
      });
      PostUiTask([this] {
        UpdateTrayTooltip(L"Sadaa — Ready");
        ShowPill(false);
      });
    };

    cbs.on_error = [this](const std::string& err) {
      EmitEvent({
          {flutter::EncodableValue("type"), flutter::EncodableValue("error")},
          {flutter::EncodableValue("message"), flutter::EncodableValue(err)},
      });
      PostUiTask([this, err] { ShowBalloon(L"Sadaa Error", Utf8ToWide(err)); });
    };

    cbs.on_queue_updated = [this](const std::string& id) {
      EmitEvent({
          {flutter::EncodableValue("type"), flutter::EncodableValue("transcription_updated")},
          {flutter::EncodableValue("recordingId"), flutter::EncodableValue(id)},
      });
    };

    cbs.on_transcription_completed = [this](const sada_core::SpoolRecord& rec) {
      PostUiTask([this, text = rec.transcript_text] {
        UpdateTrayTooltip(L"Sadaa — Ready");
        const auto cfg = controller->config().snapshot();
        if (cfg.auto_copy_on_complete && !text.empty()) {
          CopyUtf16Clipboard(text);
          if (cfg.auto_paste_on_complete) {
            SendCtrlV();
          }
        }
        const std::string snippet = text.size() > 140
            ? text.substr(0, 140) + "…"
            : (text.empty() ? "Empty transcript" : text);
        ShowBalloon(L"Transcript Ready", Utf8ToWide(snippet));
      });
    };

    cbs.on_playback_tick = [this](int64_t pos_ms, int64_t dur_ms) {
      EmitEvent({
          {flutter::EncodableValue("type"), flutter::EncodableValue("playback_tick")},
          {flutter::EncodableValue("positionMs"), flutter::EncodableValue(pos_ms)},
          {flutter::EncodableValue("durationMs"), flutter::EncodableValue(dur_ms)},
      });
    };

    cbs.on_playback_completed = [this](int64_t dur_ms) {
      EmitEvent({
          {flutter::EncodableValue("type"), flutter::EncodableValue("playback_completed")},
          {flutter::EncodableValue("positionMs"), flutter::EncodableValue(dur_ms)},
          {flutter::EncodableValue("durationMs"), flutter::EncodableValue(dur_ms)},
      });
    };

    controller = std::make_unique<sada_core::CaptureController>(data_root, std::move(cbs));
    controller->start_background();

    InitHotkeyWindow();
    InitTrayIcon();
    InitPillWindow();

    const auto cfg = controller->config().snapshot();
    std::string err;
    ApplyHotkey(cfg.hotkey, cfg.hotkey_mode, err);
  }

  void InitHotkeyWindow() {
    WNDCLASSW wc{};
    wc.lpfnWndProc = HotkeyWndProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = kHotkeyClassName;
    RegisterClassW(&wc);

    hotkey_hwnd = CreateWindowExW(
        0, kHotkeyClassName, L"", 0, 0, 0, 0, 0,
        HWND_MESSAGE, nullptr, GetModuleHandleW(nullptr), this);
  }

  static LRESULT CALLBACK HotkeyWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_CREATE) {
      auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
      SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
      return 0;
    }
    auto* self = reinterpret_cast<Impl*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (msg == WM_HOTKEY && wp == kGlobalHotkeyId && self && self->controller) {
      self->controller->toggle_capture();
      return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
  }

  void UnregisterHotkeys() {
    if (hotkey_hwnd) {
      UnregisterHotKey(hotkey_hwnd, kGlobalHotkeyId);
    }
    if (g_keyboard_hook) {
      UnhookWindowsHookEx(g_keyboard_hook);
      g_keyboard_hook = nullptr;
    }
    g_hook_hwnd.store(nullptr);
    g_ptt_down = false;
    hotkey_registered = false;
  }

  bool ApplyHotkey(const std::string& accel, const std::string& mode, std::string& out_error) {
    UnregisterHotkeys();
    hotkey_error.clear();

    UINT mods = 0;
    UINT vk = 0;
    if (!ParseWindowsHotkey(accel, mods, vk)) {
      hotkey_error = "Unsupported shortcut format.";
      out_error = hotkey_error;
      return false;
    }

    current_mods = mods;
    current_vk = vk;

    if (mode == "push_to_talk") {
      g_ptt_mods = mods;
      g_ptt_vk = vk;
      g_hook_hwnd.store(host_hwnd);
      g_keyboard_hook = SetWindowsHookExW(
          WH_KEYBOARD_LL, LowLevelKeyboardProc, GetModuleHandleW(nullptr), 0);
      if (!g_keyboard_hook) {
        g_hook_hwnd.store(nullptr);
        hotkey_error = "Failed to install Push-to-Talk keyboard hook.";
        out_error = hotkey_error;
        return false;
      }
      hotkey_registered = true;
    } else {
      if (!hotkey_hwnd || !RegisterHotKey(hotkey_hwnd, kGlobalHotkeyId, mods | MOD_NOREPEAT, vk)) {
        const DWORD err = GetLastError();
        hotkey_error = (err == ERROR_HOTKEY_ALREADY_REGISTERED)
            ? "Shortcut already used by another app."
            : "Failed to register global shortcut.";
        out_error = hotkey_error;
        return false;
      }
      hotkey_registered = true;
    }

    controller->config().mutate([&](sada_core::SadaConfig& c) {
      c.hotkey = accel;
      c.hotkey_mode = mode;
    });
    return true;
  }

  void InitTrayIcon() {
    msg_taskbar_created = RegisterWindowMessageW(L"TaskbarCreated");
    tray_nid = {};
    tray_nid.cbSize = sizeof(NOTIFYICONDATAW);
    tray_nid.hWnd = host_hwnd;
    tray_nid.uID = kTrayIconId;
    tray_nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    tray_nid.uCallbackMessage = SadaWindowsBridge::kMsgTray;
    tray_nid.hIcon = LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
    wcscpy_s(tray_nid.szTip, L"Sadaa — Ready");
    tray_added = Shell_NotifyIconW(NIM_ADD, &tray_nid) == TRUE;
  }

  void RestoreTrayIcon() {
    tray_nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
    tray_added = Shell_NotifyIconW(NIM_ADD, &tray_nid) == TRUE;
  }

  void UpdateTrayTooltip(const wchar_t* tip) {
    if (!tray_added) return;
    tray_nid.uFlags = NIF_TIP;
    wcscpy_s(tray_nid.szTip, tip);
    Shell_NotifyIconW(NIM_MODIFY, &tray_nid);
  }

  void ShowBalloon(const std::wstring& title, const std::wstring& body) {
    if (!tray_added) return;
    tray_nid.uFlags = NIF_INFO;
    tray_nid.dwInfoFlags = NIIF_NONE | NIIF_NOSOUND;
    wcsncpy_s(tray_nid.szInfoTitle, title.c_str(), _TRUNCATE);
    wcsncpy_s(tray_nid.szInfo, body.c_str(), _TRUNCATE);
    Shell_NotifyIconW(NIM_MODIFY, &tray_nid);
  }

  void ShowTrayMenu() {
    HMENU menu = CreatePopupMenu();
    if (!menu) return;
    const bool rec = controller && controller->is_capturing();
    AppendMenuW(menu, MF_STRING, kMenuToggle, rec ? L"Stop & Transcribe" : L"Start Recording");
    AppendMenuW(menu, MF_STRING, kMenuOpen, L"Open Sadaa");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, kMenuPortfolio, L"akhlasahmed.dev");
    AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    AppendMenuW(menu, MF_STRING, kMenuQuit, L"Quit");

    POINT pt{};
    GetCursorPos(&pt);
    SetForegroundWindow(host_hwnd);
    TrackPopupMenu(menu, TPM_RIGHTBUTTON | TPM_BOTTOMALIGN, pt.x, pt.y, 0, host_hwnd, nullptr);
    PostMessageW(host_hwnd, WM_NULL, 0, 0);
    DestroyMenu(menu);
  }

  void InitPillWindow() {
    WNDCLASSW wc{};
    wc.lpfnWndProc = PillWndProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = kPillClassName;
    wc.hCursor = LoadCursor(nullptr, IDC_HAND);
    RegisterClassW(&wc);

    pill_hwnd = CreateWindowExW(
        WS_EX_LAYERED | WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
        kPillClassName, L"", WS_POPUP,
        0, 0, 116, 38,
        nullptr, nullptr, GetModuleHandleW(nullptr), this);
  }

  static LRESULT CALLBACK PillWndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    if (msg == WM_CREATE) {
      auto* cs = reinterpret_cast<CREATESTRUCTW*>(lp);
      SetWindowLongPtrW(hwnd, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(cs->lpCreateParams));
      return 0;
    }
    auto* self = reinterpret_cast<Impl*>(GetWindowLongPtrW(hwnd, GWLP_USERDATA));
    if (msg == WM_LBUTTONUP && self && self->controller) {
      self->controller->stop_capture();
      return 0;
    }
    if (msg == WM_MOUSEACTIVATE) {
      return MA_NOACTIVATE;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
  }

  void ShowPill(bool show) {
    if (!pill_hwnd) return;
    if (!show || !controller->config().snapshot().show_overlay_pill) {
      ShowWindow(pill_hwnd, SW_HIDE);
      return;
    }
    const UINT dpi = GetDpiForWindow(host_hwnd ? host_hwnd : pill_hwnd);
    const float scale = dpi > 0 ? (dpi / 96.0f) : 1.0f;
    const int pw = static_cast<int>(116 * scale);
    const int ph = static_cast<int>(38 * scale);

    RECT work{};
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
    const int x = work.left + (work.right - work.left - pw) / 2;
    const int y = work.bottom - ph - static_cast<int>(28 * scale);

    SetWindowPos(pill_hwnd, HWND_TOPMOST, x, y, pw, ph, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    pill_elapsed_ms = 0;
    pill_amp = 0.08;
    RenderPill();
  }

  void RenderPill() {
    if (!pill_hwnd || !IsWindowVisible(pill_hwnd)) return;
    const UINT dpi = GetDpiForWindow(host_hwnd ? host_hwnd : pill_hwnd);
    const float scale = dpi > 0 ? (dpi / 96.0f) : 1.0f;
    const int w = static_cast<int>(116 * scale);
    const int h = static_cast<int>(38 * scale);

    HDC screen_dc = GetDC(nullptr);
    HDC mem_dc = CreateCompatibleDC(screen_dc);
    BITMAPINFO bmi{};
    bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
    bmi.bmiHeader.biWidth = w;
    bmi.bmiHeader.biHeight = -h;  // top-down
    bmi.bmiHeader.biPlanes = 1;
    bmi.bmiHeader.biBitCount = 32;
    bmi.bmiHeader.biCompression = BI_RGB;
    void* bits = nullptr;
    HBITMAP bmp = CreateDIBSection(mem_dc, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
    HGDIOBJ old_bmp = SelectObject(mem_dc, bmp);

    {
      Gdiplus::Bitmap surface(w, h, w * 4, PixelFormat32bppPARGB, static_cast<BYTE*>(bits));
      Gdiplus::Graphics g(&surface);
      g.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias);
      g.SetTextRenderingHint(Gdiplus::TextRenderingHintAntiAliasGridFit);
      g.Clear(Gdiplus::Color(0, 0, 0, 0));

      // Rounded obsidian pill capsule
      const Gdiplus::REAL r = static_cast<Gdiplus::REAL>(h) - 2.0f;
      Gdiplus::GraphicsPath path;
      path.AddArc(1.0f, 1.0f, r, r, 90.0f, 180.0f);
      path.AddArc(static_cast<Gdiplus::REAL>(w) - r - 1.0f, 1.0f, r, r, 270.0f, 180.0f);
      path.CloseFigure();

      Gdiplus::SolidBrush bg(Gdiplus::Color(240, 16, 16, 18));
      g.FillPath(&bg, &path);
      Gdiplus::Pen border(Gdiplus::Color(68, 255, 255, 255), 1.0f * scale);
      g.DrawPath(&border, &path);

      // Live 4-bar waveform
      Gdiplus::SolidBrush white(Gdiplus::Color(255, 255, 255, 255));
      const double level = std::clamp(pill_amp, 0.08, 1.0);
      const double factors[4] = {0.52, 1.0, 0.78, 0.44};
      for (int i = 0; i < 4; ++i) {
        const float bh = static_cast<float>(std::clamp(4.0 + 12.0 * level * factors[i], 4.0, 16.0) * scale);
        const float bx = static_cast<float>((14.0 + i * 5.5) * scale);
        const float by = (h - bh) / 2.0f;
        g.FillRectangle(&white, bx, by, 2.8f * scale, bh);
      }

      // Timer
      Gdiplus::Font font(L"Segoe UI", 9.5f, Gdiplus::FontStyleRegular, Gdiplus::UnitPoint);
      Gdiplus::RectF text_rect(40.0f * scale, 0.0f, 52.0f * scale, static_cast<Gdiplus::REAL>(h));
      Gdiplus::StringFormat sf;
      sf.SetLineAlignment(Gdiplus::StringAlignmentCenter);
      const std::wstring timer = FormatDuration(pill_elapsed_ms);
      g.DrawString(timer.c_str(), -1, &font, text_rect, &sf, &white);

      // Compact stop square
      const float sq = 10.5f * scale;
      g.FillRectangle(&white, 92.0f * scale, (h - sq) / 2.0f, sq, sq);
    }

    RECT cur{};
    GetWindowRect(pill_hwnd, &cur);
    POINT dst{cur.left, cur.top};
    SIZE sz{w, h};
    POINT src{0, 0};
    BLENDFUNCTION bf{AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
    UpdateLayeredWindow(pill_hwnd, screen_dc, &dst, &sz, mem_dc, &src, 0, &bf, ULW_ALPHA);

    SelectObject(mem_dc, old_bmp);
    DeleteObject(bmp);
    DeleteDC(mem_dc);
    ReleaseDC(nullptr, screen_dc);
  }

  void CopyUtf16Clipboard(const std::string& utf8) {
    const std::wstring w = Utf8ToWide(utf8);
    if (!OpenClipboard(host_hwnd)) return;
    EmptyClipboard();
    const size_t bytes = (w.size() + 1) * sizeof(wchar_t);
    HGLOBAL mem = GlobalAlloc(GMEM_MOVEABLE, bytes);
    if (mem) {
      void* locked = GlobalLock(mem);
      if (locked) {
        memcpy(locked, w.c_str(), bytes);
        GlobalUnlock(mem);
        SetClipboardData(CF_UNICODETEXT, mem);
      } else {
        GlobalFree(mem);
      }
    }
    CloseClipboard();
  }

  void SendCtrlV() {
    INPUT inputs[4]{};
    inputs[0].type = INPUT_KEYBOARD;
    inputs[0].ki.wVk = VK_CONTROL;
    inputs[1].type = INPUT_KEYBOARD;
    inputs[1].ki.wVk = 'V';
    inputs[2].type = INPUT_KEYBOARD;
    inputs[2].ki.wVk = 'V';
    inputs[2].ki.dwFlags = KEYEVENTF_KEYUP;
    inputs[3].type = INPUT_KEYBOARD;
    inputs[3].ki.wVk = VK_CONTROL;
    inputs[3].ki.dwFlags = KEYEVENTF_KEYUP;
    SendInput(4, inputs, sizeof(INPUT));
  }

  void UpdateAutostart(bool enable) {
    HKEY key = nullptr;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, kRunKeyPath, 0, KEY_SET_VALUE, &key) != ERROR_SUCCESS) {
      return;
    }
    if (enable) {
      const std::wstring cmd = L"\"" + GetExePath() + L"\" --minimized";
      RegSetValueExW(
          key, kRunValueName, 0, REG_SZ,
          reinterpret_cast<const BYTE*>(cmd.c_str()),
          static_cast<DWORD>((cmd.size() + 1) * sizeof(wchar_t)));
    } else {
      RegDeleteValueW(key, kRunValueName);
    }
    RegCloseKey(key);
  }

  flutter::EncodableMap BuildDesktopStatusMap() const {
    const auto cfg = controller->config().snapshot();
    flutter::EncodableMap m;
    m[flutter::EncodableValue("hotkey")] = flutter::EncodableValue(cfg.hotkey);
    m[flutter::EncodableValue("hotkeyMode")] = flutter::EncodableValue(cfg.hotkey_mode);
    m[flutter::EncodableValue("hotkeyRegistered")] = flutter::EncodableValue(hotkey_registered);
    if (!hotkey_error.empty()) {
      m[flutter::EncodableValue("hotkeyError")] = flutter::EncodableValue(hotkey_error);
    }
    m[flutter::EncodableValue("displayServer")] = flutter::EncodableValue("win32");
    m[flutter::EncodableValue("launchAtLogin")] = flutter::EncodableValue(cfg.launch_at_login);
    m[flutter::EncodableValue("minimizeToTray")] = flutter::EncodableValue(cfg.minimize_to_tray);
    m[flutter::EncodableValue("autoCopyOnComplete")] = flutter::EncodableValue(cfg.auto_copy_on_complete);
    m[flutter::EncodableValue("autoPasteOnComplete")] = flutter::EncodableValue(cfg.auto_paste_on_complete);
    m[flutter::EncodableValue("showOverlayPill")] = flutter::EncodableValue(cfg.show_overlay_pill);
    m[flutter::EncodableValue("autoPasteSupported")] = flutter::EncodableValue(true);
    return m;
  }

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
    const std::string& method = call.method_name();
    const auto* args = AsMap(call.arguments());

    if (method == "getDeviceProfile") {
      const auto p = sada_core::HardwareProfiler::detect();
      flutter::EncodableMap m;
      m[flutter::EncodableValue("isArm64")] = flutter::EncodableValue(p.is_arm64);
      m[flutter::EncodableValue("isDesktop")] = flutter::EncodableValue(p.is_desktop);
      m[flutter::EncodableValue("hasAvx2")] = flutter::EncodableValue(p.has_avx2);
      m[flutter::EncodableValue("hasNeon")] = flutter::EncodableValue(p.has_neon);
      m[flutter::EncodableValue("hasFp16")] = flutter::EncodableValue(p.has_fp16);
      m[flutter::EncodableValue("hasDotProd")] = flutter::EncodableValue(p.has_dotprod);
      m[flutter::EncodableValue("totalRamMb")] = flutter::EncodableValue(p.total_ram_mb);
      m[flutter::EncodableValue("cpuCores")] = flutter::EncodableValue(p.cpu_cores);
      m[flutter::EncodableValue("socModel")] = flutter::EncodableValue(p.cpu_model);
      m[flutter::EncodableValue("arch")] = flutter::EncodableValue(p.arch);
      m[flutter::EncodableValue("osName")] = flutter::EncodableValue(p.os_name);
      result->Success(flutter::EncodableValue(m));
      return;
    }

    if (method == "startCapture") {
      std::string id, err;
      if (controller->start_capture(id, err)) {
        result->Success(flutter::EncodableValue(id));
      } else {
        result->Error("START_CAPTURE_ERROR", err);
      }
      return;
    }

    if (method == "stopCapture") {
      const auto r = controller->stop_capture();
      flutter::EncodableMap m;
      m[flutter::EncodableValue("id")] = flutter::EncodableValue(r.id);
      m[flutter::EncodableValue("audioPath")] = flutter::EncodableValue(r.audio_path);
      m[flutter::EncodableValue("durationMs")] = flutter::EncodableValue(r.duration_ms);
      m[flutter::EncodableValue("fileSizeBytes")] = flutter::EncodableValue(r.file_size_bytes);
      m[flutter::EncodableValue("createdAt")] = flutter::EncodableValue(r.created_at_ms);
      result->Success(flutter::EncodableValue(m));
      return;
    }

    if (method == "isCapturing") {
      result->Success(flutter::EncodableValue(controller->is_capturing()));
      return;
    }

    if (method == "syncNativeConfig") {
      controller->config().mutate([&](sada_core::SadaConfig& c) {
        if (HasKey(args, "modelPath")) c.model_path = GetString(args, "modelPath");
        if (HasKey(args, "engineType")) c.engine_type = GetString(args, "engineType");
        if (HasKey(args, "threads")) c.threads = static_cast<int>(GetInt64(args, "threads", c.threads));
        if (HasKey(args, "deleteAudioAfterTranscribe")) {
          c.delete_audio_after_transcribe = GetBool(args, "deleteAudioAfterTranscribe", c.delete_audio_after_transcribe);
        }
        if (HasKey(args, "language")) c.language = GetString(args, "language");
        if (HasKey(args, "highAccuracy")) c.high_accuracy = GetBool(args, "highAccuracy", c.high_accuracy);
        if (HasKey(args, "dbPath")) c.db_path = GetString(args, "dbPath");
      });
      result->Success();
      return;
    }

    if (method == "enqueueTranscription") {
      controller->config().mutate([&](sada_core::SadaConfig& c) {
        if (HasKey(args, "modelPath")) c.model_path = GetString(args, "modelPath");
        if (HasKey(args, "engineType")) c.engine_type = GetString(args, "engineType");
        if (HasKey(args, "threads")) c.threads = static_cast<int>(GetInt64(args, "threads", c.threads));
      });
      controller->wake_worker();
      result->Success(flutter::EncodableValue(true));
      return;
    }

    if (method == "enqueueRecordingJob") {
      controller->config().mutate([&](sada_core::SadaConfig& c) {
        if (HasKey(args, "modelPath")) c.model_path = GetString(args, "modelPath");
        if (HasKey(args, "engineType")) c.engine_type = GetString(args, "engineType");
        if (HasKey(args, "threads")) c.threads = static_cast<int>(GetInt64(args, "threads", c.threads));
      });
      sada_core::SpoolRecord rec;
      rec.id = GetString(args, "id");
      rec.audio_path = GetString(args, "audioPath");
      rec.duration_ms = GetInt64(args, "durationMs");
      rec.file_size_bytes = GetInt64(args, "fileSizeBytes");
      rec.created_at_ms = GetInt64(args, "createdAt", sada_core::now_epoch_ms());
      rec.state = "queued";
      if (!rec.id.empty() && !rec.audio_path.empty()) {
        controller->enqueue_recording_job(rec);
      }
      result->Success(flutter::EncodableValue(true));
      return;
    }

    if (method == "drainQueueEvents") {
      const auto snap = controller->spool().drain_snapshot();
      flutter::EncodableList pending, completed;
      for (const auto& r : snap.pending) pending.emplace_back(SpoolRecordToMap(r));
      for (const auto& r : snap.completed) completed.emplace_back(SpoolRecordToMap(r));
      flutter::EncodableMap m;
      m[flutter::EncodableValue("pending")] = flutter::EncodableValue(std::move(pending));
      m[flutter::EncodableValue("completed")] = flutter::EncodableValue(std::move(completed));
      result->Success(flutter::EncodableValue(m));
      return;
    }

    if (method == "ackCompletedEvents") {
      std::vector<std::string> ids;
      if (args) {
        auto it = args->find(flutter::EncodableValue("ids"));
        if (it != args->end()) {
          if (auto* list = std::get_if<flutter::EncodableList>(&it->second)) {
            for (const auto& v : *list) {
              if (auto* s = std::get_if<std::string>(&v)) ids.push_back(*s);
            }
          }
        }
      }
      controller->spool().acknowledge_completed(ids);
      result->Success();
      return;
    }

    if (method == "removeQueuedRecording") {
      const std::string id = GetString(args, "id");
      if (!id.empty()) controller->spool().remove_everywhere(id);
      result->Success();
      return;
    }

    if (method == "playAudio") {
      int64_t dur = 0;
      std::string err;
      if (controller->audio().play_file(GetString(args, "audioPath"), dur, err)) {
        result->Success(flutter::EncodableValue(dur));
      } else {
        result->Error("PLAYBACK_ERROR", err);
      }
      return;
    }

    if (method == "pauseAudio") {
      controller->audio().pause_playback();
      result->Success();
      return;
    }

    if (method == "stopAudio") {
      controller->audio().stop_playback();
      result->Success();
      return;
    }

    if (method == "seekAudio") {
      controller->audio().seek_playback(GetInt64(args, "positionMs"));
      result->Success();
      return;
    }

    if (method == "getAudioPlaybackState") {
      const auto st = controller->audio().playback_state();
      flutter::EncodableMap m;
      m[flutter::EncodableValue("positionMs")] = flutter::EncodableValue(st.position_ms);
      m[flutter::EncodableValue("durationMs")] = flutter::EncodableValue(st.duration_ms);
      m[flutter::EncodableValue("isPlaying")] = flutter::EncodableValue(st.is_playing);
      result->Success(flutter::EncodableValue(m));
      return;
    }

    if (method == "pickBackupZip") {
      wchar_t file_buf[MAX_PATH] = {};
      OPENFILENAMEW ofn{};
      ofn.lStructSize = sizeof(ofn);
      ofn.hwndOwner = host_hwnd;
      ofn.lpstrFilter = L"ZIP Backup (*.zip)\0*.zip\0All Files\0*.*\0";
      ofn.lpstrFile = file_buf;
      ofn.nMaxFile = MAX_PATH;
      ofn.Flags = OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR;
      if (GetOpenFileNameW(&ofn)) {
        fs::path tmp_dir = fs::temp_directory_path() / L"sadaa_imports";
        std::error_code ec;
        fs::create_directories(tmp_dir, ec);
        fs::path dest = tmp_dir / (L"import_" + std::to_wstring(sada_core::now_epoch_ms()) + L".zip");
        fs::copy_file(file_buf, dest, fs::copy_options::overwrite_existing, ec);
        if (!ec) {
          result->Success(flutter::EncodableValue(WideToUtf8(dest.wstring())));
          return;
        }
      }
      result->Success();
      return;
    }

    if (method == "saveBackupZip") {
      const std::wstring src = Utf8ToWide(GetString(args, "sourcePath"));
      const std::wstring suggested = Utf8ToWide(GetString(args, "suggestedName"));
      wchar_t file_buf[MAX_PATH] = {};
      wcsncpy_s(file_buf, suggested.c_str(), _TRUNCATE);
      OPENFILENAMEW ofn{};
      ofn.lStructSize = sizeof(ofn);
      ofn.hwndOwner = host_hwnd;
      ofn.lpstrFilter = L"ZIP Backup (*.zip)\0*.zip\0";
      ofn.lpstrDefExt = L"zip";
      ofn.lpstrFile = file_buf;
      ofn.nMaxFile = MAX_PATH;
      ofn.Flags = OFN_OVERWRITEPROMPT | OFN_NOCHANGEDIR;
      if (GetSaveFileNameW(&ofn)) {
        std::error_code ec;
        fs::copy_file(src, file_buf, fs::copy_options::overwrite_existing, ec);
        if (ec) {
          result->Error("SAVE_ERROR", ec.message());
        } else {
          result->Success(flutter::EncodableValue(WideToUtf8(file_buf)));
        }
        return;
      }
      result->Success();
      return;
    }

    if (method == "getDesktopCaptureStatus") {
      result->Success(flutter::EncodableValue(BuildDesktopStatusMap()));
      return;
    }

    if (method == "registerGlobalHotkey") {
      const std::string accel = GetString(args, "accelerator");
      const auto mode = controller->config().snapshot().hotkey_mode;
      std::string err;
      if (ApplyHotkey(accel, mode, err)) {
        result->Success();
      } else {
        result->Error("HOTKEY_CONFLICT", err);
      }
      return;
    }

    if (method == "setHotkeyMode") {
      const std::string mode = GetString(args, "mode") == "push_to_talk" ? "push_to_talk" : "toggle";
      const auto accel = controller->config().snapshot().hotkey;
      std::string err;
      if (ApplyHotkey(accel, mode, err)) {
        result->Success();
      } else {
        result->Error("HOTKEY_ERROR", err);
      }
      return;
    }

    if (method == "setDesktopPreferences") {
      const auto updated = controller->config().mutate([&](sada_core::SadaConfig& c) {
        if (HasKey(args, "launchAtLogin")) c.launch_at_login = GetBool(args, "launchAtLogin", c.launch_at_login);
        if (HasKey(args, "minimizeToTray")) c.minimize_to_tray = GetBool(args, "minimizeToTray", c.minimize_to_tray);
        if (HasKey(args, "autoCopyOnComplete")) {
          c.auto_copy_on_complete = GetBool(args, "autoCopyOnComplete", c.auto_copy_on_complete);
        }
        if (HasKey(args, "autoPasteOnComplete")) {
          c.auto_paste_on_complete = GetBool(args, "autoPasteOnComplete", c.auto_paste_on_complete);
        }
        if (HasKey(args, "showOverlayPill")) {
          c.show_overlay_pill = GetBool(args, "showOverlayPill", c.show_overlay_pill);
        }
      });
      if (HasKey(args, "launchAtLogin")) {
        UpdateAutostart(updated.launch_at_login);
      }
      result->Success();
      return;
    }

    result->NotImplemented();
  }
};

SadaWindowsBridge::SadaWindowsBridge(HWND host_hwnd, flutter::BinaryMessenger* messenger)
    : impl_(std::make_unique<Impl>()) {
  impl_->owner = this;
  impl_->host_hwnd = host_hwnd;
  impl_->InitChannels(messenger);
  impl_->InitCore();
}

SadaWindowsBridge::~SadaWindowsBridge() {
  if (!impl_) return;
  impl_->UnregisterHotkeys();
  if (impl_->controller) impl_->controller->shutdown();
  if (impl_->pill_hwnd) {
    DestroyWindow(impl_->pill_hwnd);
    impl_->pill_hwnd = nullptr;
  }
  if (impl_->hotkey_hwnd) {
    DestroyWindow(impl_->hotkey_hwnd);
    impl_->hotkey_hwnd = nullptr;
  }
  if (impl_->tray_added) {
    Shell_NotifyIconW(NIM_DELETE, &impl_->tray_nid);
    impl_->tray_added = false;
  }
  if (impl_->gdiplus_token != 0) {
    Gdiplus::GdiplusShutdown(impl_->gdiplus_token);
    impl_->gdiplus_token = 0;
  }
}

bool SadaWindowsBridge::HandleWindowMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (!impl_) return false;
  if (impl_->msg_taskbar_created != 0 && message == impl_->msg_taskbar_created) {
    impl_->RestoreTrayIcon();
    return true;
  }
  switch (message) {
    case kMsgRunTask: {
      auto* fn = reinterpret_cast<std::function<void()>*>(lparam);
      if (fn) {
        (*fn)();
        delete fn;
      }
      return true;
    }
    case kMsgTray: {
      if (lparam == WM_RBUTTONUP || lparam == WM_CONTEXTMENU) {
        impl_->ShowTrayMenu();
      } else if (lparam == WM_LBUTTONDBLCLK) {
        ShowMainWindow();
      }
      return true;
    }
    case kMsgExternalToggle:
      ToggleCaptureFromExternal();
      return true;
    case kMsgExternalActivate:
      ShowMainWindow();
      return true;
    case WM_COMMAND: {
      switch (LOWORD(wparam)) {
        case kMenuToggle:
          ToggleCaptureFromExternal();
          return true;
        case kMenuOpen:
          ShowMainWindow();
          return true;
        case kMenuPortfolio:
          ShellExecuteW(nullptr, L"open", kPortfolioUrl, nullptr, nullptr, SW_SHOWNORMAL);
          return true;
        case kMenuQuit:
          QuitApplication();
          return true;
      }
      break;
    }
    case WM_CLOSE: {
      if (ShouldMinimizeToTray()) {
        ShowWindow(hwnd, SW_HIDE);
        return true;
      }
      break;
    }
    case WM_POWERBROADCAST: {
      if (wparam == PBT_APMSUSPEND && impl_->controller) {
        impl_->controller->audio().checkpoint_active_capture();
      }
      break;
    }
    case WM_QUERYENDSESSION:
    case WM_ENDSESSION: {
      if (impl_->controller) {
        impl_->controller->audio().checkpoint_active_capture();
        if (message == WM_ENDSESSION && wparam == TRUE) {
          impl_->controller->shutdown();
        }
      }
      break;
    }
  }
  return false;
}

bool SadaWindowsBridge::ShouldMinimizeToTray() const {
  if (!impl_ || impl_->quitting || !impl_->controller) return false;
  return impl_->controller->config().snapshot().minimize_to_tray && impl_->tray_added;
}

void SadaWindowsBridge::ShowMainWindow() {
  if (!impl_ || !impl_->host_hwnd) return;
  if (IsIconic(impl_->host_hwnd)) {
    ShowWindow(impl_->host_hwnd, SW_RESTORE);
  } else {
    ShowWindow(impl_->host_hwnd, SW_SHOW);
  }
  SetForegroundWindow(impl_->host_hwnd);
}

void SadaWindowsBridge::ToggleCaptureFromExternal() {
  if (impl_ && impl_->controller) {
    impl_->controller->toggle_capture();
  }
}

void SadaWindowsBridge::QuitApplication() {
  if (!impl_) return;
  impl_->quitting = true;
  if (impl_->controller) impl_->controller->shutdown();
  DestroyWindow(impl_->host_hwnd);
}
