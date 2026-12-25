@echo off
REM ===========================================================================
REM  Flash-TWRP.bat - one-click launcher for Windows.
REM  Finds Git Bash and runs flash-twrp.sh. All real logic lives in that script.
REM  Read DISCLAIMER.md first. This can brick the device; you accept all risk.
REM
REM  Usage:  double-click, or:  Flash-TWRP.bat --ip 192.168.1.50
REM          Flash-TWRP.bat status
REM ===========================================================================
setlocal
cd /d "%~dp0"

set "BASH="
for %%G in (
  "%ProgramFiles%\Git\bin\bash.exe"
  "%ProgramFiles(x86)%\Git\bin\bash.exe"
  "%LocalAppData%\Programs\Git\bin\bash.exe"
) do if exist "%%~G" set "BASH=%%~G"

REM A bare "bash" is not used: on Windows that is usually WSL, which cannot run this script.
if not defined BASH (
  echo.
  echo Git Bash was not found.
  echo Install Git for Windows ^(https://git-scm.com/download/win^) and re-run,
  echo or run flash-twrp.sh from WSL / Linux / macOS instead.
  echo.
  pause
  exit /b 1
)

echo Using bash: %BASH%
"%BASH%" ./flash-twrp.sh %*
set "RC=%ERRORLEVEL%"
echo.
echo flash-twrp.sh exited with code %RC%.
pause
exit /b %RC%
