#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <cwchar>

#include "flutter_window.h"
#include "utils.h"

// Single instance (TH-024). The class is the runner's (win32_window.cpp),
// shared by every Flutter app; the title can change at run time
// (DesktopWindowService, localized titles). The existing window is
// therefore found by class AND by the executable of its process.
constexpr const wchar_t kWindowTitle[] = L"Dondurma RSS Reader";
constexpr const wchar_t kWindowClassName[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

namespace {

bool ImagePathOf(DWORD pid, wchar_t* path, DWORD size) {
  HANDLE process =
      ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (process == nullptr) return false;
  const BOOL ok = ::QueryFullProcessImageNameW(process, 0, path, &size);
  ::CloseHandle(process);
  return ok != FALSE;
}

struct InstanceSearch {
  wchar_t own_path[MAX_PATH];
  DWORD own_pid;
  HWND found;
};

BOOL CALLBACK FindInstanceWindow(HWND window, LPARAM param) {
  auto* search = reinterpret_cast<InstanceSearch*>(param);
  wchar_t class_name[64];
  if (::GetClassNameW(window, class_name, 64) == 0 ||
      ::wcscmp(class_name, kWindowClassName) != 0) {
    return TRUE;
  }
  DWORD pid = 0;
  ::GetWindowThreadProcessId(window, &pid);
  wchar_t path[MAX_PATH];
  if (pid == search->own_pid || !ImagePathOf(pid, path, MAX_PATH) ||
      ::_wcsicmp(path, search->own_path) != 0) {
    return TRUE;
  }
  search->found = window;
  return FALSE;
}

HWND FindExistingInstance() {
  InstanceSearch search{};
  search.own_pid = ::GetCurrentProcessId();
  if (::GetModuleFileNameW(nullptr, search.own_path, MAX_PATH) == 0) {
    return nullptr;
  }
  ::EnumWindows(FindInstanceWindow, reinterpret_cast<LPARAM>(&search));
  return search.found;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // One instance per session: a later launch raises the existing window and
  // exits before Dart starts. The kernel destroys the mutex with its last
  // handle, so a crashed owner leaves nothing stale. The Dart storage lock
  // stays the correctness guarantee if this handoff is bypassed.
  HANDLE instance_mutex =
      ::CreateMutexW(nullptr, FALSE, L"Local\\io.devopen.dondurma.instance");
  if (instance_mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    HWND existing = FindExistingInstance();
    if (existing != nullptr) {
      if (::IsIconic(existing)) ::ShowWindow(existing, SW_RESTORE);
      ::SetForegroundWindow(existing);
    }
    ::CloseHandle(instance_mutex);
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(kWindowTitle, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
