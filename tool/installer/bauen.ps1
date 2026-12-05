# Baut das Installationsprogramm der App: dist\Finanzplanung-Setup-<Version>.exe
#
#   powershell -NoProfile -File tool\installer\bauen.ps1
#   powershell -NoProfile -File tool\installer\bauen.ps1 -OhneBuild     # vorhandenen Release-Build verpacken
#   powershell -NoProfile -File tool\installer\bauen.ps1 -Ziel J:\      # zusätzlich dorthin kopieren
#
# Braucht Inno Setup 6.3 oder neuer (https://jrsoftware.org/isinfo.php) und
# Visual Studio mit der Laufzeit von Visual C++ (bringt der Flutter-Build für
# Windows ohnehin mit). Die Version stammt aus pubspec.yaml.
param(
  [switch]$OhneBuild,
  [string]$Ziel
)

$ErrorActionPreference = 'Stop'
$wurzel = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

$treffer = Select-String -Path (Join-Path $wurzel 'pubspec.yaml') -Pattern '^version:\s*(\d+\.\d+\.\d+)'
if (-not $treffer) { throw 'In pubspec.yaml steht keine Version der Form x.y.z.' }
$version = $treffer.Matches[0].Groups[1].Value

if (-not $OhneBuild) {
  Push-Location $wurzel
  try {
    & flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'Der Release-Build ist gescheitert.' }
  } finally {
    Pop-Location
  }
}
$programm = Join-Path $wurzel 'build\windows\x64\runner\Release\finanzplanung.exe'
if (-not (Test-Path $programm)) {
  throw "Programmdatei nicht gefunden: $programm - zuerst flutter build windows --release"
}

$iscc = @(
  (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
  (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
  (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe')
) | Where-Object { Test-Path $_ } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 (ISCC.exe) nicht gefunden.' }

# Die Laufzeit von Visual C++ liegt der App bei: Nicht jeder Rechner hat sie.
$laufzeit = $null
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (Test-Path $vswhere) {
  $vs = & $vswhere -latest -products * -property installationPath
  if ($vs) {
    $laufzeit = Get-ChildItem (Join-Path $vs 'VC\Redist\MSVC') -Directory -ErrorAction SilentlyContinue |
      Sort-Object Name -Descending |
      ForEach-Object { Get-ChildItem (Join-Path $_.FullName 'x64') -Directory -Filter 'Microsoft.VC*.CRT' -ErrorAction SilentlyContinue } |
      Where-Object { Test-Path (Join-Path $_.FullName 'vcruntime140_1.dll') } |
      Select-Object -First 1 -ExpandProperty FullName
  }
}

$argumente = @("/DAppVersion=$version")
if ($laufzeit) {
  $argumente += "/DLaufzeit=$laufzeit"
} else {
  Write-Warning 'Laufzeit von Visual C++ nicht gefunden - das Installationsprogramm entsteht ohne sie.'
}
$argumente += (Join-Path $PSScriptRoot 'finanzplanung.iss')
& $iscc @argumente
if ($LASTEXITCODE -ne 0) { throw 'Inno Setup hat das Installationsprogramm nicht gebaut.' }

$installer = Join-Path $wurzel "dist\Finanzplanung-Setup-$version.exe"
$summe = (Get-FileHash $installer -Algorithm SHA256).Hash.ToLower()
"Installationsprogramm: $installer"
"SHA-256: $summe"

if ($Ziel) {
  Copy-Item $installer -Destination $Ziel -Force
  "Kopiert nach: $Ziel"
}
