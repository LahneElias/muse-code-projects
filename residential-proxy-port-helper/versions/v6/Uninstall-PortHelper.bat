@echo off
REM -STA is required for the result dialog (MessageBox needs a single-threaded apartment).
powershell.exe -NoProfile -NonInteractive -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0Uninstall-PortHelper.ps1"
exit /b %ERRORLEVEL%
