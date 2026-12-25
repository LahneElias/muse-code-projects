@echo off
setlocal
set "TARGET=%USERPROFILE%\Documents\Muse\ResidentialProxyPort"
set "STARTUP=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup"

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*Update-ResidentialProxyPort.ps1*' -or $_.CommandLine -like '*Watch-ResidentialProxyPortTrigger.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"
timeout /t 1 /nobreak >nul

mkdir "%TARGET%" 2>nul
copy /Y "%~dp0Watch-ResidentialProxyPortTrigger.ps1" "%TARGET%\Watch-ResidentialProxyPortTrigger.ps1" >nul
if errorlevel 1 (
  echo Copy failed.
  pause
  exit /b 1
)
del /Q "%TARGET%\Update-ResidentialProxyPort.ps1" 2>nul
del /Q "%TARGET%\residential-proxy-port.trigger.json" 2>nul
del /Q "%TARGET%\residential-proxy-port.json" 2>nul

> "%STARTUP%\ClaudeResidentialProxyPortHelper.bat" echo @echo off
>> "%STARTUP%\ClaudeResidentialProxyPortHelper.bat" echo start "" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%TARGET%\Watch-ResidentialProxyPortTrigger.ps1"

start "" /min powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%TARGET%\Watch-ResidentialProxyPortTrigger.ps1"

echo Installed and waiting.
echo It does not query the port periodically.
echo On the query trigger it queries the port once.
echo On the end trigger it turns the Windows system proxy off once.
pause
