#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <cstring>

#include "flutter_window.h"
#include "sada_windows_bridge.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t* command_line, _In_ int show_command) {
  // Single-instance guard so two processes never fight over the hotkey or SQLite DB.
  HANDLE mutex = ::CreateMutexW(nullptr, TRUE, L"Local\\SadaaSingleInstance_v1");
  if (mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = ::FindWindowW(L"FLUTTER_RUNNER_WIN32_WINDOW", L"Sadaa");
    if (existing != nullptr) {
      const bool toggle = command_line != nullptr &&
                          wcsstr(command_line, L"--toggle") != nullptr;
      ::PostMessageW(
          existing,
          toggle ? SadaWindowsBridge::kMsgExternalToggle
                 : SadaWindowsBridge::kMsgExternalActivate,
          0, 0);
    }
    ::CloseHandle(mutex);
    return EXIT_SUCCESS;
  }

  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  std::vector<std::string> command_line_arguments = GetCommandLineArguments();
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  const bool start_minimized =
      command_line != nullptr && wcsstr(command_line, L"--minimized") != nullptr;

  FlutterWindow window(project, start_minimized);
  Win32Window::Point origin(40, 40);
  Win32Window::Size size(960, 720);
  if (!window.Create(L"Sadaa", origin, size)) {
    if (mutex) ::CloseHandle(mutex);
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  if (mutex) {
    ::ReleaseMutex(mutex);
    ::CloseHandle(mutex);
  }
  return EXIT_SUCCESS;
}
