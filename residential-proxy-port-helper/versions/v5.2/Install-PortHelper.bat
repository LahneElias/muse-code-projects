@echo off
powershell.exe -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0Install-PortHelper.ps1"
exit /b %ERRORLEVEL%
