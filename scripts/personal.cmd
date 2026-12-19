@echo off
setlocal
set "SCRIPT_DIR=%~dp0"
set "PS_EXE="
for %%P in (pwsh.exe) do if not defined PS_EXE set "PS_EXE=%%~$PATH:P"
if not defined PS_EXE if exist "%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe" set "PS_EXE=%LOCALAPPDATA%\Microsoft\WindowsApps\pwsh.exe"
if not defined PS_EXE if exist "C:\Users\Lenovo\PowerShell\7\pwsh.exe" set "PS_EXE=C:\Users\Lenovo\PowerShell\7\pwsh.exe"
if not defined PS_EXE set "PS_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"

if "%~1"=="" goto :usage
if /i "%~1"=="help" goto :usage
if /i "%~1"=="-h" goto :usage
if /i "%~1"=="/?" goto :usage

if /i "%~1"=="build" (
  "%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%build-personal.ps1" %2 %3 %4 %5 %6 %7 %8 %9
  goto :done
)
if /i "%~1"=="test" (
  "%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%test-personal.ps1" %2 %3 %4 %5 %6 %7 %8 %9
  goto :done
)
if /i "%~1"=="backup" (
  "%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%backup-personal.ps1" %2 %3 %4 %5 %6 %7 %8 %9
  goto :done
)
if /i "%~1"=="rollback" (
  "%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT_DIR%rollback-personal.ps1" %2 %3 %4 %5 %6 %7 %8 %9
  goto :done
)
echo Unknown command: %1
goto :usage

:usage
echo Reasonix personal build helper
echo.
echo   scripts\personal.cmd build ^<version^> [-SelfSign] [-SkipTests] [-NoDeps] [-SkipBackup]
echo       Build the Windows installer from the current git HEAD.
echo       Example: scripts\personal.cmd build 1.39.13
echo.
echo   scripts\personal.cmd test [-Full]
echo       Run the quick regression checks (or the fuller local test set).
echo.
echo   scripts\personal.cmd backup [-Full]
echo       Back up Reasonix user data before upgrading or rolling back.
echo.
echo   scripts\personal.cmd rollback [^<version^>] [-Silent]
echo       List archived installers, or roll back to one of them.
echo.
echo See docs\PERSONAL_BUILD.md for the full workflow and caveats.
if /i "%~1"=="help" exit /b 0
if /i "%~1"=="-h" exit /b 0
if /i "%~1"=="/?" exit /b 0
exit /b 2

:done
exit /b %ERRORLEVEL%
