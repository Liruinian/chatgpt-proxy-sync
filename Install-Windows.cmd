@echo off
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy RemoteSigned -File "%~dp0windows\ProxySync.ps1" -Action Install
set "rc=%errorlevel%"
pause
exit /b %rc%
