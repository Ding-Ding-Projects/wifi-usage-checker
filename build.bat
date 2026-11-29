@echo off
setlocal
pushd "%~dp0" || exit /b 1
if not defined PRIVATE_INSTRUCTIONS_SOURCE for /f "delims=" %%V in ('git config --local --get privateInstructions.source 2^>nul') do set "PRIVATE_INSTRUCTIONS_SOURCE=%%V"
if defined PRIVATE_INSTRUCTIONS_SOURCE (
  node "%~dp0scripts\check-vocabulary.mjs"
  if errorlevel 1 (
    popd
    exit /b 1
  )
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -File "%~dp0tests\collector.ps1"
set "wifiBuildExit=%ERRORLEVEL%"
popd
exit /b %wifiBuildExit%
