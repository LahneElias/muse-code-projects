@echo off
setlocal
set "TARGET=%USERPROFILE%\Documents\Muse\ResidentialProxyPort"
set "STARTUP=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup"

mkdir "%TARGET%" 2>nul
copy /Y "%~dp0Update-ResidentialProxyPort.ps1" "%TARGET%\Update-ResidentialProxyPort.ps1" >nul
if errorlevel 1 (
  echo Copy failed.
  pause
  exit /b 1
)

> "%STARTUP%\ClaudeResidentialProxyPortHelper.bat" echo @echo off
>> "%STARTUP%\ClaudeResidentialProxyPortHelper.bat" echo start "" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%TARGET%\Update-ResidentialProxyPort.ps1"

start "" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%TARGET%\Update-ResidentialProxyPort.ps1"

echo Installed and started.
echo Port file: %TARGET%\residential-proxy-port.json
echo It will also start automatically after you sign in to Windows.
pause
