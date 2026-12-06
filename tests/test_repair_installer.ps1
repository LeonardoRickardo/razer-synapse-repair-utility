<#
.SYNOPSIS
    Automated Isolated Test Suite for Razer Synapse 4 Repair Installer.
.DESCRIPTION
    Runs comprehensive unit, integration, and safety tests on staged public repository
    components in an isolated sandbox without modifying live Razer or Windows configurations.
.PARAMETER StockComponentPath
    Optional path to a stock Razer f9ba752e57509440_0 component for end-to-end patch/restore roundtrip testing.
    When omitted, Suite 7 & 8 execute self-contained synthetic failure and safety-guard checks.
#>
param (
    [switch]$KeepSandbox,
    [string]$StockComponentPath = $null
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectRoot = Split-Path -Parent $ScriptDir
$ReleaseDir = $ProjectRoot
$SandboxRoot = Join-Path $env:TEMP ("razer_synapse_test_" + $PID)

$PassCount = 0
$FailCount = 0
$SkipCount = 0
$TotalTests = 0

function Assert-Test {
    param (
        [string]$Description,
        [bool]$Condition,
        [string]$Details = ""
    )
    $script:TotalTests++
    if ($Condition) {
        $script:PassCount++
        Write-Host "  [PASS] $Description" -ForegroundColor Green
    } else {
        $script:FailCount++
        Write-Host "  [FAIL] $Description" -ForegroundColor Red
        if ($Details) {
            Write-Host "         Details: $Details" -ForegroundColor Yellow
        }
    }
}

function Skip-Test {
    param (
        [string]$Description,
        [string]$Reason
    )
    $script:TotalTests++
    $script:SkipCount++
    Write-Host "  [SKIP] $Description ($Reason)" -ForegroundColor Yellow
}

Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "  RAZER SYNAPSE 4 REPAIR INSTALLER ISOLATED TEST SUITE     " -ForegroundColor Cyan
Write-Host "============================================================" -ForegroundColor Cyan
Write-Host "Project Root : $ProjectRoot"
Write-Host "Release Dir  : $ReleaseDir"
Write-Host "Sandbox Root : $SandboxRoot"
Write-Host ""

# Clean previous sandbox if present
if (Test-Path -LiteralPath $SandboxRoot) {
    Remove-Item -LiteralPath $SandboxRoot -Recurse -Force -ErrorAction SilentlyContinue
}
New-Item -ItemType Directory -Path $SandboxRoot -Force | Out-Null

try {
    # -------------------------------------------------------------
    # SUITE 1: PACKAGE INTEGRITY & STRUCTURE
    # -------------------------------------------------------------
    Write-Host "=== Suite 1: Package Integrity & Self-Contained Structure ===" -ForegroundColor Magenta
    
    $srcCs = Join-Path $ReleaseDir "src\RazerSynapseRepair.cs"
    $manifestXml = Join-Path $ReleaseDir "src\app.manifest"
    Assert-Test "src\RazerSynapseRepair.cs exists" (Test-Path -LiteralPath $srcCs)
    Assert-Test "src\app.manifest exists" (Test-Path -LiteralPath $manifestXml)
    
    $runBat = Join-Path $ReleaseDir "Run-Repair.bat"
    Assert-Test "Run-Repair.bat launcher exists" (Test-Path -LiteralPath $runBat)

    $buildBat = Join-Path $ReleaseDir "scripts\build.bat"
    Assert-Test "scripts\build.bat build script exists" (Test-Path -LiteralPath $buildBat)
    
    $readme = Join-Path $ReleaseDir "README.md"
    Assert-Test "README.md exists and is non-empty" ((Test-Path -LiteralPath $readme) -and ((Get-Item $readme).Length -gt 1000))

    $archDoc = Join-Path $ReleaseDir "docs\ARCHITECTURE.md"
    $guideDoc = Join-Path $ReleaseDir "docs\REPAIR_GUIDE.md"
    Assert-Test "docs\ (ARCHITECTURE.md & REPAIR_GUIDE.md) exist" ((Test-Path -LiteralPath $archDoc) -and (Test-Path -LiteralPath $guideDoc))
    
    $engineModule = Join-Path $ReleaseDir "modules\RazerRepairEngine.ps1"
    Assert-Test "modules\RazerRepairEngine.ps1 exists" (Test-Path -LiteralPath $engineModule)
    
    $upModule = Join-Path $ReleaseDir "modules\SynapseUpdateProtection.ps1"
    Assert-Test "modules\SynapseUpdateProtection.ps1 exists" (Test-Path -LiteralPath $upModule)
    
    $gitkeep = Join-Path $ReleaseDir "backups\.gitkeep"
    Assert-Test "backups\.gitkeep placeholder exists" (Test-Path -LiteralPath $gitkeep)

    $repoBak = Join-Path $ReleaseDir "backups\f9ba752e57509440_0_original.bak"
    Assert-Test "Repo backups\ DOES NOT bundle proprietary binary (.bak)" (-not (Test-Path -LiteralPath $repoBak))

    $upContent = Get-Content -LiteralPath $upModule -Raw
    $hasNoVendorExcerpt = ($upContent -notmatch 'OriginalPattern') -and ($upContent -notmatch 'appsbeta') -and ($upContent -notmatch 'engine-manifests')
    Assert-Test "SynapseUpdateProtection.ps1 excludes proprietary JS excerpt" $hasNoVendorExcerpt
    Assert-Test "SynapseUpdateProtection.ps1 does not hardcode CacheStorage bucket UUID" ($upContent -notmatch 'fbd566b7-6dcc-4ad1-8796-7eaefce85c9e')

    # -------------------------------------------------------------
    # SUITE 2: C# GUI COMPILATION & EXECUTABLE VERIFICATION
    # -------------------------------------------------------------
    Write-Host "`n=== Suite 2: C# GUI Compilation & Executable Verification ===" -ForegroundColor Magenta
    
    $sbBuildDir = Join-Path $SandboxRoot "build_verify"
    New-Item -ItemType Directory -Path (Join-Path $sbBuildDir "src") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $sbBuildDir "modules") -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $sbBuildDir "scripts") -Force | Out-Null
    Copy-Item -LiteralPath $srcCs -Destination (Join-Path $sbBuildDir "src\") -Force
    Copy-Item -LiteralPath $manifestXml -Destination (Join-Path $sbBuildDir "src\") -Force
    Copy-Item -LiteralPath $engineModule -Destination (Join-Path $sbBuildDir "modules\") -Force
    Copy-Item -LiteralPath $upModule -Destination (Join-Path $sbBuildDir "modules\") -Force
    Copy-Item -LiteralPath $buildBat -Destination (Join-Path $sbBuildDir "scripts\") -Force
    Copy-Item -LiteralPath $runBat -Destination $sbBuildDir -Force
    Copy-Item -LiteralPath $readme -Destination $sbBuildDir -Force

    Push-Location $sbBuildDir
    try {
        $null = cmd /c "call scripts\build.bat 2>&1"
        $buildExit = $LASTEXITCODE
    } finally {
        Pop-Location
    }
    $guiExe = Join-Path $sbBuildDir "bin\RazerSynapseRepair.exe"
    Assert-Test "RazerSynapseRepair.exe compiled cleanly via scripts\build.bat" (($buildExit -eq 0) -and (Test-Path -LiteralPath $guiExe))
    
    $assemblyLoaded = $false
    try {
        $asm = [System.Reflection.Assembly]::Load([System.IO.File]::ReadAllBytes($guiExe))
        $assemblyLoaded = ($asm -ne $null)
        $entryPoint = $asm.EntryPoint
        Assert-Test "Assembly loads and has valid EntryPoint (Main)" ($entryPoint -ne $null)
    } catch {
        Assert-Test "Assembly loads and has valid EntryPoint (Main)" $false $_.Exception.Message
    }

    # Verify UAC manifest embedding (must contain requireAdministrator)
    $exeBytes = [System.IO.File]::ReadAllBytes($guiExe)
    $exeStr = [System.Text.Encoding]::ASCII.GetString($exeBytes)
    Assert-Test "Embedded manifest requests requireAdministrator" ($exeStr -like "*level=`"requireAdministrator`"*")

    # -------------------------------------------------------------
    # SUITE 3: PUBLIC EDITION GMS3 EXCLUSION & ENGINE INITIALIZATION
    # -------------------------------------------------------------
    Write-Host "`n=== Suite 3: Public Edition GMS3 Exclusion & Engine Initialization ===" -ForegroundColor Magenta

    $sbLogs = Join-Path $SandboxRoot "logs"
    New-Item -ItemType Directory -Path $sbLogs -Force | Out-Null

    # Fingerprint-based scan (never embeds raw key/IV bytes; hashes candidate Base64/hex literals)
    $shaCheck = [System.Security.Cryptography.SHA256]::Create()
    function Test-ContainsForbiddenCryptoFingerprints {
        param ([string[]]$FilePaths)
        $forbiddenFps = @("D61E460CEF589426", "376CCDC5F359B913")
        foreach ($fp in $FilePaths) {
            $txt = Get-Content -LiteralPath $fp -Raw -ErrorAction SilentlyContinue
            if (-not $txt) { continue }
            foreach ($m in [regex]::Matches($txt, "['""]([A-Za-z0-9+/]{20,50}={0,2})['""]")) {
                try {
                    $rawBytes = [System.Convert]::FromBase64String($m.Groups[1].Value)
                    if ($rawBytes.Length -eq 16 -or $rawBytes.Length -eq 32) {
                        $digest = ([System.BitConverter]::ToString($shaCheck.ComputeHash($rawBytes))).Replace("-","").Substring(0,16)
                        if ($forbiddenFps -contains $digest) { return $true }
                    }
                } catch {}
            }
            foreach ($m in [regex]::Matches($txt, '\b([0-9a-fA-F]{32}|[0-9a-fA-F]{64})\b')) {
                $hex = $m.Groups[1].Value
                $rawBytes = New-Object byte[] ($hex.Length / 2)
                for ($i = 0; $i -lt $rawBytes.Length; $i++) { $rawBytes[$i] = [Convert]::ToByte($hex.Substring($i*2, 2), 16) }
                $digest = ([System.BitConverter]::ToString($shaCheck.ComputeHash($rawBytes))).Replace("-","").Substring(0,16)
                if ($forbiddenFps -contains $digest) { return $true }
            }
        }
        return $false
    }

    $prodFiles = Get-ChildItem -LiteralPath $ReleaseDir -Recurse -File | Where-Object { $_.FullName -notlike "*\tests\*" } | Select-Object -ExpandProperty FullName
    $testFiles = Get-ChildItem -LiteralPath (Join-Path $ReleaseDir "tests") -Recurse -File | Select-Object -ExpandProperty FullName
    $engineText = Get-Content -LiteralPath $engineModule -Raw
    $guiText    = Get-Content -LiteralPath $srcCs -Raw

    Assert-Test "Production source contains zero GMS3 AES key/IV constants" ((-not (Test-ContainsForbiddenCryptoFingerprints -FilePaths $prodFiles)) -and ($engineText -notmatch '\$GmsKey|\$GmsIv'))
    Assert-Test "Test suite contains zero GMS3 AES key/IV constants" (-not (Test-ContainsForbiddenCryptoFingerprints -FilePaths $testFiles))
    Assert-Test "No GMS3 encryption/decryption functions remain in modules" ($engineText -notmatch 'Invoke-AesGmsDecrypt|Invoke-AesGmsEncrypt|CryptoXmlSerializer')
    Assert-Test "No GMS3 database repair operations remain in modules" ($engineText -notmatch 'LocalGameListEnc|ExtendedLocalGameListEnc|GameSettingsListEnc|GameManager3|GmsDataRoot')
    Assert-Test "No GMS3-specific GUI controls or queries remain in RazerSynapseRepair.cs" ($guiText -notmatch 'lblGmsVal|GmsServiceStatus|GmsCorruptFound|GmsValidGames|Game Manager 3')
    Assert-Test "No lion.live quarantine operation remains in modules" ($engineText -notmatch 'lion\.live|RiotMetadataRoot|LionQuarantined')
    Assert-Test "No hidden or disabled GMS3 feature flags remain in modules" ($engineText -notmatch 'SkipGms|GmsProgramFilesRoot|GmsRepairStatus')
    $shaCheck.Dispose()

    # Verify public RazerRepairEngine.ps1 initializes and runs supported workflow cleanly without GMS3 properties
    $sbInitBak = Join-Path $SandboxRoot "init_backups"
    $sbInitPF  = Join-Path $SandboxRoot "init_pf"
    $sbInitTR  = Join-Path $SandboxRoot "init_tr"
    New-Item -ItemType Directory -Path $sbInitBak, $sbInitPF, $sbInitTR -Force | Out-Null

    $initRepair = & powershell -NoProfile -ExecutionPolicy Bypass -File $engineModule -Action Repair -TestMode -Json `
        -ProgramFilesRoot $sbInitPF -TargetRoot $sbInitTR -BackupDir $sbInitBak -LogDir $sbLogs `
        -SkipAudio -SkipUpdateProtection -SkipAutostart | ConvertFrom-Json
    $initEc = $LASTEXITCODE
    $hasNoGmsProps = ($null -eq $initRepair.PSObject.Properties['GmsRepairStatus']) -and ($null -eq $initRepair.PSObject.Properties['LionQuarantined'])
    Assert-Test "Public RazerRepairEngine initializes and runs supported workflow cleanly without GMS3 properties" (($initEc -eq 0) -and ($initRepair.Success -eq $true) -and $hasNoGmsProps)

    # -------------------------------------------------------------
    # SUITE 7: DISCOVERY, READ-ONLY STATUS, LOCK & ACTION-LABEL TESTS
    # -------------------------------------------------------------
    Write-Host "`n=== Suite 7: Dynamic Discovery, Read-Only Status & Action Labels ===" -ForegroundColor Magenta

    function Invoke-UpProt {
        param (
            [string]$Action,
            [string]$TargetRoot,
            [string]$PFRoot,
            [string]$BakDir,
            [string]$FallbackDir
        )
        $prevPref = $ErrorActionPreference
        $ErrorActionPreference = "Continue"
        try {
            $raw = & powershell -NoProfile -ExecutionPolicy Bypass -File $upModule `
                -Action $Action -Json -TargetRoot $TargetRoot -ProgramFilesRoot $PFRoot `
                -BackupDir $BakDir -FallbackBackupDir $FallbackDir 2>$null
            $ec = $LASTEXITCODE
            $obj = ($raw | Out-String) | ConvertFrom-Json
            return [PSCustomObject]@{ ExitCode = $ec; Obj = $obj }
        } finally {
            $ErrorActionPreference = $prevPref
        }
    }

    $sha = [System.Security.Cryptography.SHA256]::Create()

    # Setup mock AppEngine in $env:TEMP sandbox using an arbitrary non-hardcoded CacheStorage UUID
    $sbAppData = Join-Path $SandboxRoot "AppData\Local\Razer\RazerAppEngine"
    $sbOriginDir = Join-Path $sbAppData "User Data\Default\Service Worker\CacheStorage\3842aea8f625086ac73d0f8e1c00277da03b0e65"
    $sbBucketA = Join-Path $sbOriginDir "11111111-2222-3333-4444-555555555555"
    New-Item -ItemType Directory -Path $sbBucketA -Force | Out-Null
    $sbTargetFile = Join-Path $sbBucketA "f9ba752e57509440_0"

    $sbProgFiles = Join-Path $SandboxRoot "Program Files\Razer\RazerAppEngine"
    $sbAppVerDir = Join-Path $sbProgFiles "app-4.0.896"
    New-Item -ItemType Directory -Path $sbAppVerDir -Force | Out-Null

    $sbUpBak = Join-Path $SandboxRoot "update_backups"
    $sbFallbackBak = Join-Path $SandboxRoot "fallback_backups"
    New-Item -ItemType Directory -Path $sbUpBak -Force | Out-Null
    New-Item -ItemType Directory -Path $sbFallbackBak -Force | Out-Null
    Assert-Test "Sandbox backups directory starts empty" ((Get-ChildItem -Path $sbUpBak).Count -eq 0)

    # 7A. Missing component detection (FILE_NOT_FOUND)
    $upMissing = Invoke-UpProt -Action Status -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    Assert-Test "Missing component reports FILE_NOT_FOUND (ExitCode 4)" (($upMissing.Obj.Status -eq "FILE_NOT_FOUND") -and ($upMissing.ExitCode -eq 4) -and ($upMissing.Obj.Action -eq "Status"))

    # 7B. Dynamic discovery under unexpected UUID & Status non-destructive guarantee
    $syntheticBytes = New-Object byte[] 581874
    [System.IO.File]::WriteAllBytes($sbTargetFile, $syntheticBytes)
    $targetDirBeforeCount = (Get-ChildItem -LiteralPath $sbBucketA -Force).Count
    $bakDirBeforeCount    = (Get-ChildItem -LiteralPath $sbUpBak -Force).Count
    $targetTimeBefore     = (Get-Item -LiteralPath $sbTargetFile).LastWriteTimeUtc

    $upUnknown = Invoke-UpProt -Action Status -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    $targetDirAfterCount = (Get-ChildItem -LiteralPath $sbBucketA -Force).Count
    $bakDirAfterCount    = (Get-ChildItem -LiteralPath $sbUpBak -Force).Count
    $targetTimeAfter     = (Get-Item -LiteralPath $sbTargetFile).LastWriteTimeUtc

    Assert-Test "Unexpected UUID bucket is dynamically discovered (UNKNOWN_HASH, ExitCode 3)" (($upUnknown.Obj.Status -eq "UNKNOWN_HASH") -and ($upUnknown.ExitCode -eq 3) -and ($upUnknown.Obj.TargetFile -eq $sbTargetFile))
    Assert-Test "Readable+writable target reports IsReadable=True, IsReadOnly=False, WriteAccessLikely=True" (($upUnknown.Obj.IsReadable -eq $true) -and ($upUnknown.Obj.IsReadOnly -eq $false) -and ($upUnknown.Obj.WriteAccessLikely -eq $true))
    Assert-Test "Status makes zero filesystem modifications (counts & timestamps unchanged)" (($targetDirBeforeCount -eq $targetDirAfterCount) -and ($bakDirBeforeCount -eq $bakDirAfterCount) -and ($targetTimeBefore -eq $targetTimeAfter))

    # 7C. Action label consistency on Disable & Enable refusals
    $upDisableUnknown = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    Assert-Test "Disable refuses UNKNOWN_HASH (Action=Disable, ExitCode 3)" (($upDisableUnknown.Obj.Action -eq "Disable") -and ($upDisableUnknown.Obj.Success -eq $false) -and ($upDisableUnknown.ExitCode -eq 3))

    $upEnableUnknown = Invoke-UpProt -Action Enable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    Assert-Test "Enable refuses UNKNOWN_HASH (Action=Enable, ExitCode 3)" (($upEnableUnknown.Obj.Action -eq "Enable") -and ($upEnableUnknown.Obj.Success -eq $false) -and ($upEnableUnknown.ExitCode -eq 3))

    # 7D. Ambiguous / Duplicate candidates (multiple buckets containing component) -> refuse (ExitCode 3)
    $sbBucketB = Join-Path $sbOriginDir "22222222-3333-4444-5555-666666666666"
    New-Item -ItemType Directory -Path $sbBucketB -Force | Out-Null
    $sbTargetB = Join-Path $sbBucketB "f9ba752e57509440_0"
    Copy-Item -LiteralPath $sbTargetFile -Destination $sbTargetB -Force

    $ambStatus  = Invoke-UpProt -Action Status  -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    $ambDisable = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    Assert-Test "Duplicate candidates trigger AMBIGUOUS_COMPONENT on Status (ExitCode 3)" (($ambStatus.Obj.Status -eq "AMBIGUOUS_COMPONENT") -and ($ambStatus.ExitCode -eq 3) -and ($ambStatus.Obj.Candidates.Count -eq 2))
    Assert-Test "Duplicate candidates refuse Disable (Action=Disable, AMBIGUOUS_COMPONENT, ExitCode 3)" (($ambDisable.Obj.Action -eq "Disable") -and ($ambDisable.Obj.Success -eq $false) -and ($ambDisable.Obj.Status -eq "AMBIGUOUS_COMPONENT") -and ($ambDisable.ExitCode -eq 3))

    # Ambiguous differing candidates
    [System.IO.File]::WriteAllText($sbTargetB, "DIFFERENT_CONTENT")
    $ambDiff = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    Assert-Test "Differing ambiguous candidates refuse Disable (AMBIGUOUS_COMPONENT, ExitCode 3)" (($ambDiff.Obj.Success -eq $false) -and ($ambDiff.Obj.Status -eq "AMBIGUOUS_COMPONENT") -and ($ambDiff.ExitCode -eq 3))
    Remove-Item -LiteralPath $sbBucketB -Recurse -Force

    # 7E. Read-Only target behavior (Status remains non-destructive, Disable reports LOCKED with Action=Disable)
    (Get-Item -LiteralPath $sbTargetFile).Attributes = "ReadOnly"
    try {
        $roStatus = Invoke-UpProt -Action Status -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        Assert-Test "Read-only target Status inspects hash without reporting LOCKED" (($roStatus.Obj.Status -eq "UNKNOWN_HASH") -and ($roStatus.Obj.IsReadable -eq $true) -and ($roStatus.Obj.IsReadOnly -eq $true) -and ($roStatus.Obj.WriteAccessLikely -eq $false))

        # Disable on ReadOnly unknown-hash or protected target: let's also confirm LOCKED Action=Disable when protected or stock;
        # For synthetic target, let's test Rollback on ReadOnly with corrupted/valid check or create valid-hash simulation via protected mock
        $roDisable = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        Assert-Test "Disable on read-only target preserves Action=Disable (ExitCode != 0)" (($roDisable.Obj.Action -eq "Disable") -and ($roDisable.Obj.Success -eq $false) -and ($roDisable.ExitCode -ne 0))
    } finally {
        (Get-Item -LiteralPath $sbTargetFile).Attributes = "Normal"
    }

    # 7F. True cross-process exclusive OS file lock -> Status=LOCKED(5), Disable Action=Disable Status=LOCKED(5)
    $lockStream = [System.IO.File]::Open($sbTargetFile, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
    try {
        $lockedStatus  = Invoke-UpProt -Action Status  -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        $lockedDisable = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        Assert-Test "Exclusively locked target reports Status=LOCKED, IsReadable=False (ExitCode 5)" (($lockedStatus.Obj.Status -eq "LOCKED") -and ($lockedStatus.Obj.IsReadable -eq $false) -and ($lockedStatus.ExitCode -eq 5) -and ($lockedStatus.Obj.Action -eq "Status"))
        Assert-Test "Disable on exclusively locked target returns Action=Disable, Status=LOCKED (ExitCode 5)" (($lockedDisable.Obj.Action -eq "Disable") -and ($lockedDisable.Obj.Status -eq "LOCKED") -and ($lockedDisable.Obj.Success -eq $false) -and ($lockedDisable.ExitCode -eq 5))
    } finally {
        $lockStream.Close()
        $lockStream.Dispose()
    }

    # -------------------------------------------------------------
    # SUITE 8: BACKUP FAILURES, METADATA GUARDS & ROLLBACK SAFETY
    # -------------------------------------------------------------
    Write-Host "`n=== Suite 8: Backup Failures, Metadata Guards & Rollback Safety ===" -ForegroundColor Magenta

    # 8A. Missing backup refusal (BACKUP_NOT_FOUND, ExitCode 4)
    $sbEmptyBak = Join-Path $SandboxRoot "empty_rollback_bak"
    New-Item -ItemType Directory -Path $sbEmptyBak -Force | Out-Null
    $noBakRollback = Invoke-UpProt -Action Rollback -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbEmptyBak -FallbackDir (Join-Path $SandboxRoot "empty_fb")
    Assert-Test "Rollback refuses missing master backup (Action=Rollback, BACKUP_NOT_FOUND, ExitCode 4)" (($noBakRollback.Obj.Action -eq "Rollback") -and ($noBakRollback.Obj.Success -eq $false) -and ($noBakRollback.ExitCode -eq 4) -and ($noBakRollback.Obj.Status -eq "BACKUP_NOT_FOUND"))

    # 8B. Corrupted backup refusal (CORRUPT_BACKUP, ExitCode 4)
    $sbCorruptBak = Join-Path $SandboxRoot "corrupt_rollback_bak"
    New-Item -ItemType Directory -Path $sbCorruptBak -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $sbCorruptBak "f9ba752e57509440_0_original.bak"), "CORRUPTED")
    $stCorruptBak = Invoke-UpProt -Action Status -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbCorruptBak -FallbackDir (Join-Path $SandboxRoot "empty_fb")
    $rbCorruptBak = Invoke-UpProt -Action Rollback -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbCorruptBak -FallbackDir (Join-Path $SandboxRoot "empty_fb")
    Assert-Test "Status detects corrupted master backup (BackupExists=True, BackupValid=False)" (($stCorruptBak.Obj.BackupExists -eq $true) -and ($stCorruptBak.Obj.BackupValid -eq $false))
    Assert-Test "Rollback refuses corrupted master backup (CORRUPT_BACKUP, ExitCode 4)" (($rbCorruptBak.Obj.Success -eq $false) -and ($rbCorruptBak.ExitCode -eq 4) -and ($rbCorruptBak.Obj.Status -eq "CORRUPT_BACKUP"))

    # 8C. Backup verification failure helper test (Write-VerifiedBackupFile rejects mismatched hash and leaves no dest/temp files)
    $verifyTestDir = Join-Path $SandboxRoot "verify_fail_unit"
    New-Item -ItemType Directory -Path $verifyTestDir -Force | Out-Null
    $vfSrc = Join-Path $verifyTestDir "src.bin"
    $vfDst = Join-Path $verifyTestDir "dst.bak"
    [System.IO.File]::WriteAllText($vfSrc, "SOURCE_CONTENT")
    $vfCommand = ". '$($upModule.Replace("'","''"))' -Action Help | Out-Null; try { Write-VerifiedBackupFile -SourcePath '$($vfSrc.Replace("'","''"))' -DestinationPath '$($vfDst.Replace("'","''"))' -ExpectedSha256 '0000000000000000000000000000000000000000000000000000000000000000'; 'NO_THROW' } catch { 'THREW' }"
    $vfResult = & powershell -NoProfile -ExecutionPolicy Bypass -Command $vfCommand
    Assert-Test "Backup write verification failure aborts and leaves zero corrupt files" (($vfResult -contains "THREW") -and (-not (Test-Path -LiteralPath $vfDst)) -and ((Get-ChildItem -LiteralPath $verifyTestDir -Filter "*.tmp.*").Count -eq 0))

    # 8D. Leftover temporary files do not disrupt Status or guards
    $leftoverTmp = Join-Path $sbBucketA "synapse_stage_99999.tmp"
    [System.IO.File]::WriteAllText($leftoverTmp, "partial")
    $stLeftover = Invoke-UpProt -Action Status -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    Assert-Test "Leftover .tmp file does not trigger false AMBIGUOUS_COMPONENT" ($stLeftover.Obj.Status -eq "UNKNOWN_HASH")
    Remove-Item -LiteralPath $leftoverTmp -Force

    # 8E. Incompatible newer engine version refusal (app-4.1.0, ExitCode 2) across all 4 actions
    Start-Sleep -Milliseconds 1100
    $sbAppVerNew = Join-Path $sbProgFiles "app-4.1.0"
    New-Item -ItemType Directory -Path $sbAppVerNew -Force | Out-Null

    $vStatus   = Invoke-UpProt -Action Status   -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    $vDisable  = Invoke-UpProt -Action Disable  -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    $vEnable   = Invoke-UpProt -Action Enable   -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    $vRollback = Invoke-UpProt -Action Rollback -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    Assert-Test "Unsupported Engine 4.1.0 refused by all 4 actions with exact Action labels & ExitCode 2" (
        ($vStatus.ExitCode -eq 2 -and $vStatus.Obj.Action -eq "Status") -and
        ($vDisable.ExitCode -eq 2 -and $vDisable.Obj.Action -eq "Disable") -and
        ($vEnable.ExitCode -eq 2 -and $vEnable.Obj.Action -eq "Enable") -and
        ($vRollback.ExitCode -eq 2 -and $vRollback.Obj.Action -eq "Rollback")
    )
    Remove-Item -LiteralPath $sbAppVerNew -Recurse -Force

    # 8F. Unrelated CacheStorage origin directory is ignored (no false match / no false ambiguity)
    $unrelatedOriginBucket = Join-Path $sbAppData "User Data\Default\Service Worker\CacheStorage\0000000000000000000000000000000000000000\aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
    New-Item -ItemType Directory -Path $unrelatedOriginBucket -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $unrelatedOriginBucket "f9ba752e57509440_0"), "UNRELATED_ORIGIN_DATA")
    $stUnrel = Invoke-UpProt -Action Status -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    Assert-Test "Unrelated CacheStorage origin is ignored cleanly" (($stUnrel.Obj.Status -eq "UNKNOWN_HASH") -and ($stUnrel.Obj.TargetFile -eq $sbTargetFile))
    Remove-Item -LiteralPath (Split-Path -Parent $unrelatedOriginBucket) -Recurse -Force

    # 8G. Paths with spaces/parentheses & incorrect component size (100 bytes) rejected cleanly with target hash preserved
    $sbSpaceRoot = Join-Path $SandboxRoot "AppData (With Spaces)\RazerAppEngine"
    $sbSpaceBucket = Join-Path $sbSpaceRoot "User Data\Default\Service Worker\CacheStorage\3842aea8f625086ac73d0f8e1c00277da03b0e65\33333333-4444-5555-6666-777777777777"
    New-Item -ItemType Directory -Path $sbSpaceBucket -Force | Out-Null
    $sbSpaceFile = Join-Path $sbSpaceBucket "f9ba752e57509440_0"
    [System.IO.File]::WriteAllBytes($sbSpaceFile, ([byte[]](0..99)))
    $spaceHashBefore = ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($sbSpaceFile))) -replace '-').ToUpperInvariant()
    $spaceDisable = Invoke-UpProt -Action Disable -TargetRoot $sbSpaceRoot -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
    $spaceHashAfter = ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($sbSpaceFile))) -replace '-').ToUpperInvariant()
    Assert-Test "Space/paren path + truncated 100-byte file rejected (ExitCode 3, bytes unchanged)" (($spaceDisable.Obj.Success -eq $false) -and ($spaceDisable.ExitCode -eq 3) -and ($spaceHashBefore -eq $spaceHashAfter))

    # 8H. Direct structural parser rejection tests (malformed JS: missing ';', wrong method, unbalanced braces, control byte)
    $structUnitCmd = @"
. '$($upModule.Replace("'","''"))' -Action Help | Out-Null
`$p = `$SupportedVersions['4.0.896']
function MakeBuf([byte]`$prev, [string]`$sliceStr) {
    `$b = New-Object byte[] `$p.ExpectedLength
    `$b[`$p.PatchOffset - 1] = `$prev
    `$sb = [System.Text.Encoding]::ASCII.GetBytes(`$sliceStr.PadRight(`$p.PatchLength, ' '))
    [System.Buffer]::BlockCopy(`$sb, 0, `$b, `$p.PatchOffset, `$p.PatchLength)
    return `$b
}
`$r1 = (Test-TargetMethodStructure -Buffer (MakeBuf 0x20 ('getManifestURL(){' + ('a'*357) + '}')) -Profile `$p).Valid
`$r2 = (Test-TargetMethodStructure -Buffer (MakeBuf 0x3B ('otherMethodName(){' + ('a'*356) + '}')) -Profile `$p).Valid
`$r3 = (Test-TargetMethodStructure -Buffer (MakeBuf 0x3B ('getManifestURL(){{' + ('a'*356) + '}')) -Profile `$p).Valid
`$b4 = MakeBuf 0x3B ('getManifestURL(){' + ('a'*357) + '}')
`$b4[`$p.PatchOffset + 50] = 0x00
`$r4 = (Test-TargetMethodStructure -Buffer `$b4 -Profile `$p).Valid
Write-Output (@(`$r1,`$r2,`$r3,`$r4) -join '|')
"@
    $structUnitRes = (& powershell -NoProfile -ExecutionPolicy Bypass -Command $structUnitCmd | Select-Object -Last 1).Trim()
    Assert-Test "Test-TargetMethodStructure rejects missing ';', wrong method, unbalanced braces, and NUL byte" ($structUnitRes -eq "False|False|False|False")

    # 8I. RazerRepairEngine non-JSON GUI invocation propagates exit code & logs actionable error message
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $guiEngineOut = (& powershell -NoProfile -ExecutionPolicy Bypass -File $engineModule -Action Rollback `
        -ProgramFilesRoot $sbProgFiles -TargetRoot $sbAppData -BackupDir $sbEmptyBak -FallbackBackupDir (Join-Path $SandboxRoot "empty_fb") -LogDir $sbLogs 2>&1 | Out-String)
    $guiEngineEc = $LASTEXITCODE
    $ErrorActionPreference = $prevEap
    Assert-Test "RazerRepairEngine non-JSON Rollback propagates ExitCode 4 and logs actionable message" (($guiEngineEc -eq 4) -and ($guiEngineOut -match "BACKUP_NOT_FOUND"))

    # -------------------------------------------------------------
    # SUITE 9: FULL STOCK COMPONENT, BACKUP FAILOVER & METADATA LIFECYCLE
    # -------------------------------------------------------------
    Write-Host "`n=== Suite 9: Stock Component, Backup Failover & Recovery Lifecycle ===" -ForegroundColor Magenta

    if ($StockComponentPath -and (Test-Path -LiteralPath $StockComponentPath)) {
        Copy-Item -LiteralPath $StockComponentPath -Destination $sbTargetFile -Force

        # 9A. Recognized stock component (Status + ReadOnly Status + Disable ReadOnly LOCKED)
        $stStock = Invoke-UpProt -Action Status -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        Assert-Test "Recognized stock component reports UNPROTECTED (ExitCode 0)" (($stStock.Obj.Status -eq "UNPROTECTED") -and ($stStock.ExitCode -eq 0))

        (Get-Item -LiteralPath $sbTargetFile).Attributes = "ReadOnly"
        try {
            $stRoStock = Invoke-UpProt -Action Status -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
            $disRoStock = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
            Assert-Test "Read-only stock component Status returns UNPROTECTED (not LOCKED, IsReadOnly=True)" (($stRoStock.Obj.Status -eq "UNPROTECTED") -and ($stRoStock.ExitCode -eq 0) -and ($stRoStock.Obj.IsReadable -eq $true) -and ($stRoStock.Obj.IsReadOnly -eq $true) -and ($stRoStock.Obj.WriteAccessLikely -eq $false))
            Assert-Test "Disable on read-only stock target reports Action=Disable, Status=LOCKED, ExitCode 5" (($disRoStock.Obj.Action -eq "Disable") -and ($disRoStock.Obj.Status -eq "LOCKED") -and ($disRoStock.Obj.Success -eq $false) -and ($disRoStock.ExitCode -eq 5))
        } finally {
            (Get-Item -LiteralPath $sbTargetFile).Attributes = "Normal"
        }

        # 9B. Full Repair + Dynamic Master Backup + Idempotency + Enable + Rollback
        $upRepairOut = & powershell -NoProfile -ExecutionPolicy Bypass -File $engineModule -Action Repair -TestMode -Json `
            -ProgramFilesRoot $sbProgFiles -TargetRoot $sbAppData -BackupDir $sbUpBak -FallbackBackupDir $sbFallbackBak -LogDir $sbLogs `
            -SkipAudio -SkipAutostart | ConvertFrom-Json
        Assert-Test "Repair enables update protection dynamically (REPAIRED_SUCCESSFULLY)" ($upRepairOut.UpdateProtectionStatus -eq "REPAIRED_SUCCESSFULLY")
        Assert-Test "Dynamic master backup (.bak & .json) created & validated" ((Test-Path -LiteralPath (Join-Path $sbUpBak "f9ba752e57509440_0_original.bak")) -and (Test-Path -LiteralPath (Join-Path $sbUpBak "f9ba752e57509440_0_original.json")))

        $origBytesAll = [System.IO.File]::ReadAllBytes($StockComponentPath)
        $patchedBytesAll = [System.IO.File]::ReadAllBytes($sbTargetFile)
        $newHash = ([System.BitConverter]::ToString($sha.ComputeHash($patchedBytesAll)) -replace '-').ToUpperInvariant()
        Assert-Test "Patched target matches BAEC56FF..." ($newHash -eq "BAEC56FF1C27CE9C5CBF7643DCEE5B562913BA393D1B656AA33343B732BFB98D")

        # Verify every byte outside [532173..532547] is 100% unchanged
        $outsideIdentical = ($origBytesAll.Length -eq $patchedBytesAll.Length)
        if ($outsideIdentical) {
            for ($i = 0; $i -lt 532173; $i++) { if ($origBytesAll[$i] -ne $patchedBytesAll[$i]) { $outsideIdentical = $false; break } }
        }
        if ($outsideIdentical) {
            for ($i = 532548; $i -lt $origBytesAll.Length; $i++) { if ($origBytesAll[$i] -ne $patchedBytesAll[$i]) { $outsideIdentical = $false; break } }
        }
        Assert-Test "All 581,499 unrelated bytes outside target method remain byte-for-byte identical" $outsideIdentical

        # Verify existing valid master backup is never overwritten on subsequent Disable
        $masterBakFile = Join-Path $sbUpBak "f9ba752e57509440_0_original.bak"
        $masterTsBefore = (Get-Item -LiteralPath $masterBakFile).LastWriteTimeUtc

        $idempDis = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        Assert-Test "Repeated Disable is idempotent (PROTECTED, ExitCode 0)" (($idempDis.Obj.Status -eq "PROTECTED") -and ($idempDis.ExitCode -eq 0))

        $enOut = Invoke-UpProt -Action Enable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        $enHash = ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($sbTargetFile))) -replace '-').ToUpperInvariant()
        Assert-Test "Enable restores stock component (43FA8B49..., ExitCode 0)" (($enOut.Obj.Success -eq $true) -and ($enOut.ExitCode -eq 0) -and ($enHash -eq "43FA8B49A3A3F38BEEB9B3EADC812E5398C2E91626F3ECCFB7F8321CD13BA9DF"))

        Start-Sleep -Milliseconds 1100
        $null = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        $masterTsAfter = (Get-Item -LiteralPath $masterBakFile).LastWriteTimeUtc
        Assert-Test "Existing valid master backup is preserved untouched (LastWriteTimeUtc unchanged)" ($masterTsBefore -eq $masterTsAfter)
        $null = Invoke-UpProt -Action Enable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak

        # Corrupt target -> Rollback recovers stock
        [System.IO.File]::WriteAllBytes($sbTargetFile, ([byte[]](1..150)))
        $rbOut = Invoke-UpProt -Action Rollback -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        $rbHash = ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($sbTargetFile))) -replace '-').ToUpperInvariant()
        Assert-Test "Rollback recovers corrupted target to stock (43FA8B49..., ExitCode 0)" (($rbOut.Obj.Success -eq $true) -and ($rbOut.ExitCode -eq 0) -and ($rbHash -eq "43FA8B49A3A3F38BEEB9B3EADC812E5398C2E91626F3ECCFB7F8321CD13BA9DF"))

        # 9C. Invalid & version-mismatched metadata refusal (with valid .bak)
        $metaPath = Join-Path $sbUpBak "f9ba752e57509440_0_original.json"
        $savedMeta = [System.IO.File]::ReadAllText($metaPath)
        [System.IO.File]::WriteAllText($metaPath, "{INVALID_JSON")
        $invMetaRb = Invoke-UpProt -Action Rollback -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        Assert-Test "Corrupt metadata refuses Rollback (INVALID_METADATA, ExitCode 4)" (($invMetaRb.Obj.Success -eq $false) -and ($invMetaRb.Obj.Status -eq "INVALID_METADATA") -and ($invMetaRb.ExitCode -eq 4))

        [System.IO.File]::WriteAllText($metaPath, ($savedMeta -replace '"4\.0\.896"', '"3.9.999"'))
        $verMetaRb = Invoke-UpProt -Action Rollback -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
        Assert-Test "Version-mismatched metadata refuses Rollback (VERSION_MISMATCH, ExitCode 2)" (($verMetaRb.Obj.Success -eq $false) -and ($verMetaRb.Obj.Status -eq "VERSION_MISMATCH") -and ($verMetaRb.ExitCode -eq 2))
        [System.IO.File]::WriteAllText($metaPath, $savedMeta)

        # 9D. Backup Failover & Fail-Closed Tests
        $sbFailPrimary = Join-Path $SandboxRoot "bak_fail_primary"
        $sbGoodFallback = Join-Path $SandboxRoot "bak_good_fallback"
        New-Item -ItemType Directory -Path $sbFailPrimary -Force | Out-Null
        New-Item -ItemType Directory -Path $sbGoodFallback -Force | Out-Null
        Copy-Item -LiteralPath (Join-Path $sbUpBak "f9ba752e57509440_0_original.bak") -Destination $sbFailPrimary -Force

        & icacls $sbFailPrimary /deny "$($env:USERNAME):(W,WD,AD)" | Out-Null
        try {
            # Primary unwritable + Fallback writable -> succeeds using Fallback!
            $fbPass = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbFailPrimary -FallbackDir $sbGoodFallback
            $fbHash = ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($sbTargetFile))) -replace '-').ToUpperInvariant()
            Assert-Test "Fallback backup succeeds when primary is unwritable (ActiveBackupDir = fallback)" (($fbPass.ExitCode -eq 0) -and ($fbPass.Obj.Status -eq "PROTECTED") -and ($fbPass.Obj.ActiveBackupDir -eq $sbGoodFallback) -and ($fbHash -eq "BAEC56FF1C27CE9C5CBF7643DCEE5B562913BA393D1B656AA33343B732BFB98D"))

            # Restore target to stock before fail-closed test
            $null = Invoke-UpProt -Action Enable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbFailPrimary -FallbackDir $sbGoodFallback

            # Both Primary & Fallback unwritable (even with existing valid master .bak) -> MUST fail closed!
            & icacls $sbGoodFallback /deny "$($env:USERNAME):(W,WD,AD)" | Out-Null
            try {
                $bothFail = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbFailPrimary -FallbackDir $sbGoodFallback
                $afterFailHash = ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($sbTargetFile))) -replace '-').ToUpperInvariant()
                Assert-Test "Primary + Fallback both unwritable fails closed without modifying target (BACKUP_FAILED, ExitCode 4)" (($bothFail.Obj.Success -eq $false) -and ($bothFail.ExitCode -eq 4) -and ($bothFail.Obj.Status -eq "BACKUP_FAILED") -and ($afterFailHash -eq "43FA8B49A3A3F38BEEB9B3EADC812E5398C2E91626F3ECCFB7F8321CD13BA9DF"))
            } finally {
                & icacls $sbGoodFallback /remove:d $env:USERNAME | Out-Null
            }
        } finally {
            & icacls $sbFailPrimary /remove:d $env:USERNAME | Out-Null
        }

        # 9E. Metadata write failure fails closed without patching target
        $sbMetaFailDir = Join-Path $SandboxRoot "bak_meta_fail"
        New-Item -ItemType Directory -Path (Join-Path $sbMetaFailDir "f9ba752e57509440_0_original.json") -Force | Out-Null
        $blockingFbPath = Join-Path $SandboxRoot "blocking_fb_file"
        [System.IO.File]::WriteAllText($blockingFbPath, "file")
        $metaFailOut = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbMetaFailDir -FallbackDir (Join-Path $blockingFbPath "sub")
        $afterMetaFailHash = ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($sbTargetFile))) -replace '-').ToUpperInvariant()
        Assert-Test "Metadata write failure fails closed and preserves stock target (ExitCode 4)" (($metaFailOut.Obj.Success -eq $false) -and ($metaFailOut.ExitCode -eq 4) -and ($afterMetaFailHash -eq "43FA8B49A3A3F38BEEB9B3EADC812E5398C2E91626F3ECCFB7F8321CD13BA9DF"))

        # 9F. Atomic replacement failure (Deny CreateFile/Write on target bucket dir) returns LOCKED (ExitCode 5) & preserves stock target
        & icacls $sbBucketA /deny "$($env:USERNAME):(W,WD,AD)" | Out-Null
        try {
            $atomicFailOut = Invoke-UpProt -Action Disable -TargetRoot $sbAppData -PFRoot $sbProgFiles -BakDir $sbUpBak -FallbackDir $sbFallbackBak
            $afterAtomicFailHash = ([System.BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($sbTargetFile))) -replace '-').ToUpperInvariant()
            Assert-Test "Atomic replacement failure reports Action=Disable, Status=LOCKED, ExitCode 5 & leaves target unchanged" (($atomicFailOut.Obj.Action -eq "Disable") -and ($atomicFailOut.Obj.Status -eq "LOCKED") -and ($atomicFailOut.Obj.Success -eq $false) -and ($atomicFailOut.ExitCode -eq 5) -and ($afterAtomicFailHash -eq "43FA8B49A3A3F38BEEB9B3EADC812E5398C2E91626F3ECCFB7F8321CD13BA9DF"))
        } finally {
            & icacls $sbBucketA /remove:d $env:USERNAME | Out-Null
        }
    } else {
        Skip-Test "Suite 9 (Stock Component Roundtrip, ReadOnly Stock, Failover & Metadata Write Failure)" "Stock Razer component omitted; supply -StockComponentPath to execute"
    }

    # =========================================================
    # SUITE 10: PHASE 9 PACKAGING, BUILD & FAIL-CLOSED CONTRACTS
    # =========================================================
    Write-Host "`n=== Suite 10: Packaging, Build & Fail-Closed Contracts ===" -ForegroundColor Yellow

    $p9EngineScript = Join-Path $ReleaseDir "modules\RazerRepairEngine.ps1"
    $helpOut = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p9EngineScript -Action Help 2>&1 | Out-String
    $helpEc = $LASTEXITCODE
    Assert-Test "RazerRepairEngine.ps1 -Action Help exits 0 with public-edition usage" (($helpEc -eq 0) -and ($helpOut -match "Audio APO") -and ($helpOut -match "Update Protection") -and ($helpOut -notmatch "GMS3"))

    $engSrcText = [System.IO.File]::ReadAllText($p9EngineScript)
    Assert-Test "Audio stage verifies reg.exe export backup fail-closed before modifying registry" (($engSrcText -match '\$bakValid\s*=') -and ($engSrcText -match 'Aborting audio modification fail-closed'))
    Assert-Test "Audio stage guards null Properties Disable_SysFx value" ($engSrcText -match '\(\$null -ne \$epItem\.DisableSysFxProps\)')

    # Extract and execute Test-IsRazerAudioEndpoint directly in memory (zero registry access)
    $fnMatch = [regex]::Match($engSrcText, '(?s)function Test-IsRazerAudioEndpoint \{.*?\n\}')
    $epMatchOk = $false
    if ($fnMatch.Success) {
        Invoke-Expression $fnMatch.Value
        $m1 = Test-IsRazerAudioEndpoint -FriendlyName "Speakers" -DeviceDesc "Razer BlackShark V2 Pro" -FullName ""
        $m2 = Test-IsRazerAudioEndpoint -FriendlyName "THX Spatial" -DeviceDesc "THX Spatial" -FullName ""
        $m3 = Test-IsRazerAudioEndpoint -FriendlyName "Headphones" -DeviceDesc "USB Audio Device" -FullName "Headphones (Razer Kraken V3)"
        $m4 = Test-IsRazerAudioEndpoint -FriendlyName "Speakers" -DeviceDesc "Realtek High Definition Audio" -FullName "Speakers (Realtek High Definition Audio)"
        $epMatchOk = ($m1 -eq $true) -and ($m2 -eq $true) -and ($m3 -eq $true) -and ($m4 -eq $false)
    }
    Assert-Test "Test-IsRazerAudioEndpoint matches BlackShark V2 Pro, THX Spatial, Kraken and rejects Realtek" $epMatchOk
    Assert-Test "Update protection treats UNKNOWN_HASH as non-fatal SKIPPED_UNSUPPORTED_BUILD during Repair" ($engSrcText -match 'SKIPPED_UNSUPPORTED_BUILD')

    $guiSrcText = [System.IO.File]::ReadAllText((Join-Path $ReleaseDir "src\RazerSynapseRepair.cs"))
    Assert-Test "GUI invokes powershell.exe with -NoProfile and handles disconnected audio endpoints" (($guiSrcText -match '-NoProfile -ExecutionPolicy Bypass') -and ($guiSrcText -match 'AudioEndpointFound') -and ($guiSrcText -match 'No active Razer audio endpoint detected'))
    Assert-Test "GUI OpenFolder quotes Explorer path for spaces" ($guiSrcText -match 'Process\.Start\("explorer\.exe", "\\"" \+ path \+ "\\""\)')

    $buildBatText = [System.IO.File]::ReadAllText((Join-Path $ReleaseDir "scripts\build.bat"))
    Assert-Test "build.bat verifies csc.exe existence and clears stale executables before compile" (($buildBatText -match 'csc\.exe compiler not found') -and ($buildBatText -match 'del /f /q bin\\RazerSynapseRepair\.exe') -and ($buildBatText -match 'del /f /q dist\\RazerSynapseRepair\.exe'))

    $runBatText = [System.IO.File]::ReadAllText((Join-Path $ReleaseDir "Run-Repair.bat"))
    Assert-Test "Run-Repair.bat uses -NoProfile and env-safe path elevation" (($runBatText -match 'powershell -NoProfile') -and ($runBatText -match '\$env:EXE_PATH'))

    Assert-Test "Autostart stage preserves user setting without modifying StartupApproved registry" (($engSrcText -match 'PRESERVED_UNCHANGED') -and ($engSrcText -notmatch 'Set-ItemProperty\s+-Path\s+\$saKey'))
    Assert-Test "GUI does not instruct disabling Windows Startup autostart" ($guiSrcText -notmatch 'Needs Disabling')

} finally {
    # Cleanup sandbox in $env:TEMP unless requested to keep
    if (-not $KeepSandbox) {
        if (Test-Path -LiteralPath $SandboxRoot) {
            Get-ChildItem -LiteralPath $SandboxRoot -Recurse -Force -ErrorAction SilentlyContinue | ForEach-Object {
                try { $_.Attributes = "Normal" } catch {}
            }
            Remove-Item -LiteralPath $SandboxRoot -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Write-Host "`n============================================================" -ForegroundColor Cyan
Write-Host "  TEST SUITE COMPLETED: $PassCount PASSED / $FailCount FAILED / $SkipCount SKIPPED ($TotalTests TOTAL)" -ForegroundColor $(if ($FailCount -eq 0) { "Green" } else { "Red" })
Write-Host "============================================================" -ForegroundColor Cyan

if ($FailCount -gt 0) {
    exit 1
} else {
    exit 0
}
