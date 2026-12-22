#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <shellapi.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

namespace {

// The app examines every plugin file in a process of its own, because a
// broken plugin may crash or hang: it starts itself again with this flag, a
// plugin file and a file for the answer (see
// native/mm6_engine/src/plugins/scan.rs). Returns whether this is such a
// process, and its exit code.
bool ScanPlugin(int* exit_code) {
  int argc = 0;
  wchar_t** argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return false;
  }
  const bool scan =
      argc == 4 && ::wcscmp(argv[1], L"--mm6-scan-plugin") == 0;
  if (scan) {
    *exit_code = EXIT_FAILURE;
    ::OleInitialize(nullptr);
    using ScanFn = int (*)(const wchar_t*, const wchar_t*);
    HMODULE engine = ::LoadLibraryW(L"mm6_engine.dll");
    ScanFn fn = engine == nullptr ? nullptr
                                  : reinterpret_cast<ScanFn>(::GetProcAddress(
                                        engine, "mm6_scan_plugin"));
    if (fn != nullptr) {
      *exit_code = fn(argv[2], argv[3]);
    }
    // Without the plugin's goodbyes: they are one more chance to hang.
    ::TerminateProcess(::GetCurrentProcess(), *exit_code);
  }
  ::LocalFree(argv);
  return scan;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  int scan_result = 0;
  if (ScanPlugin(&scan_result)) {
    return scan_result;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Tells the installer that the app is running (AppMutex in
  // installer/edner_records_6.iss): it asks to close it instead of replacing
  // files in use. Held until the process ends. The name is from the app's
  // earlier name and stays: versions installed before hold the same one.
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
  if (!window.Create(L"Edner records 6", origin, size)) {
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
