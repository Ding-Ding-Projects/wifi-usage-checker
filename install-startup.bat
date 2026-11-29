@echo off
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -File "%~dp0WifiUsageChecker.ps1" -Mode InstallStartup
exit /b %ERRORLEVEL%
