@echo off
setlocal enabledelayedexpansion
chcp 65001 >nul

echo ========================================================================
echo   LastEdge - Clone Public Suite Repositories
echo ========================================================================
echo.

set "ROOT_DIR=%~dp0"
if "%ROOT_DIR:~-1%"=="\" set "ROOT_DIR=%ROOT_DIR:~0,-1%"

call :clone_repo "https://github.com/imlast999/lastedge-trading-engine.git" "engine" || exit /b 1
call :clone_repo "https://github.com/imlast999/lastedge-strategy-lab.git" "lab" || exit /b 1
call :clone_repo "https://github.com/imlast999/lastedge-app.git" "app" || exit /b 1

echo.
echo All public repositories are ready in "%ROOT_DIR%".
echo Next step: run  powershell -ExecutionPolicy Bypass -File .\install.ps1
echo.
exit /b 0

:clone_repo
set "URL=%~1"
set "TARGET=%ROOT_DIR%\%~2"
if exist "%TARGET%\.git" (
    echo [skip] %~2 already exists.
    exit /b 0
)
if exist "%TARGET%" (
    echo [warn] %~2 folder exists without .git, skipping.
    exit /b 0
)
echo [clone] %~2 ^<- %URL%
git clone "%URL%" "%TARGET%"
if errorlevel 1 (
    echo [FAIL] Could not clone %URL%.
    exit /b 1
)
exit /b 0
