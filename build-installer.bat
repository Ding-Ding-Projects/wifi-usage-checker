@echo off
setlocal
pushd "%~dp0" || exit /b 1
if /i "%~1"=="--production" (
  call "%~dp0build.bat" --production
) else (
  call "%~dp0build.bat" /s
)
if errorlevel 1 (
  popd
  exit /b 1
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -File "%~dp0scripts\build-installer.ps1"
set "wifiBuildExit=%ERRORLEVEL%"
popd
exit /b %wifiBuildExit%
