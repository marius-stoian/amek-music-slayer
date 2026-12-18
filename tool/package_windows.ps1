# Builds the Windows app and packs it as dist\AmekMusicSlayer-<version>-windows-x64.zip
# Usage (from the project folder):  powershell -ExecutionPolicy Bypass -File tool\package_windows.ps1
$ErrorActionPreference = 'Stop'
$version = (Select-String -Path pubspec.yaml -Pattern '^version:\s*([0-9.]+)').Matches[0].Groups[1].Value
flutter build windows --release
$name = "AmekMusicSlayer-$version-windows-x64"
New-Item -ItemType Directory -Force -Path dist | Out-Null
$out = Join-Path dist $name
if (Test-Path $out) { Remove-Item -Recurse -Force $out }
Copy-Item -Recurse build\windows\x64\runner\Release $out
Compress-Archive -Path "$out\*" -DestinationPath "dist\$name.zip" -Force
Write-Host "Packed dist\$name.zip (run $name\amek_music_slayer.exe)"
