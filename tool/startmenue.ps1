<#
Legt im Startmenü des angemeldeten Benutzers die Verknüpfung „Finanzplanung“ an oder
ersetzt sie. Ohne Angabe zeigt sie auf den Release-Build im Projektordner.

Aufruf (im Projektordner):
  powershell -NoProfile -File tool\startmenue.ps1
  powershell -NoProfile -File tool\startmenue.ps1 -Exe "D:\Programme\Finanzplanung\finanzplanung.exe"
  powershell -NoProfile -File tool\startmenue.ps1 -Entfernen

Nicht aus einem verpackten Programm heraus aufrufen (z. B. dem Terminal von Claude
Desktop): Windows legt die Verknüpfung dann in dessen privatem Bereich ab, und das
Startmenü sieht sie nicht.
#>
param(
  [string]$Exe,
  [switch]$Entfernen
)

$pfad = Join-Path ([Environment]::GetFolderPath('Programs')) 'Finanzplanung.lnk'

if ($Entfernen) {
  if (Test-Path $pfad) { Remove-Item $pfad; "Verknüpfung entfernt: $pfad" } else { "Keine Verknüpfung vorhanden: $pfad" }
  exit 0
}

if (-not $Exe) {
  $Exe = Join-Path (Split-Path -Parent $PSScriptRoot) 'build\windows\x64\runner\Release\finanzplanung.exe'
}
if (-not (Test-Path $Exe)) {
  "Programmdatei nicht gefunden: $Exe"
  "Zuerst den Release-Build erstellen: flutter build windows --release"
  exit 1
}
$Exe = (Resolve-Path $Exe).Path

# Eine einfache Verknüpfung genügt: Die App meldet sich für die Benachrichtigungen selbst
# bei Windows an, und ihr Symbol steckt in der Programmdatei.
$verknuepfung = (New-Object -ComObject WScript.Shell).CreateShortcut($pfad)
$verknuepfung.TargetPath = $Exe
$verknuepfung.WorkingDirectory = Split-Path -Parent $Exe
$verknuepfung.Description = 'Private Finanzplanung für den Haushalt'
$verknuepfung.Save()
"Verknüpfung angelegt: $pfad"
"  Ziel: $Exe"
