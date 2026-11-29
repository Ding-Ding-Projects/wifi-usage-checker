@echo off
setlocal
call "%~dp0download-dependencies.bat"
if errorlevel 1 exit /b 1
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -File "%~dp0WifiUsageChecker.ps1" -Mode InstallStartup
exit /b %ERRORLEVEL%
