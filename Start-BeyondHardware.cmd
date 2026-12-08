@echo off
setlocal
powershell.exe -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0BeyondHardware.ps1" %*
if errorlevel 1 (
  echo Beyond Hardware Lab could not start. See the error above.
  pause
  exit /b 1
)
endlocal
