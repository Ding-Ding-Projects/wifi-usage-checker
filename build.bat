@echo off
setlocal
pushd "%~dp0" || exit /b 1
call "%~dp0download-dependencies.bat"
if errorlevel 1 (
  popd
  exit /b 1
)
if not defined PRIVATE_INSTRUCTIONS_SOURCE for /f "delims=" %%V in ('git config --local --get privateInstructions.source 2^>nul') do set "PRIVATE_INSTRUCTIONS_SOURCE=%%V"
if defined PRIVATE_INSTRUCTIONS_SOURCE (
  node "%~dp0scripts\check-vocabulary.mjs"
  if errorlevel 1 (
    popd
    exit /b 1
  )
)
set "wifiBuildExit=0"
if /i "%~1"=="--production" goto buildLauncher
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -File "%~dp0tests\collector.ps1"
set "wifiBuildExit=%ERRORLEVEL%"
:buildLauncher
if "%wifiBuildExit%"=="0" (
  "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -File "%~dp0scripts\build-launcher.ps1"
  if errorlevel 1 set "wifiBuildExit=1"
)
if "%wifiBuildExit%"=="0" if /i "%~1"=="--run" (
  call "%~dp0install-startup.bat"
  if errorlevel 1 set "wifiBuildExit=1"
)
popd
exit /b %wifiBuildExit%
