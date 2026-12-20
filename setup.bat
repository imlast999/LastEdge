@echo off
setlocal
chcp 65001 >nul

call "%~dp0clone_repos.bat" %*
if errorlevel 1 exit /b 1

if exist "%~dp0install.ps1" (
    echo.
    echo == Running Windows environment & dependency installer ==
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1"
    if errorlevel 1 exit /b 1
)

echo.
echo Setup complete! Run .\lastedge.bat to open the interactive launcher menu.
echo.
