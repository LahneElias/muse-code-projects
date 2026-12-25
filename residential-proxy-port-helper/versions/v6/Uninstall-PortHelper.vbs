Option Explicit
' Zero-window entry point. The uninstaller itself shows a short result dialog
' when it is done, so the user always gets a confirmation.
Dim sh, fso, dir, cmd
Set sh = CreateObject("WScript.Shell")
Set fso = CreateObject("Scripting.FileSystemObject")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
cmd = """C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"" -NoProfile -NonInteractive -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File """ & dir & "\Uninstall-PortHelper.ps1"""
sh.Run cmd, 0, False
