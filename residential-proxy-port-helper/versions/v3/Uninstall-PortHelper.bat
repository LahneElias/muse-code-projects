@echo off
setlocal
set "TARGET=%USERPROFILE%\Documents\Muse\ResidentialProxyPort"
set "STARTUP=%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup"

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*Update-ResidentialProxyPort.ps1*' -or $_.CommandLine -like '*Watch-ResidentialProxyPortTrigger.ps1*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }"
del /Q "%STARTUP%\ClaudeResidentialProxyPortHelper.bat" 2>nul
rmdir /S /Q "%TARGET%" 2>nul

echo Uninstalled.
pause
