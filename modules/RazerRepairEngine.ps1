<#
.SYNOPSIS
    Razer Synapse 4 Public Edition Repair Engine Module.
.DESCRIPTION
    Provides automated detection, backup, repair, and verification across
    the Audio Endpoint APO pipeline and Synapse 4 Engine (4.0.896 / 4.0.896.29)
    automatic update protection while preserving the user's existing Windows autostart setting.
#>
[CmdletBinding()]
param (
    [Parameter(Position = 0)]
    [ValidateSet("Status", "Repair", "EnableUpdates", "Rollback", "Help")]
    [string]$Action = "Status",

    [switch]$Json,
    [switch]$SkipAudio,
    [switch]$SkipUpdateProtection,
    [switch]$SkipAutostart,
    [switch]$TestMode,

    [string]$TargetRoot = "$env:LOCALAPPDATA\Razer\RazerAppEngine",
    [string]$ProgramFilesRoot = (Join-Path $env:ProgramFiles "Razer\RazerAppEngine"),
    [string]$BackupDir = $null,
    [string]$FallbackBackupDir = $null,
    [string]$LogDir = $null
)

$ErrorActionPreference = "Stop"

# Resolve Module & App Directories
$ModuleRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$AppRoot = Split-Path -Parent $ModuleRoot
$AppBackups = Join-Path $AppRoot "backups"

# Test writability of AppRoot (for read-only USB or media)
$isAppWritable = $false
try {
    $probe = Join-Path $AppRoot (".probe_" + [System.Guid]::NewGuid().ToString("N"))
    [System.IO.File]::WriteAllText($probe, "1")
    if (Test-Path -LiteralPath $probe) {
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        $isAppWritable = $true
    }
} catch {
    $isAppWritable = $false
}

if (-not $isAppWritable) {
    $persistentRoot = Join-Path $env:ProgramData "Razer\SynapseRepair"
    if (-not $BackupDir) { $BackupDir = Join-Path $persistentRoot "backups" }
    if (-not $LogDir)    { $LogDir    = Join-Path $persistentRoot "logs" }
} else {
    if (-not $BackupDir) { $BackupDir = Join-Path $AppRoot "backups" }
    if (-not $LogDir)    { $LogDir    = Join-Path $AppRoot "logs" }
}

$LogsDir = $LogDir
if (-not (Test-Path -LiteralPath $LogsDir)) {
    try { New-Item -ItemType Directory -Path $LogsDir -Force | Out-Null } catch {}
}
if (-not (Test-Path -LiteralPath $BackupDir)) {
    try { New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null } catch {}
}

# Ensure master backup files are accessible in $BackupDir if fallback is used
$srcMasterBak = Join-Path $AppBackups "f9ba752e57509440_0_original.bak"
$dstMasterBak = Join-Path $BackupDir "f9ba752e57509440_0_original.bak"
if ((Test-Path -LiteralPath $srcMasterBak) -and (-not (Test-Path -LiteralPath $dstMasterBak))) {
    try {
        Copy-Item -LiteralPath $srcMasterBak -Destination $dstMasterBak -Force -ErrorAction SilentlyContinue
        $srcMasterJson = Join-Path $AppBackups "f9ba752e57509440_0_original.json"
        $dstMasterJson = Join-Path $BackupDir "f9ba752e57509440_0_original.json"
        if (Test-Path -LiteralPath $srcMasterJson) {
            Copy-Item -LiteralPath $srcMasterJson -Destination $dstMasterJson -Force -ErrorAction SilentlyContinue
        }
    } catch {}
}

$LogFile = Join-Path $LogsDir ("repair_log_" + (Get-Date -Format "yyyyMMdd_HHmmss") + ".txt")

function Write-RepairLog {
    param ([string]$Message, [string]$Level = "INFO")
    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $line = "[$ts] [$Level] $Message"
    try {
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    } catch {}
    
    if (-not $Json) {
        $color = "White"
        if ($Level -eq "SUCCESS") { $color = "Green" }
        elseif ($Level -eq "WARN") { $color = "Yellow" }
        elseif ($Level -eq "ERROR") { $color = "Red" }
        elseif ($Level -eq "STAGE") { $color = "Cyan" }
        Write-Host $line -ForegroundColor $color
    }
}

function Compute-FileSha256 {
    param ([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    try {
        $sha = [System.Security.Cryptography.SHA256]::Create()
        $stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $h = $sha.ComputeHash($stream)
            return ([System.BitConverter]::ToString($h)).Replace("-", "").ToUpperInvariant()
        } finally {
            $stream.Close()
            $stream.Dispose()
            $sha.Dispose()
        }
    } catch { return $null }
}

function Invoke-UpdateProtectionModule {
    param ([string]$SubAction)
    $updateScript = Join-Path $ModuleRoot "SynapseUpdateProtection.ps1"
    if (-not (Test-Path -LiteralPath $updateScript)) { return $null }
    $psArgs = @(
        "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $updateScript,
        "-Action", $SubAction, "-Json",
        "-ProgramFilesRoot", $ProgramFilesRoot,
        "-TargetRoot", $TargetRoot,
        "-BackupDir", $BackupDir
    )
    if ($FallbackBackupDir) {
        $psArgs += @("-FallbackBackupDir", $FallbackBackupDir)
    }
    $rawOut = & powershell @psArgs
    $ec = $LASTEXITCODE
    $parsed = $null
    try { $parsed = $rawOut | ConvertFrom-Json } catch { $parsed = $rawOut }
    return [PSCustomObject]@{ ExitCode = $ec; Raw = $rawOut; Data = $parsed }
}

function Test-IsRazerAudioEndpoint {
    param (
        [string]$FriendlyName,
        [string]$DeviceDesc,
        [string]$FullName
    )
    $patterns = @(
        "*Razer*",
        "*BlackShark*",
        "*Kraken*",
        "*Barracuda*",
        "*Nari*",
        "*Kaira*",
        "*Opus*",
        "*Hammerhead*",
        "*Nommo*",
        "*Leviathan*",
        "*THX Spatial*"
    )
    foreach ($val in @($FriendlyName, $DeviceDesc, $FullName)) {
        if (-not [string]::IsNullOrWhiteSpace($val)) {
            foreach ($pat in $patterns) {
                if ($val -like $pat) { return $true }
            }
        }
    }
    return $false
}

# -------------------------------------------------------------
# STAGE A: ENVIRONMENT DETECTION & SYSTEM STATUS
# -------------------------------------------------------------
function Get-RazerSystemStatus {
    Write-RepairLog "Executing System Status Detection..." "INFO"

    $status = [ordered]@{
        OS                  = [System.Environment]::OSVersion.VersionString
        Is64Bit             = [System.Environment]::Is64BitOperatingSystem
        Timestamp           = (Get-Date -Format "yyyy-MM-ddTHH:mm:sszzz")
        SynapseInstalled    = $false
        SynapseVersion      = "NOT_INSTALLED"
        EngineVersion       = "UNKNOWN"
        EngineSupported     = $false
        AudioEndpointFound  = $false
        AudioEndpointGuid   = $null
        AudioEndpointName   = $null
        AudioEndpoints      = @()
        DisableSysFxFxProps = $null
        DisableSysFxProps   = $null
        AudioApoLoaded      = $false
        UpdateProtection    = "UNKNOWN"
        UpdateHash          = $null
        AutostartDisabled   = $false
        OverallHealth       = "UNKNOWN"
    }

    # 1. Detect Synapse & Engine Versions
    if (Test-Path -LiteralPath $ProgramFilesRoot) {
        $appDirs = Get-ChildItem -LiteralPath $ProgramFilesRoot -Directory -Filter "app-*" -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending
        if ($appDirs.Count -ge 1) {
            $status.SynapseInstalled = $true
            $status.EngineVersion = $appDirs[0].Name -replace '^app-', ''
            $exe = Join-Path $appDirs[0].FullName "RazerAppEngine.exe"
            if (Test-Path -LiteralPath $exe) {
                $vi = (Get-Item -LiteralPath $exe).VersionInfo
                if ($vi.ProductVersion) { $status.EngineVersion = $vi.ProductVersion.Trim() }
            }
        }
    }

    $uninstallKeys = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Razer Synapse",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Razer Synapse"
    )
    foreach ($uk in $uninstallKeys) {
        if (Test-Path -LiteralPath $uk) {
            $status.SynapseInstalled = $true
            $dv = (Get-ItemProperty -LiteralPath $uk -Name "DisplayVersion" -ErrorAction SilentlyContinue).DisplayVersion
            if ($dv) { $status.SynapseVersion = $dv.Trim() }
        }
    }

    # 2. Detect Audio Endpoints & THX APO dynamically (supports all active Razer / THX devices)
    $renderKey = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render"
    $matchedEndpoints = @()
    if (Test-Path -LiteralPath $renderKey) {
        $endpoints = Get-ChildItem -LiteralPath $renderKey -ErrorAction SilentlyContinue
        foreach ($ep in $endpoints) {
            $epPath = $ep.PSPath
            $state = (Get-ItemProperty -LiteralPath $epPath -ErrorAction SilentlyContinue).DeviceState
            if ($state -eq 1) { # DEVICE_STATE_ACTIVE
                $propsPath = Join-Path $epPath "Properties"
                $propsObj = Get-ItemProperty -LiteralPath $propsPath -ErrorAction SilentlyContinue
                $friendlyName = if ($propsObj) { $propsObj.'{a45c254e-df1c-4efd-8020-67d146a850e0},2' } else { $null }
                $devDesc      = if ($propsObj) { $propsObj.'{b3f8fa53-0004-438e-9003-51a46e139bfc},6' } else { $null }
                $fullName     = if ($propsObj) { $propsObj.'{a45c254e-df1c-4efd-8020-67d146a850e0},14' } else { $null }

                if (Test-IsRazerAudioEndpoint -FriendlyName $friendlyName -DeviceDesc $devDesc -FullName $fullName) {
                    $fxVal = $null
                    $pVal  = $null
                    $fxPropsPath = Join-Path $epPath "FxProperties"
                    if (Test-Path -LiteralPath $fxPropsPath) {
                        $fxItem = Get-Item -LiteralPath $fxPropsPath
                        $fxVal = $fxItem.GetValue('{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5')
                    }
                    if (Test-Path -LiteralPath $propsPath) {
                        $pItem = Get-Item -LiteralPath $propsPath
                        $pVal = $pItem.GetValue('{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5')
                    }

                    $displayName = if (-not [string]::IsNullOrWhiteSpace($devDesc)) {
                        if (-not [string]::IsNullOrWhiteSpace($friendlyName) -and ($devDesc -notlike "*$friendlyName*")) { "$devDesc ($friendlyName)" } else { $devDesc }
                    } elseif (-not [string]::IsNullOrWhiteSpace($fullName)) {
                        $fullName
                    } else {
                        $friendlyName
                    }

                    $matchedEndpoints += [PSCustomObject]@{
                        Guid                = $ep.PSChildName
                        Name                = $displayName
                        DisableSysFxFxProps = $fxVal
                        DisableSysFxProps   = $pVal
                    }
                }
            }
        }
    }

    if ($matchedEndpoints.Count -gt 0) {
        $status.AudioEndpointFound = $true
        $status.AudioEndpoints = $matchedEndpoints
        # Prioritize any endpoint that currently needs repair for top-level summary fields
        $primaryEp = $matchedEndpoints | Where-Object {
            ($_.DisableSysFxFxProps -ne 0) -or (($null -ne $_.DisableSysFxProps) -and ($_.DisableSysFxProps -ne 0))
        } | Select-Object -First 1
        if (-not $primaryEp) { $primaryEp = $matchedEndpoints[0] }

        $status.AudioEndpointGuid   = $primaryEp.Guid
        $status.AudioEndpointName   = if ($matchedEndpoints.Count -gt 1) { "$($primaryEp.Name) (+$($matchedEndpoints.Count - 1) more)" } else { $primaryEp.Name }
        $status.DisableSysFxFxProps = $primaryEp.DisableSysFxFxProps
        $status.DisableSysFxProps   = $primaryEp.DisableSysFxProps
    }

    # Detect THXOutAPO in audiodg.exe
    $audiodg = Get-Process -Name "audiodg" -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($audiodg) {
        try {
            $modules = $audiodg.Modules | Select-Object -ExpandProperty ModuleName -ErrorAction SilentlyContinue
            if ($modules -contains "THXOutAPO-SSE2-v3.dll") {
                $status.AudioApoLoaded = $true
            }
        } catch {}
    }

    # 3. Detect Update Protection State
    try {
        $upCall = Invoke-UpdateProtectionModule -SubAction "Status"
        if ($upCall -and $upCall.Data) {
            $status.UpdateProtection = $upCall.Data.Status
            $status.EngineSupported = [bool]$upCall.Data.Supported
            $status.UpdateHash = $upCall.Data.CurrentHash
        }
    } catch {}

    # 4. Detect Autostart Preference
    $saKey = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"
    if (Test-Path -LiteralPath $saKey) {
        $saVal = (Get-ItemProperty -LiteralPath $saKey -Name "RazerAppEngine" -ErrorAction SilentlyContinue).RazerAppEngine
        if ($saVal -and $saVal.Length -ge 1 -and $saVal[0] -eq 2) {
            $status.AutostartDisabled = $true
        }
    }

    # 5. Overall Health Assessment
    $audioHealthy = ($status.AudioEndpointFound -and ($status.DisableSysFxFxProps -eq 0) -and $status.AudioApoLoaded)
    $updateHealthyOrOptionalSkip = ($status.UpdateProtection -eq "PROTECTED") -or ($status.UpdateProtection -eq "UNSUPPORTED_VERSION") -or ($status.UpdateProtection -eq "UNKNOWN_HASH")

    if ($audioHealthy -and $updateHealthyOrOptionalSkip) {
        $status.OverallHealth = "HEALTHY"
    } else {
        $status.OverallHealth = "REPAIR_REQUIRED"
    }

    return [PSCustomObject]$status
}

# -------------------------------------------------------------
# STAGE B - F: REPAIR EXECUTION
# -------------------------------------------------------------
function Invoke-RazerRepair {
    Write-RepairLog "============================================================" "STAGE"
    Write-RepairLog "   RAZER SYNAPSE 4 PUBLIC EDITION REPAIR WORKFLOW START      " "STAGE"
    Write-RepairLog "============================================================" "STAGE"

    $results = [ordered]@{
        Success               = $true
        Timestamp             = (Get-Date -Format "yyyy-MM-ddTHH:mm:sszzz")
        SessionBackupDir      = $null
        AudioRepairStatus     = "SKIPPED"
        AudioEndpointGuid     = $null
        AudioSysFxRestored    = $false
        UpdateProtectionStatus= "SKIPPED"
        AutostartStatus       = "SKIPPED"
        Message               = ""
        Summary               = @()
    }

    # Pre-Flight Status Check
    $preStatus = Get-RazerSystemStatus

    # Create Session Backup Directory
    $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
    $sessionBak = Join-Path $BackupDir ("repair_session_" + $timestamp)
    New-Item -ItemType Directory -Path $sessionBak -Force | Out-Null
    $results.SessionBackupDir = $sessionBak
    Write-RepairLog "Initialized Repair Session Backup at: $sessionBak" "INFO"

    # ---------------------------------------------------------
    # STAGE C: AUDIO CONFIGURATION REPAIR (Disable_SysFx = 0)
    # ---------------------------------------------------------
    if (-not $SkipAudio) {
        Write-RepairLog "--- STAGE C: Audio Configuration Repair ---" "STAGE"
        
        if ($preStatus.AudioEndpointFound -and $preStatus.AudioEndpoints.Count -gt 0) {
            $results.AudioEndpointGuid = $preStatus.AudioEndpointGuid
            $valKey = "{1da5d803-d492-4edd-8c23-e0c0ffee7f0e},5"
            $anyRepaired = $false
            $anyFailed   = $false

            foreach ($epItem in $preStatus.AudioEndpoints) {
                $epGuid = $epItem.Guid
                Write-RepairLog "Targeting Razer/THX Audio Endpoint: $($epItem.Name) ($epGuid)" "INFO"

                $epBasePath  = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\$epGuid"
                $fxPropsPath = Join-Path $epBasePath "FxProperties"
                $propsPath   = Join-Path $epBasePath "Properties"

                $fxNeedsFix = ($epItem.DisableSysFxFxProps -ne 0)
                $pNeedsFix  = ($null -ne $epItem.DisableSysFxProps) -and ($epItem.DisableSysFxProps -ne 0)

                if ($fxNeedsFix -or $pNeedsFix) {
                    # Back up current registry settings to session backup and verify before modifying
                    $safeGuid = ($epGuid -replace '[^a-zA-Z0-9\-]', '')
                    $regBak = Join-Path $sessionBak ("audio_endpoint_" + $safeGuid + "_before_repair.reg")
                    & reg.exe export "HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\$epGuid" $regBak /y 2>$null | Out-Null
                    $bakExit = $LASTEXITCODE
                    $bakValid = ($bakExit -eq 0) -and (Test-Path -LiteralPath $regBak) -and ((Get-Item -LiteralPath $regBak -ErrorAction SilentlyContinue).Length -gt 0)

                    if (-not $bakValid) {
                        $anyFailed = $true
                        $results.Success = $false
                        Write-RepairLog "Audio registry backup export failed for $epGuid (exit code $bakExit). Aborting audio modification fail-closed." "ERROR"
                    } else {
                        try {
                            Write-RepairLog "Verified audio registry backup at: $regBak" "INFO"
                            Write-RepairLog "Restoring PKEY_AudioEndpoint_Disable_SysFx = 0 for endpoint $epGuid..." "INFO"
                            if ($fxNeedsFix -and (Test-Path -LiteralPath $fxPropsPath)) {
                                Set-ItemProperty -Path $fxPropsPath -Name $valKey -Value 0 -Type DWord -Force
                            }
                            if ($pNeedsFix -and (Test-Path -LiteralPath $propsPath)) {
                                Set-ItemProperty -Path $propsPath -Name $valKey -Value 0 -Type DWord -Force
                            }
                            $anyRepaired = $true
                        } catch {
                            $anyFailed = $true
                            $results.Success = $false
                            Write-RepairLog "Audio registry restoration failed for $epGuid : $($_.Exception.Message)" "ERROR"
                        }
                    }
                } else {
                    Write-RepairLog "Audio effects already operational for $($epItem.Name) (Disable_SysFx = 0)." "SUCCESS"
                }
            }

            if ($anyRepaired -and (-not $TestMode)) {
                Write-RepairLog "Reloading Windows Audio services (Audiosrv, AudioEndpointBuilder)..." "INFO"
                Stop-Service -Name "Audiosrv" -Force -ErrorAction SilentlyContinue
                Restart-Service -Name "AudioEndpointBuilder" -Force -ErrorAction SilentlyContinue
                Start-Sleep -Seconds 1
                Start-Service -Name "Audiosrv" -ErrorAction SilentlyContinue
                Start-Sleep -Seconds 2
            }

            if ($anyFailed) {
                $results.AudioRepairStatus = "FAILED"
            } elseif ($anyRepaired) {
                $results.AudioSysFxRestored = $true
                $results.AudioRepairStatus = "REPAIRED_SUCCESSFULLY"
                Write-RepairLog "Audio effects successfully restored (Disable_SysFx = 0)." "SUCCESS"
            } else {
                $results.AudioRepairStatus = "ALREADY_CORRECT"
                Write-RepairLog "All detected Razer/THX audio endpoints already operational (Disable_SysFx = 0). Service restart unnecessary." "SUCCESS"
            }
        } else {
            $results.AudioRepairStatus = "SKIPPED_NOT_FOUND"
            Write-RepairLog "No active Razer or THX audio endpoint found. Audio repair skipped." "WARN"
        }
    }

    # ---------------------------------------------------------
    # STAGE D: SYNAPSE 4 UPDATE PROTECTION
    # ---------------------------------------------------------
    if (-not $SkipUpdateProtection) {
        Write-RepairLog "--- STAGE D: Synapse Engine Update Protection ---" "STAGE"
        if (Test-Path -LiteralPath (Join-Path $ModuleRoot "SynapseUpdateProtection.ps1")) {
            try {
                $upCall = Invoke-UpdateProtectionModule -SubAction "Disable"
                $upRes = if ($upCall) { $upCall.Data } else { $null }
                if ($upRes -and $upRes.ExitCode -eq 0) {
                    if ($upRes.Message -like "*already enabled*") {
                        $results.UpdateProtectionStatus = "ALREADY_PROTECTED"
                        Write-RepairLog "Automatic update protection is already active (idempotent)." "SUCCESS"
                    } else {
                        $results.UpdateProtectionStatus = "REPAIRED_SUCCESSFULLY"
                        Write-RepairLog "Automatic update protection successfully applied." "SUCCESS"
                    }
                } elseif ($upRes -and $upRes.ExitCode -eq 2) {
                    $results.UpdateProtectionStatus = "SKIPPED_UNSUPPORTED_VERSION"
                    Write-RepairLog "Synapse Engine version '$($upRes.EngineVersion)' is not supported for update protection (4.0.896.29 only). Skipped safely." "WARN"
                } elseif ($upRes -and $upRes.Status -eq "UNKNOWN_HASH") {
                    $results.UpdateProtectionStatus = "SKIPPED_UNSUPPORTED_BUILD"
                    Write-RepairLog "Synapse Engine component hash does not match the supported 4.0.896.29 build. Update protection skipped safely (audio repair is unaffected)." "WARN"
                } else {
                    $results.UpdateProtectionStatus = "FAILED"
                    $results.Success = $false
                    Write-RepairLog "Update protection failed: $(if ($upRes) { $upRes.Message } else { 'No response' })" "ERROR"
                }
            } catch {
                $results.UpdateProtectionStatus = "FAILED"
                $results.Success = $false
                Write-RepairLog "Update protection invocation exception: $($_.Exception.Message)" "ERROR"
            }
        } else {
            $results.UpdateProtectionStatus = "SKIPPED_MODULE_MISSING"
            Write-RepairLog "SynapseUpdateProtection.ps1 module not found." "ERROR"
        }
    }

    # ---------------------------------------------------------
    # STAGE E: SYNAPSE AUTOSTART PREFERENCE (READ-ONLY PRESERVATION)
    # ---------------------------------------------------------
    if (-not $SkipAutostart) {
        Write-RepairLog "--- STAGE E: Synapse Autostart Preference ---" "STAGE"
        $results.AutostartStatus = "PRESERVED_UNCHANGED"
        if ($preStatus.AutostartDisabled) {
            Write-RepairLog "Preserving existing Synapse autostart setting (currently disabled; no changes made)." "SUCCESS"
        } else {
            Write-RepairLog "Preserving existing Synapse autostart setting (no changes made)." "SUCCESS"
        }
    }

    # ---------------------------------------------------------
    # STAGE F: FINAL VERIFICATION & SUMMARY GENERATION
    # ---------------------------------------------------------
    Write-RepairLog "--- STAGE F: Final Post-Repair Verification ---" "STAGE"
    $postStatus = Get-RazerSystemStatus

    $summaryList = @(
        "Audio (Disable_SysFx = 0): $($results.AudioRepairStatus)",
        "Update Protection: $($results.UpdateProtectionStatus)",
        "Autostart Preference: $($results.AutostartStatus)",
        "Overall Health: $($postStatus.OverallHealth)"
    )
    $results.Summary = $summaryList
    $results.Message = "Repair workflow completed. Overall status: $($postStatus.OverallHealth)."

    Write-RepairLog "============================================================" "STAGE"
    Write-RepairLog "                 REPAIR WORKFLOW COMPLETE                   " "STAGE"
    Write-RepairLog "============================================================" "STAGE"
    foreach ($s in $summaryList) {
        Write-RepairLog "  * $s" "INFO"
    }

    return [PSCustomObject]$results
}

# -------------------------------------------------------------
# DISPATCHER
# -------------------------------------------------------------
$outputObj = $null
$exitCode = 0

switch ($Action) {
    "Status" {
        $outputObj = Get-RazerSystemStatus
        $exitCode = 0
    }
    "Repair" {
        $outputObj = Invoke-RazerRepair
        if (-not $outputObj.Success -or $outputObj.AudioRepairStatus -eq "FAILED" -or $outputObj.UpdateProtectionStatus -eq "FAILED") {
            $exitCode = 1
        } else {
            $exitCode = 0
        }
    }
    "EnableUpdates" {
        $upCall = Invoke-UpdateProtectionModule -SubAction "Enable"
        $exitCode = if ($upCall) { $upCall.ExitCode } else { 1 }
        $outputObj = if ($upCall) { $upCall.Data } else { $null }
        if ($outputObj -and $outputObj.Message) {
            Write-RepairLog ("EnableUpdates [{0}]: {1}" -f $outputObj.Status, $outputObj.Message) $(if ($exitCode -eq 0) { "SUCCESS" } else { "ERROR" })
        }
    }
    "Rollback" {
        $upCall = Invoke-UpdateProtectionModule -SubAction "Rollback"
        $exitCode = if ($upCall) { $upCall.ExitCode } else { 1 }
        $outputObj = if ($upCall) { $upCall.Data } else { $null }
        if ($outputObj -and $outputObj.Message) {
            Write-RepairLog ("Rollback [{0}]: {1}" -f $outputObj.Status, $outputObj.Message) $(if ($exitCode -eq 0) { "SUCCESS" } else { "ERROR" })
        }
    }
    "Help" {
        Write-Host "RazerRepairEngine.ps1 Usage:" -ForegroundColor Cyan
        Write-Host "  -Action Status        : Detect current system status."
        Write-Host "  -Action Repair        : Execute repair workflow (Audio APO, Update Protection, Autostart)."
        Write-Host "  -Action EnableUpdates : Re-enable standard automatic Synapse updates."
        Write-Host "  -Action Rollback      : Safe rollback of update protection component."
        Write-Host "  -Json                 : Structured JSON output."
        exit 0
    }
}

if ($Json) {
    if ($outputObj -is [string]) {
        Write-Output $outputObj
    } else {
        $outputObj | ConvertTo-Json -Depth 5
    }
}

exit $exitCode
