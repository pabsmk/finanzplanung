; Installationsprogramm der App „Finanzplanung“ (Inno Setup 6.3 oder neuer).
;
; Bauen: powershell -NoProfile -File tool\installer\bauen.ps1
; Das Skript liest die Version aus pubspec.yaml, sucht die Laufzeit von
; Visual C++ und ruft den Compiler:
;   ISCC /DAppVersion=1.0.0 /DLaufzeit=<Ordner> tool\installer\finanzplanung.iss
;
; Eingerichtet wird je Benutzer, ohne Administratorrechte – wie die App selbst,
; die ihre Daten und ihre Anmeldung bei Windows je Benutzer hält. Die Daten
; des Nutzers (Datenbank, Jahresarchive) rührt weder die Installation noch die
; Deinstallation an.

#ifndef AppVersion
  #error AppVersion fehlt: ISCC /DAppVersion=x.y.z ... (siehe tool\installer\bauen.ps1)
#endif

#define AppName "Finanzplanung"
#define AppExe "finanzplanung.exe"
#define AppAdresse "https://github.com/pabsmk/finanzplanung"
#define Wurzel "..\.."
#define Programm Wurzel + "\build\windows\x64\runner\Release"

; Dieses Kennzeichen hält die laufende App (windows\runner\main.cpp).
#define LaeuftKennzeichen "de.finanzplanung.Finanzplanung.laeuft"
; Unter diesen Schlüsseln meldet sich die App selbst für die Benachrichtigungen
; an (lib\app\windows_benachrichtigungen.dart).
#ifndef AppKennung
  #define AppKennung "de.finanzplanung.Finanzplanung"
#endif
#ifndef KlickKennung
  #define KlickKennung "6f1d2c4e-8a3b-4d57-9c21-5e7fa0b4d913"
#endif
; Name der Verknüpfungen im Startmenü und auf dem Desktop. Wer das Programm nur
; zur Probe einrichtet, gibt hier, bei den beiden Kennungen darüber und bei der
; Installationskennung darunter eigene Werte mit
; (ISCC /DVerknuepfung="Finanzplanung (Probe)" ...) – dann bleiben eine
; vorhandene Verknüpfung, die Anmeldung und die Installation der echten App
; unberührt.
#ifndef Verknuepfung
  #define Verknuepfung AppName
#endif
; An dieser Kennung erkennt ein Update die vorhandene Installation, und unter
; ihr steht der Eintrag „Installierte Apps“. Für die echte App bleibt sie für
; immer gleich; nur eine Probe bekommt eine eigene.
#ifndef Installationskennung
  #define Installationskennung "B3E8A6B4-2F0C-4E0B-9B55-6C1D0F7A9E21"
#endif

[Setup]
AppId={{{#Installationskennung}}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=pabsmk
AppPublisherURL={#AppAdresse}
AppSupportURL={#AppAdresse}/issues
AppUpdatesURL={#AppAdresse}/releases
AppCopyright=Copyright (C) 2026 pabsmk – GNU General Public License, Version 3 oder später
VersionInfoVersion={#AppVersion}
VersionInfoDescription=Installationsprogramm für {#AppName}
; Ohne Administratorrechte: {autopf} ist dann %LOCALAPPDATA%\Programs.
PrivilegesRequired=lowest
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
LicenseFile={#Wurzel}\LICENSE
SetupIconFile={#Wurzel}\windows\runner\resources\app_icon.ico
UninstallDisplayName={#AppName}
UninstallDisplayIcon={app}\{#AppExe}
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir={#Wurzel}\dist
OutputBaseFilename=Finanzplanung-Setup-{#AppVersion}
; Ob die App läuft, prüft der Abschnitt [Code] über ihr Kennzeichen.
CloseApplications=no

[Languages]
Name: "de"; MessagesFile: "compiler:Languages\German.isl"

[Messages]
de.ConfirmUninstall=Möchten Sie %1 von diesem Rechner entfernen?%n%nIhre Daten (Datenbank und Jahresarchive) bleiben erhalten.
de.UninstalledAll=%1 wurde von Ihrem Rechner entfernt.%n%nIhre Daten sind geblieben. Wer sie nicht mehr braucht, löscht den Datenordner von Hand – ohne eigene Wahl ist das der Ordner AppData\Roaming\de.finanzplanung\finanzplanung im Benutzerordner.

[CustomMessages]
de.AppLaeuft=Finanzplanung läuft noch.%n%nBitte schließen Sie die App und wählen Sie dann „OK“.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[InstallDelete]
; Programmdaten der vorigen Version (Code und Bilder der App – nicht die Daten
; des Nutzers, die liegen unter %APPDATA%): Was die neue Version nicht mehr
; mitbringt, soll nicht liegen bleiben.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#Programm}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; Die Lizenz liegt jeder Kopie des Programms bei.
Source: "{#Wurzel}\LICENSE"; DestDir: "{app}"; DestName: "LICENSE.txt"; Flags: ignoreversion
#ifdef Laufzeit
; Laufzeit von Visual C++ neben der Programmdatei – nicht jeder Rechner hat sie.
Source: "{#Laufzeit}\msvcp140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Laufzeit}\vcruntime140.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Laufzeit}\vcruntime140_1.dll"; DestDir: "{app}"; Flags: ignoreversion
#endif

[Icons]
Name: "{autoprograms}\{#Verknuepfung}"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"; Comment: "Private Finanzplanung für den Haushalt"
Name: "{autodesktop}\{#Verknuepfung}"; Filename: "{app}\{#AppExe}"; WorkingDir: "{app}"; Comment: "Private Finanzplanung für den Haushalt"; Tasks: desktopicon

[Registry]
; Der Eintrag unter „Installierte Apps“ entsteht von selbst
; (HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\<AppId>_is1).
; Die beiden Schlüssel, die die App für ihre Benachrichtigungen anlegt, räumt
; die Deinstallation mit ab.
Root: HKCU; Subkey: "Software\Classes\AppUserModelId\{#AppKennung}"; Flags: dontcreatekey uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\CLSID\{{{#KlickKennung}}"; Flags: dontcreatekey uninsdeletekey

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
; Nach einem Update aus der App heraus (/SILENT /NEUSTART) öffnet sie sich wieder.
Filename: "{app}\{#AppExe}"; Flags: nowait; Check: NeustartGewuenscht

[UninstallRun]
; Die App nimmt zurück, was sie bei Windows vorgemerkt hat – sonst erschienen
; ihre Erinnerungen noch bis zu ein Jahr lang. Sie zeigt dabei kein Fenster.
Filename: "{app}\{#AppExe}"; Parameters: "--abmelden"; RunOnceId: "Abmelden"; Flags: runhidden

[Code]
function AppLaeuft(): Boolean;
begin
  Result := CheckForMutexes('{#LaeuftKennzeichen}');
end;

function NeustartGewuenscht(): Boolean;
begin
  Result := WizardSilent and (Pos('/NEUSTART', Uppercase(GetCmdTail)) > 0);
end;

{ Bittet darum, die App zu schließen, bis sie zu ist. False: abgebrochen. }
function AppGeschlossen(): Boolean;
begin
  Result := True;
  while AppLaeuft() do
  begin
    if SuppressibleMsgBox(CustomMessage('AppLaeuft'), mbError, MB_OKCANCEL, IDCANCEL) <> IDOK then
    begin
      Result := False;
      Exit;
    end;
  end;
end;

function InitializeSetup(): Boolean;
var
  Versuch: Integer;
begin
  { Beim Update aus der App heraus beendet sie sich selbst – das dauert einen Moment. }
  if Pos('/NEUSTART', Uppercase(GetCmdTail)) > 0 then
  begin
    Versuch := 0;
    while AppLaeuft() and (Versuch < 100) do
    begin
      Sleep(200);
      Versuch := Versuch + 1;
    end;
  end;
  Result := AppGeschlossen();
end;

function InitializeUninstall(): Boolean;
begin
  Result := AppGeschlossen();
end;
