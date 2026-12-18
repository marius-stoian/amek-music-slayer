# Builds the Windows app and packs it as dist\AmekMusicSlayer-<version>-windows-x64.zip
# Usage (from the project folder):  powershell -ExecutionPolicy Bypass -File tool\package_windows.ps1
$ErrorActionPreference = 'Stop'
$version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value
flutter build windows --release
$name = "AmekMusicSlayer-$version-windows-x64"
New-Item -ItemType Directory -Force -Path dist | Out-Null
$out = Join-Path dist $name
$zip = "dist\$name.zip"
# Never delete anything: an earlier package of the same version is renamed, not removed.
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
if (Test-Path $out) { Rename-Item $out "$name-old-$stamp" }
if (Test-Path $zip) { Rename-Item $zip "$name-old-$stamp.zip" }
Copy-Item -Recurse build\windows\x64\runner\Release $out
Compress-Archive -Path "$out\*" -DestinationPath $zip
Write-Host "Packed dist\$name.zip (run $name\amek_music_slayer.exe)"
