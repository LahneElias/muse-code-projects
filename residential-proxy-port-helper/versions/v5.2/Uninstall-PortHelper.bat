@echo off
powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0Uninstall-PortHelper.ps1"
exit /b %ERRORLEVEL%
