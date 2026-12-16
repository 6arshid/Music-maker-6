#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Tells the installer that the app is running (AppMutex in
  // installer/music_maker_6.iss): it asks to close it instead of replacing
  // files in use. Held until the process ends.
  ::CreateMutexW(nullptr, FALSE, L"MusicMaker6.Running");

  // Initialize COM, so that it is available for use in the library and/or
  // plugins; with OLE, for files dropped on the window (see file_drop.h).
  ::OleInitialize(nullptr);

  flutter::DartProject project(L"data");

  // Skia instead of Impeller, which on Windows runs on OpenGL through ANGLE.
  // Measured on this app's main window (Flutter 3.47.3, Intel UHD): frames
  // take a third of the time to draw, the app starts 1-6 s sooner and uses
  // about 400 MB less memory. See docs/ARCHITECTURE.md before changing it.
  project.set_impeller_switch(flutter::ImpellerSwitch::Disabled);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1440, 900);
  if (!window.Create(L"Music Maker 6", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::OleUninitialize();
  return EXIT_SUCCESS;
}
