@echo off
setlocal
cd /d "%~dp0.."

set "CSC=%SystemRoot%\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if not exist "%CSC%" set "CSC=%SystemRoot%\Microsoft.NET\Framework\v4.0.30319\csc.exe"
if not exist "%CSC%" (
    echo ERROR: .NET Framework 4.x csc.exe compiler not found.
    exit /b 1
)

if not exist bin md bin
if not exist dist md dist
if not exist dist\modules md dist\modules
if not exist dist\backups md dist\backups
if not exist dist\logs md dist\logs

rem Remove any stale executables before compiling so a failed build cannot leave stale outputs
if exist bin\RazerSynapseRepair.exe del /f /q bin\RazerSynapseRepair.exe
if exist dist\RazerSynapseRepair.exe del /f /q dist\RazerSynapseRepair.exe
if exist RazerSynapseRepair.exe del /f /q RazerSynapseRepair.exe

"%CSC%" /target:winexe /platform:x64 /optimize+ /win32manifest:src\app.manifest /out:bin\RazerSynapseRepair.exe src\RazerSynapseRepair.cs
if errorlevel 1 goto :fail

copy /y bin\RazerSynapseRepair.exe dist\RazerSynapseRepair.exe >nul
if errorlevel 1 goto :fail
copy /y bin\RazerSynapseRepair.exe RazerSynapseRepair.exe >nul
if errorlevel 1 goto :fail
copy /y modules\RazerRepairEngine.ps1 dist\modules\RazerRepairEngine.ps1 >nul
if errorlevel 1 goto :fail
copy /y modules\SynapseUpdateProtection.ps1 dist\modules\SynapseUpdateProtection.ps1 >nul
if errorlevel 1 goto :fail
copy /y Run-Repair.bat dist\Run-Repair.bat >nul
if errorlevel 1 goto :fail
copy /y README.md dist\README.md >nul
if errorlevel 1 goto :fail

echo SUCCESS: Build completed.
exit /b 0

:fail
echo ERROR: Compilation or staging failed.
exit /b 1
