@echo off
setlocal
cd /d "%~dp0"

set "EXE_PATH=%~dp0RazerSynapseRepair.exe"
if not exist "%EXE_PATH%" (
    if exist "%~dp0dist\RazerSynapseRepair.exe" (
        set "EXE_PATH=%~dp0dist\RazerSynapseRepair.exe"
    ) else if exist "%~dp0bin\RazerSynapseRepair.exe" (
        set "EXE_PATH=%~dp0bin\RazerSynapseRepair.exe"
    )
)

if not exist "%EXE_PATH%" (
    echo [ERROR] RazerSynapseRepair.exe not found!
    echo Please run scripts\build.bat first to compile the executable,
    echo or download a pre-compiled release package.
    pause
    exit /b 1
)

:: Check for administrative privileges
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting Administrator privileges...
    powershell -NoProfile -Command "Start-Process -FilePath $env:EXE_PATH -Verb RunAs"
    exit /b
)

start "" "%EXE_PATH%"
exit /b
