#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>
#include <cwchar>
#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

namespace {

// An diesem Kennzeichen erkennen Installations- und Deinstallationsprogramm
// (tool/installer/finanzplanung.iss), dass die App gerade laeuft.
constexpr wchar_t kLaeuftKennzeichen[] =
    L"de.finanzplanung.Finanzplanung.laeuft";

// Mit diesem Schalter ruft das Deinstallationsprogramm die App zum Aufraeumen
// (lib/main.dart); dabei erscheint kein Fenster.
constexpr char kAbmeldenSchalter[] = "--abmelden";

// An der Fensterklasse (kWindowClassName in win32_window.cpp) findet ein
// zweiter Start das offene Fenster.
constexpr wchar_t kFensterklasse[] = L"FLUTTER_RUNNER_WIN32_WINDOW";

// Mit dieser Variable arbeitet die App in einem anderen Datenordner
// (lib/app/speicherort.dart) - dann darf sie neben der laufenden starten.
constexpr wchar_t kDatenordnerVariable[] = L"FINANZPLANUNG_DATEN";

// Andere Flutter-Programme haben Fenster derselben Klasse - es zaehlt nur
// eines, dessen Prozess dieselbe Programmdatei hat. Verglichen wird der Name
// der Datei, nicht der Pfad: So finden sich installierte App und Build-Ordner.
bool GehoertZurApp(HWND fenster) {
  DWORD prozess = 0;
  ::GetWindowThreadProcessId(fenster, &prozess);
  HANDLE griff =
      ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, prozess);
  if (griff == nullptr) {
    return false;
  }
  wchar_t fremd[MAX_PATH];
  DWORD laenge = MAX_PATH;
  const bool gelesen =
      ::QueryFullProcessImageNameW(griff, 0, fremd, &laenge) != 0;
  ::CloseHandle(griff);
  wchar_t eigen[MAX_PATH];
  const DWORD eigene_laenge = ::GetModuleFileNameW(nullptr, eigen, MAX_PATH);
  // Bei MAX_PATH ist der eigene Pfad abgeschnitten und taugt nicht zum
  // Vergleich.
  if (!gelesen || eigene_laenge == 0 || eigene_laenge >= MAX_PATH) {
    return false;
  }
  const wchar_t* fremder_name = wcsrchr(fremd, L'\\');
  const wchar_t* eigener_name = wcsrchr(eigen, L'\\');
  return _wcsicmp(fremder_name != nullptr ? fremder_name + 1 : fremd,
                  eigener_name != nullptr ? eigener_name + 1 : eigen) == 0;
}

// Holt das sichtbare Fenster der laufenden App nach vorn. Unsichtbar ist das
// Fenster einer App, die gerade erst startet - dann geschieht nichts.
void HoleFensterNachVorn() {
  for (HWND fenster =
           ::FindWindowExW(nullptr, nullptr, kFensterklasse, nullptr);
       fenster != nullptr;
       fenster = ::FindWindowExW(nullptr, fenster, kFensterklasse, nullptr)) {
    if (!::IsWindowVisible(fenster) || !GehoertZurApp(fenster)) {
      continue;
    }
    if (::IsIconic(fenster)) {
      ::ShowWindow(fenster, SW_RESTORE);
    }
    ::SetForegroundWindow(fenster);
    return;
  }
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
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
  const bool abmelden =
      std::find(command_line_arguments.begin(), command_line_arguments.end(),
                kAbmeldenSchalter) != command_line_arguments.end();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  // Das Kennzeichen bleibt bis zum Ende des Prozesses bestehen. Gibt es es
  // schon, laeuft die App: Dann kommt nur ihr Fenster nach vorn, und dieser
  // Start endet - zwei Fenster arbeiteten sonst auf derselben Datenbank. Der
  // Lauf zum Abmelden bleibt ausgenommen: Er oeffnet keine Datenbank und muss
  // auch neben der laufenden App zu Ende kommen.
  if (!abmelden) {
    ::SetLastError(ERROR_SUCCESS);
    ::CreateMutexW(nullptr, FALSE, kLaeuftKennzeichen);
    const bool laeuft = ::GetLastError() == ERROR_ALREADY_EXISTS;
    const bool eigener_ordner =
        ::GetEnvironmentVariableW(kDatenordnerVariable, nullptr, 0) > 1;
    if (laeuft && !eigener_ordner) {
      HoleFensterNachVorn();
      ::CoUninitialize();
      return EXIT_SUCCESS;
    }
  }

  FlutterWindow window(project);
  window.SetStartHidden(abmelden);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1440, 960);
  if (!window.Create(L"Finanzplanung", origin, size)) {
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
