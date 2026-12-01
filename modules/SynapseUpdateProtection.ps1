<#
.SYNOPSIS
    Synapse 4 Hardened Automatic Update Protection Engine.
.DESCRIPTION
    Provides reliable, idempotent, version-aware, and cryptographically verified
    control over Razer Synapse 4 automatic Engine updates.
    Supported operations: Status, Disable, Enable, Rollback.
.PARAMETER Action
    Status   - Query current protection state, engine version, and component hashes (strictly read-only).
    Disable  - Prevent automatic Synapse Engine updates (structural validation + exact-length neutralization).
    Enable   - Restore normal automatic Synapse Engine updates from verified master backup.
    Rollback - Restore the original stock component from verified master backup.
.PARAMETER Json
    Outputs structured JSON payload for integration into the Razer Repair Installer.
.PARAMETER TargetRoot
    Overrides the local RazerAppEngine directory (for testing or non-standard profiles).
.PARAMETER ProgramFilesRoot
    Overrides the Program Files RazerAppEngine directory (for testing version resolution).
.PARAMETER BackupDir
    Overrides the primary backups directory.
.PARAMETER FallbackBackupDir
    Overrides the fallback backups directory (defaults to %ProgramData%\Razer\SynapseRepair\backups).
.OUTPUTS
    Exit Codes:
      0 = Success / Already in desired state (Idempotent)
      1 = General / Unexpected failure
      2 = Unsupported Synapse Engine version / Version mismatch
      3 = Hash mismatch / Ambiguous component / Unexpected structure
      4 = Missing target component or backup/metadata failure (fail-closed)
      5 = File locked, unreadable, or access denied
#>
[CmdletBinding()]
param (
    [Parameter(Position = 0)]
    [ValidateSet("Status", "Disable", "Enable", "Rollback", "Help")]
    [string]$Action = "Status",

    [switch]$Json,

    [string]$TargetRoot = "$env:LOCALAPPDATA\Razer\RazerAppEngine",
    [string]$ProgramFilesRoot = (Join-Path $env:ProgramFiles "Razer\RazerAppEngine"),
    [string]$BackupDir = $null,
    [string]$FallbackBackupDir = (Join-Path $env:ProgramData "Razer\SynapseRepair\backups")
)

$ErrorActionPreference = "Stop"
$DefaultProgramFilesRoot = Join-Path $env:ProgramFiles "Razer\RazerAppEngine"

# Resolve default primary backup directory dynamically if not explicitly specified
if (-not $BackupDir) {
    $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
    $parentDir = Split-Path -Parent $scriptDir
    $candidateBak = Join-Path $parentDir "backups"
    if (Test-Path -LiteralPath $candidateBak) {
        $BackupDir = $candidateBak
    } else {
        $BackupDir = Join-Path $scriptDir "backups"
    }
}

# Strict Version Compatibility Database (Pinned - no heuristic matching)
$SupportedVersions = @{
    "4.0.896" = @{
        Version               = "4.0.896"
        CacheOriginDir        = "3842aea8f625086ac73d0f8e1c00277da03b0e65"
        ComponentFileName     = "f9ba752e57509440_0"
        TargetURL             = "https://apps.razer.com/background-manager/assets/index-42d42381.js"
        ExpectedLength        = 581874
        OriginalSha256        = "43FA8B49A3A3F38BEEB9B3EADC812E5398C2E91626F3ECCFB7F8321CD13BA9DF"
        ProtectedSha256       = "BAEC56FF1C27CE9C5CBF7643DCEE5B562913BA393D1B656AA33343B732BFB98D"
        PatchOffset           = 532173
        PatchLength           = 375
        TargetMethodName      = "getManifestURL"
        ExpectedSliceSha256   = "4569183589BEAE829F09CA9C70776C7BB685A8AA49D78009BC22F49A539E8764"
        ProtectedReplacement  = 'getManifestURL(){return""}'.PadRight(375, [char]' ')
    }
}

$VersionAliases = @{
    "4.0.896.29" = "4.0.896"
    "4.0.896"    = "4.0.896"
}

$MasterBackupFileName = "f9ba752e57509440_0_original.bak"
$MasterMetaFileName   = "f9ba752e57509440_0_original.json"

function Compute-BytesSha256 {
    param ([byte[]]$Bytes)
    if ($null -eq $Bytes) { return $null }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $hashBytes = $sha.ComputeHash($Bytes)
        return ([System.BitConverter]::ToString($hashBytes)).Replace("-", "").ToUpperInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Compute-Sha256 {
    param ([string]$FilePath)
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return $null }
    try {
        $sha = [System.Security.Cryptography.SHA256]::Create()
        $stream = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $hashBytes = $sha.ComputeHash($stream)
            return ([System.BitConverter]::ToString($hashBytes)).Replace("-", "").ToUpperInvariant()
        } finally {
            $stream.Close()
            $stream.Dispose()
            $sha.Dispose()
        }
    } catch {
        return $null
    }
}

function Get-EngineVersion {
    param (
        [string]$PFRoot,
        [string]$DefaultPFRoot = $DefaultProgramFilesRoot
    )

    if (Test-Path -LiteralPath $PFRoot -PathType Container) {
        $appDirs = Get-ChildItem -LiteralPath $PFRoot -Directory -Filter "app-*" -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending
        foreach ($d in $appDirs) {
            $rawVer = $d.Name -replace '^app-', ''
            $exePath = Join-Path $d.FullName "RazerAppEngine.exe"
            if (Test-Path -LiteralPath $exePath -PathType Leaf) {
                $vi = (Get-Item -LiteralPath $exePath).VersionInfo
                if ($vi.ProductVersion) {
                    $norm = $vi.ProductVersion.Trim()
                    if ($VersionAliases.ContainsKey($norm)) { return $VersionAliases[$norm] }
                    return $norm
                }
            }
            if ($VersionAliases.ContainsKey($rawVer)) { return $VersionAliases[$rawVer] }
            return $rawVer
        }
        if ($PFRoot -ne $DefaultPFRoot) {
            return "UNKNOWN"
        }
    }

    if ($PFRoot -ne $DefaultPFRoot) {
        return "UNKNOWN"
    }

    $regPaths = @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Razer Synapse",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\Razer Synapse"
    )
    foreach ($rp in $regPaths) {
        if (Test-Path -LiteralPath $rp) {
            $dv = (Get-ItemProperty -LiteralPath $rp -Name "DisplayVersion" -ErrorAction SilentlyContinue).DisplayVersion
            if ($dv) {
                $norm = $dv.Trim()
                if ($VersionAliases.ContainsKey($norm)) { return $VersionAliases[$norm] }
                return $norm
            }
        }
    }

    return "UNKNOWN"
}

function Resolve-SynapseTargetComponent {
    <#
    .SYNOPSIS
        Dynamically discovers the target CacheStorage component without hardcoding a profile bucket UUID.
        Rejects zero matches and rejects multiple/ambiguous candidates.
    #>
    param (
        [string]$RootPath,
        [hashtable]$Profile
    )

    $cacheOriginPath = Join-Path $RootPath ("User Data\Default\Service Worker\CacheStorage\" + $Profile.CacheOriginDir)
    $result = [PSCustomObject]@{
        ResolutionStatus      = "NOT_FOUND"
        OriginDir             = $cacheOriginPath
        TargetFile            = $null
        RelativeComponentPath = $null
        Candidates            = @()
        Message               = ""
    }

    if (-not (Test-Path -LiteralPath $cacheOriginPath -PathType Container)) {
        $result.Message = "CacheStorage origin directory does not exist: $cacheOriginPath"
        return $result
    }

    $originCanonical = [System.IO.Path]::GetFullPath($cacheOriginPath).TrimEnd('\') + '\'
    $foundCandidates = New-Object System.Collections.Generic.List[string]

    $bucketDirs = Get-ChildItem -LiteralPath $cacheOriginPath -Directory -ErrorAction SilentlyContinue | Sort-Object Name
    foreach ($bucket in $bucketDirs) {
        $candidate = Join-Path $bucket.FullName $Profile.ComponentFileName
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            $candFull = [System.IO.Path]::GetFullPath($candidate)
            if ($candFull.StartsWith($originCanonical, [System.StringComparison]::OrdinalIgnoreCase)) {
                $foundCandidates.Add($candFull)
            }
        }
    }

    if ($foundCandidates.Count -eq 0) {
        $result.ResolutionStatus = "NOT_FOUND"
        $result.Message = "Target component '$($Profile.ComponentFileName)' was not found in any bucket under: $cacheOriginPath"
        return $result
    }

    if ($foundCandidates.Count -gt 1) {
        $result.ResolutionStatus = "AMBIGUOUS"
        $result.Candidates = @($foundCandidates.ToArray())
        $result.Message = "Ambiguous component discovery: found $($foundCandidates.Count) candidates for '$($Profile.ComponentFileName)' under $cacheOriginPath. Refusing to guess."
        return $result
    }

    $resolved = $foundCandidates[0]
    $rootCanonical = [System.IO.Path]::GetFullPath($RootPath).TrimEnd('\') + '\'
    $relPath = if ($resolved.StartsWith($rootCanonical, [System.StringComparison]::OrdinalIgnoreCase)) {
        $resolved.Substring($rootCanonical.Length)
    } else {
        $Profile.ComponentFileName
    }

    $result.ResolutionStatus = "FOUND"
    $result.TargetFile = $resolved
    $result.RelativeComponentPath = $relPath
    $result.Candidates = @($resolved)
    $result.Message = "Resolved single target component at: $resolved"
    return $result
}

function Test-TargetMethodStructure {
    <#
    .SYNOPSIS
        Independently verifies target file length, statement boundary, method signature,
        balanced JS brace structure, printable ASCII invariants, and slice SHA-256 digest
        without embedding proprietary vendor JavaScript code.
    #>
    param (
        [byte[]]$Buffer,
        [hashtable]$Profile
    )

    if ($null -eq $Buffer -or $Buffer.Length -ne $Profile.ExpectedLength) {
        return [PSCustomObject]@{ Valid = $false; Reason = "Buffer length mismatch." }
    }

    $offset = $Profile.PatchOffset
    $len    = $Profile.PatchLength
    if ($offset -le 0 -or ($offset + $len) -gt $Buffer.Length) {
        return [PSCustomObject]@{ Valid = $false; Reason = "Patch bounds out of range." }
    }

    # Preceding byte must terminate the prior JS class method/statement cleanly with ';'
    if ($Buffer[$offset - 1] -ne 0x3B) {
        return [PSCustomObject]@{ Valid = $false; Reason = "Unexpected delimiter byte before method offset $offset." }
    }

    $slice = New-Object byte[] $len
    [System.Buffer]::BlockCopy($Buffer, $offset, $slice, 0, $len)

    # All bytes inside target slice must be printable ASCII (0x20..0x7E)
    for ($i = 0; $i -lt $len; $i++) {
        if ($slice[$i] -lt 32 -or $slice[$i] -gt 126) {
            return [PSCustomObject]@{ Valid = $false; Reason = "Non-printable or control byte detected inside target slice at index $i." }
        }
    }

    # Verify method declaration prefix independently
    $expectedHeader = "$($Profile.TargetMethodName)(){"
    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($expectedHeader)
    if ($len -lt $headerBytes.Length) {
        return [PSCustomObject]@{ Valid = $false; Reason = "Slice shorter than method signature." }
    }
    for ($i = 0; $i -lt $headerBytes.Length; $i++) {
        if ($slice[$i] -ne $headerBytes[$i]) {
            return [PSCustomObject]@{ Valid = $false; Reason = "Method signature '$expectedHeader' not found at offset $offset." }
        }
    }

    # Structural JS brace balance scan respecting quoted string literals and backslash escapes
    $depth = 0
    $inString = $false
    $quoteByte = 0
    $firstZeroIdx = -1
    $braceStart = $headerBytes.Length - 1 # Opening '{' of method body

    for ($i = $braceStart; $i -lt $len; $i++) {
        $b = $slice[$i]
        if (-not $inString) {
            if ($b -eq 0x22 -or $b -eq 0x27) {
                $inString = $true
                $quoteByte = $b
            } elseif ($b -eq 0x7B) { # '{'
                $depth++
            } elseif ($b -eq 0x7D) { # '}'
                $depth--
                if ($depth -lt 0) {
                    return [PSCustomObject]@{ Valid = $false; Reason = "Negative brace depth encountered inside slice." }
                }
                if ($depth -eq 0 -and $firstZeroIdx -eq -1) {
                    $firstZeroIdx = $i
                }
            }
        } else {
            if ($b -eq $quoteByte) {
                $bsCount = 0
                $k = $i - 1
                while ($k -ge 0 -and $slice[$k] -eq 0x5C) {
                    $bsCount++
                    $k--
                }
                if (($bsCount % 2) -eq 0) {
                    $inString = $false
                }
            }
        }
    }

    if ($inString -or $depth -ne 0 -or $firstZeroIdx -ne ($len - 1)) {
        return [PSCustomObject]@{ Valid = $false; Reason = "Method body brace structure did not close cleanly at expected boundary." }
    }

    # Verify exact cryptographic digest of the target slice
    $sliceSha = Compute-BytesSha256 -Bytes $slice
    if ($sliceSha -ne $Profile.ExpectedSliceSha256) {
        return [PSCustomObject]@{ Valid = $false; Reason = "Target slice SHA-256 ($sliceSha) does not match expected slice digest." }
    }

    return [PSCustomObject]@{ Valid = $true; Reason = "Structural and slice-digest verification passed." }
}

function Test-FileWriteAccess {
    param ([string]$FilePath)
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return $true }
    try {
        $fi = Get-Item -LiteralPath $FilePath
        if (($fi.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
            return $false
        }
        $fs = [System.IO.File]::Open($FilePath, [System.IO.FileMode]::Open, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
        $fs.Close()
        $fs.Dispose()
        return $true
    } catch {
        return $false
    }
}

function Test-FileWriteAccessLikely {
    <#
    .SYNOPSIS
        Non-destructive, strictly read-only heuristic to determine whether the current identity
        appears to have write permission without opening for write or creating any files.
        Returns $true (likely writable), $false (read-only or denied), or $null (unknown).
    #>
    param ([string]$FilePath)
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { return $null }
    try {
        $fi = Get-Item -LiteralPath $FilePath -ErrorAction Stop
        if (($fi.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0) {
            return $false
        }

        $acl = Get-Acl -LiteralPath $FilePath -ErrorAction Stop
        $rules = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]))
        if ($rules.Count -eq 0) {
            return $null
        }

        $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
        $sids = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        if ($identity.User) { [void]$sids.Add($identity.User.Value) }
        foreach ($grp in $identity.Groups) { [void]$sids.Add($grp.Value) }

        $writeMask = [int]([System.Security.AccessControl.FileSystemRights]::WriteData `
            -bor [System.Security.AccessControl.FileSystemRights]::AppendData `
            -bor [System.Security.AccessControl.FileSystemRights]::Modify `
            -bor [System.Security.AccessControl.FileSystemRights]::FullControl)

        $hasAllow = $false
        $hasDeny  = $false

        foreach ($rule in $rules) {
            if ($sids.Contains($rule.IdentityReference.Value)) {
                $rightsInt = [int]$rule.FileSystemRights
                if (($rightsInt -band $writeMask) -ne 0) {
                    if ($rule.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Deny) {
                        $hasDeny = $true
                    } elseif ($rule.AccessControlType -eq [System.Security.AccessControl.AccessControlType]::Allow) {
                        $hasAllow = $true
                    }
                }
            }
        }

        if ($hasDeny) { return $false }
        if ($hasAllow) { return $true }
        return $null
    } catch {
        return $null
    }
}

function Test-MasterMetadata {
    param (
        [string]$MetaPath,
        [string]$ExpectedEngineVersion,
        [string]$ExpectedOriginalSha256,
        [int64]$ExpectedLength
    )

    if (-not (Test-Path -LiteralPath $MetaPath -PathType Leaf)) {
        return [PSCustomObject]@{ Exists = $false; Valid = $true; Status = "NOT_PRESENT"; ExitCode = 0; Message = "Metadata file absent." }
    }

    try {
        $raw = [System.IO.File]::ReadAllText($MetaPath, [System.Text.Encoding]::UTF8)
        if ([string]::IsNullOrWhiteSpace($raw)) {
            return [PSCustomObject]@{ Exists = $true; Valid = $false; Status = "INVALID_METADATA"; ExitCode = 4; Message = "Master backup metadata file is empty: $MetaPath" }
        }
        $meta = $raw | ConvertFrom-Json
        if (-not $meta -or [string]::IsNullOrWhiteSpace($meta.EngineVersion) -or [string]::IsNullOrWhiteSpace($meta.OriginalSha256) -or [string]::IsNullOrWhiteSpace($meta.ComponentRelativePath) -or ($null -eq $meta.ExpectedLength)) {
            return [PSCustomObject]@{ Exists = $true; Valid = $false; Status = "INVALID_METADATA"; ExitCode = 4; Message = "Master backup metadata is missing required fields: $MetaPath" }
        }
        if ($meta.EngineVersion -ne $ExpectedEngineVersion) {
            return [PSCustomObject]@{ Exists = $true; Valid = $false; Status = "VERSION_MISMATCH"; ExitCode = 2; Message = "Safety Stop: Master backup metadata indicates Engine version '$($meta.EngineVersion)', which differs from installed version '$ExpectedEngineVersion'." }
        }
        if ($meta.OriginalSha256 -ne $ExpectedOriginalSha256 -or ([int64]$meta.ExpectedLength) -ne $ExpectedLength) {
            return [PSCustomObject]@{ Exists = $true; Valid = $false; Status = "INVALID_METADATA"; ExitCode = 4; Message = "Safety Stop: Master backup metadata digest or expected length does not match pinned profile: $MetaPath" }
        }
        return [PSCustomObject]@{ Exists = $true; Valid = $true; Status = "VALID"; ExitCode = 0; Message = "Metadata validated." }
    } catch {
        return [PSCustomObject]@{ Exists = $true; Valid = $false; Status = "INVALID_METADATA"; ExitCode = 4; Message = "Safety Stop: Master backup metadata is unreadable or malformed JSON ($($_.Exception.Message)): $MetaPath" }
    }
}

function Find-ExistingMasterBackup {
    param (
        [string]$PrimaryDir,
        [string]$FallbackDir
    )

    $searchDirs = New-Object System.Collections.Generic.List[string]
    if ($PrimaryDir) { $searchDirs.Add($PrimaryDir) }
    if ($FallbackDir -and ($FallbackDir -ne $PrimaryDir)) { $searchDirs.Add($FallbackDir) }

    foreach ($dir in $searchDirs) {
        $bak  = Join-Path $dir $MasterBackupFileName
        $meta = Join-Path $dir $MasterMetaFileName
        if (Test-Path -LiteralPath $bak -PathType Leaf) {
            return [PSCustomObject]@{
                Exists   = $true
                Dir      = $dir
                BakPath  = $bak
                MetaPath = $meta
            }
        }
    }

    # Also surface any orphan metadata file in primary dir for strict validation
    $primaryMeta = Join-Path $PrimaryDir $MasterMetaFileName
    if (Test-Path -LiteralPath $primaryMeta -PathType Leaf) {
        return [PSCustomObject]@{
            Exists   = $false
            Dir      = $PrimaryDir
            BakPath  = (Join-Path $PrimaryDir $MasterBackupFileName)
            MetaPath = $primaryMeta
        }
    }

    return [PSCustomObject]@{
        Exists   = $false
        Dir      = $null
        BakPath  = (Join-Path $PrimaryDir $MasterBackupFileName)
        MetaPath = $primaryMeta
    }
}

function Test-BackupDirWritable {
    param ([string]$DirPath)
    if ([string]::IsNullOrWhiteSpace($DirPath)) { return $false }
    $probePath = $null
    try {
        if (-not (Test-Path -LiteralPath $DirPath -PathType Container)) {
            $null = New-Item -ItemType Directory -Path $DirPath -Force
        }
        $probePath = Join-Path $DirPath (".write_probe_" + $PID + "_" + [System.Guid]::NewGuid().ToString("N") + ".tmp")
        [System.IO.File]::WriteAllText($probePath, "probe", [System.Text.Encoding]::ASCII)
        $readBack = [System.IO.File]::ReadAllText($probePath, [System.Text.Encoding]::ASCII)
        if ($readBack -ne "probe") { return $false }
        Remove-Item -LiteralPath $probePath -Force
        $probePath = $null
        return $true
    } catch {
        if ($probePath -and (Test-Path -LiteralPath $probePath)) {
            Remove-Item -LiteralPath $probePath -Force -ErrorAction SilentlyContinue
        }
        return $false
    }
}

function Resolve-WritableBackupDir {
    param (
        [string]$PrimaryDir,
        [string]$FallbackDir
    )
    if (Test-BackupDirWritable -DirPath $PrimaryDir) {
        return $PrimaryDir
    }
    if ($FallbackDir -and ($FallbackDir -ne $PrimaryDir) -and (Test-BackupDirWritable -DirPath $FallbackDir)) {
        return $FallbackDir
    }
    return $null
}

function Write-VerifiedBackupFile {
    param (
        [string]$SourcePath,
        [string]$DestinationPath,
        [string]$ExpectedSha256 = $null
    )

    $srcHash = Compute-Sha256 -FilePath $SourcePath
    if (-not $srcHash) {
        throw "Source file could not be read or hashed for backup: $SourcePath"
    }
    $targetHash = if ($ExpectedSha256) { $ExpectedSha256 } else { $srcHash }
    if ($srcHash -ne $targetHash) {
        throw "Source file hash ($srcHash) does not match expected backup hash ($targetHash)."
    }

    $tempPath = "$DestinationPath.tmp.$PID"
    $swapPath = "$DestinationPath.swap.$PID"
    try {
        [System.IO.File]::Copy($SourcePath, $tempPath, $true)
        $tempHash = Compute-Sha256 -FilePath $tempPath
        if ($tempHash -ne $targetHash) {
            throw "Backup verification failed after write (Expected: $targetHash, Actual: $tempHash)."
        }

        if (Test-Path -LiteralPath $DestinationPath -PathType Leaf) {
            [System.IO.File]::Replace($tempPath, $DestinationPath, $swapPath)
            if (Test-Path -LiteralPath $swapPath) { Remove-Item -LiteralPath $swapPath -Force -ErrorAction SilentlyContinue }
        } else {
            [System.IO.File]::Move($tempPath, $DestinationPath)
        }

        $finalHash = Compute-Sha256 -FilePath $DestinationPath
        if ($finalHash -ne $targetHash) {
            throw "Final backup file integrity check failed at: $DestinationPath"
        }
    } catch {
        if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $swapPath) { Remove-Item -LiteralPath $swapPath -Force -ErrorAction SilentlyContinue }
        throw
    }
}

function Write-VerifiedMetadataFile {
    param (
        [System.Collections.IDictionary]$MetaObject,
        [string]$DestinationPath
    )

    $tempPath = "$DestinationPath.tmp.$PID"
    $swapPath = "$DestinationPath.swap.$PID"
    try {
        $jsonStr = $MetaObject | ConvertTo-Json -Depth 4
        [System.IO.File]::WriteAllText($tempPath, $jsonStr, [System.Text.UTF8Encoding]::new($false))
        $readBack = [System.IO.File]::ReadAllText($tempPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        if (-not $readBack -or $readBack.EngineVersion -ne $MetaObject.EngineVersion -or $readBack.OriginalSha256 -ne $MetaObject.OriginalSha256 -or ([int64]$readBack.ExpectedLength) -ne ([int64]$MetaObject.ExpectedLength) -or $readBack.ComponentRelativePath -ne $MetaObject.ComponentRelativePath) {
            throw "Written metadata verification mismatch."
        }

        if (Test-Path -LiteralPath $DestinationPath -PathType Leaf) {
            [System.IO.File]::Replace($tempPath, $DestinationPath, $swapPath)
            if (Test-Path -LiteralPath $swapPath) { Remove-Item -LiteralPath $swapPath -Force -ErrorAction SilentlyContinue }
        } else {
            [System.IO.File]::Move($tempPath, $DestinationPath)
        }
    } catch {
        if (Test-Path -LiteralPath $tempPath) { Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $swapPath) { Remove-Item -LiteralPath $swapPath -Force -ErrorAction SilentlyContinue }
        throw
    }
}

function Invoke-VerifiedBackupWorkflow {
    <#
    .SYNOPSIS
        Fail-closed backup orchestrator supporting primary-to-fallback failover.
        Creates/verifies master backup+metadata when CreateMasterIfMissing is set,
        validates existing master backup+metadata, and writes a verified timestamped pre-op backup.
    #>
    param (
        [string]$TargetFile,
        [string]$TargetRelativePath,
        [hashtable]$Profile,
        [string]$TimestampPrefix,
        [switch]$CreateMasterIfMissing
    )

    $existingMaster = Find-ExistingMasterBackup -PrimaryDir $BackupDir -FallbackDir $FallbackBackupDir
    if ($existingMaster.Exists) {
        $mbHash = Compute-Sha256 -FilePath $existingMaster.BakPath
        if ($mbHash -ne $Profile.OriginalSha256) {
            return [PSCustomObject]@{ Success = $false; Status = "CORRUPT_BACKUP"; ExitCode = 4; Message = "Safety Stop: Master backup hash ($mbHash) does not match expected original hash ($($Profile.OriginalSha256))." }
        }
        $metaCheck = Test-MasterMetadata -MetaPath $existingMaster.MetaPath -ExpectedEngineVersion $Profile.Version -ExpectedOriginalSha256 $Profile.OriginalSha256 -ExpectedLength $Profile.ExpectedLength
        if (-not $metaCheck.Valid) {
            return [PSCustomObject]@{ Success = $false; Status = $metaCheck.Status; ExitCode = $metaCheck.ExitCode; Message = $metaCheck.Message }
        }
    } elseif (-not $CreateMasterIfMissing) {
        return [PSCustomObject]@{ Success = $false; Status = "BACKUP_NOT_FOUND"; ExitCode = 4; Message = "Safety Stop: Master backup file not found in primary ($BackupDir) or fallback ($FallbackBackupDir)." }
    } elseif ($existingMaster.MetaPath -and (Test-Path -LiteralPath $existingMaster.MetaPath -PathType Leaf)) {
        $metaCheck = Test-MasterMetadata -MetaPath $existingMaster.MetaPath -ExpectedEngineVersion $Profile.Version -ExpectedOriginalSha256 $Profile.OriginalSha256 -ExpectedLength $Profile.ExpectedLength
        if (-not $metaCheck.Valid) {
            return [PSCustomObject]@{ Success = $false; Status = $metaCheck.Status; ExitCode = $metaCheck.ExitCode; Message = $metaCheck.Message }
        }
    }

    $candidateDirs = New-Object System.Collections.Generic.List[string]
    if (Test-BackupDirWritable -DirPath $BackupDir) { $candidateDirs.Add($BackupDir) }
    if ($FallbackBackupDir -and ($FallbackBackupDir -ne $BackupDir) -and (Test-BackupDirWritable -DirPath $FallbackBackupDir)) {
        $candidateDirs.Add($FallbackBackupDir)
    }

    if ($candidateDirs.Count -eq 0) {
        return [PSCustomObject]@{
            Success  = $false
            Status   = "BACKUP_FAILED"
            ExitCode = 4
            Message  = "Safety Stop: Neither primary backup directory ($BackupDir) nor fallback ($FallbackBackupDir) is writable. Aborting without modifying target."
        }
    }

    $lastErr = $null
    $ts = Get-Date -Format "yyyyMMdd_HHmmss"

    foreach ($destDir in $candidateDirs) {
        try {
            $resolvedMasterBakPath = if ($existingMaster.Exists) { $existingMaster.BakPath } else { Join-Path $destDir $MasterBackupFileName }
            $resolvedMetaPath      = if ($existingMaster.Exists) { $existingMaster.MetaPath } else { Join-Path $destDir $MasterMetaFileName }

            if (-not $existingMaster.Exists) {
                Write-VerifiedBackupFile -SourcePath $TargetFile -DestinationPath $resolvedMasterBakPath -ExpectedSha256 $Profile.OriginalSha256
            }

            if (-not (Test-Path -LiteralPath $resolvedMetaPath -PathType Leaf)) {
                # Only write metadata if its containing directory is writable (or write companion meta into writable destDir if master lives in read-only dir)
                $metaDestDir = Split-Path -Parent $resolvedMetaPath
                if (-not (Test-BackupDirWritable -DirPath $metaDestDir)) {
                    $resolvedMetaPath = Join-Path $destDir $MasterMetaFileName
                }
                $metaObj = [ordered]@{
                    Version               = $Profile.Version
                    EngineVersion         = $Profile.Version
                    ComponentRelativePath = $TargetRelativePath
                    OriginalSha256        = $Profile.OriginalSha256
                    ExpectedLength        = $Profile.ExpectedLength
                    TargetURL             = $Profile.TargetURL
                    CreatedAt             = (Get-Date -Format "yyyy-MM-ddTHH:mm:sszzz")
                }
                Write-VerifiedMetadataFile -MetaObject $metaObj -DestinationPath $resolvedMetaPath
            }

            $tsBackupPath = Join-Path $destDir ("f9ba752e57509440_0_${TimestampPrefix}_$ts.bak")
            Write-VerifiedBackupFile -SourcePath $TargetFile -DestinationPath $tsBackupPath

            return [PSCustomObject]@{
                Success        = $true
                ActiveDir      = $destDir
                MasterBakPath  = $resolvedMasterBakPath
                MasterMetaPath = $resolvedMetaPath
                TimestampedBak = $tsBackupPath
            }
        } catch {
            $lastErr = $_.Exception.Message
        }
    }

    return [PSCustomObject]@{
        Success  = $false
        Status   = "BACKUP_FAILED"
        ExitCode = 4
        Message  = "Safety Stop: Required backup or metadata creation failed across all writable destinations ($lastErr). Target file left unmodified."
    }
}

function Invoke-AtomicTargetReplacement {
    param (
        [string]$TargetFile,
        [byte[]]$NewBytes,
        [string]$ExpectedPostSha256,
        [int64]$ExpectedPostLength
    )

    $targetDir = [System.IO.Path]::GetDirectoryName($TargetFile)
    $tempFile = Join-Path $targetDir "synapse_stage_$PID.tmp"
    $swapFile = Join-Path $targetDir "synapse_swap_$PID.bak"

    try {
        [System.IO.File]::WriteAllBytes($tempFile, $NewBytes)
        $tempHash = Compute-Sha256 -FilePath $tempFile
        $tempLen  = (Get-Item -LiteralPath $tempFile).Length
        if ($tempHash -ne $ExpectedPostSha256 -or $tempLen -ne $ExpectedPostLength) {
            throw "Verification of staged buffer failed (Hash: $tempHash, Len: $tempLen)."
        }

        [System.IO.File]::Replace($tempFile, $TargetFile, $swapFile)
        if (Test-Path -LiteralPath $swapFile) {
            Remove-Item -LiteralPath $swapFile -Force -ErrorAction SilentlyContinue
        }

        $postHash = Compute-Sha256 -FilePath $TargetFile
        if ($postHash -ne $ExpectedPostSha256) {
            return [PSCustomObject]@{ Success = $false; Status = "UNKNOWN_HASH"; ExitCode = 1; CurrentHash = $postHash; Message = "Post-replacement verification failed! Current hash: $postHash" }
        }

        return [PSCustomObject]@{ Success = $true; ExitCode = 0; CurrentHash = $postHash }
    } catch {
        if (Test-Path -LiteralPath $tempFile) { Remove-Item -LiteralPath $tempFile -Force -ErrorAction SilentlyContinue }
        if (Test-Path -LiteralPath $swapFile) { Remove-Item -LiteralPath $swapFile -Force -ErrorAction SilentlyContinue }
        $innerEx = if ($_.Exception.InnerException) { $_.Exception.InnerException } else { $_.Exception }
        $isLock = ($_.Exception -is [System.IO.IOException] -or $_.Exception -is [System.UnauthorizedAccessException] -or $innerEx -is [System.IO.IOException] -or $innerEx -is [System.UnauthorizedAccessException])
        return [PSCustomObject]@{
            Success     = $false
            Status      = if ($isLock) { "LOCKED" } else { "FAILED" }
            ExitCode    = if ($isLock) { 5 } else { 1 }
            CurrentHash = (Compute-Sha256 -FilePath $TargetFile)
            Message     = "Atomic file replacement failed: $($_.Exception.Message)"
        }
    }
}

function New-ResultObject {
    param ([string]$ActionName = "Status")
    return [PSCustomObject]@{
        Success               = $true
        Action                = $ActionName
        Status                = "UNKNOWN"
        EngineVersion         = "UNKNOWN"
        Supported             = $false
        TargetFile            = $null
        TargetRelativePath    = $null
        Candidates            = @()
        FileExists            = $false
        FileLength            = 0
        IsReadable            = $false
        IsReadOnly            = $false
        WriteAccessLikely     = $false
        CurrentHash           = $null
        ExpectedOriginalHash  = $null
        ExpectedProtectedHash = $null
        BackupExists          = $false
        BackupValid           = $false
        MetadataValid         = $false
        BackupFile            = $null
        ActiveBackupDir       = $null
        Message               = ""
        ExitCode              = 0
    }
}

function Get-ProtectionStatus {
    $result = New-ResultObject -ActionName "Status"
    $engineVer = Get-EngineVersion -PFRoot $ProgramFilesRoot -DefaultPFRoot $DefaultProgramFilesRoot
    $supported = $SupportedVersions.ContainsKey($engineVer)

    $result.EngineVersion = $engineVer
    $result.Supported = $supported

    if (-not $supported) {
        $result.Status = "UNSUPPORTED_VERSION"
        $result.Message = "Installed Synapse Engine version '$engineVer' is not in the supported compatibility database."
        $result.ExitCode = 2
        return $result
    }

    $profile = $SupportedVersions[$engineVer]
    $result.ExpectedOriginalHash = $profile.OriginalSha256
    $result.ExpectedProtectedHash = $profile.ProtectedSha256

    # Check master backup & metadata strictly read-only
    $master = Find-ExistingMasterBackup -PrimaryDir $BackupDir -FallbackDir $FallbackBackupDir
    $result.BackupFile = $master.BakPath
    $result.ActiveBackupDir = $master.Dir
    if ($master.Exists) {
        $result.BackupExists = $true
        $bakHash = Compute-Sha256 -FilePath $master.BakPath
        if ($bakHash -eq $profile.OriginalSha256) {
            $result.BackupValid = $true
        }
        $metaCheck = Test-MasterMetadata -MetaPath $master.MetaPath -ExpectedEngineVersion $engineVer -ExpectedOriginalSha256 $profile.OriginalSha256 -ExpectedLength $profile.ExpectedLength
        $result.MetadataValid = $metaCheck.Valid
    }

    # Dynamic component discovery (strictly read-only)
    $resolved = Resolve-SynapseTargetComponent -RootPath $TargetRoot -Profile $profile
    $result.Candidates = $resolved.Candidates

    if ($resolved.ResolutionStatus -eq "AMBIGUOUS") {
        $result.Success = $false
        $result.Status = "AMBIGUOUS_COMPONENT"
        $result.Message = $resolved.Message
        $result.ExitCode = 3
        return $result
    }

    if ($resolved.ResolutionStatus -eq "NOT_FOUND") {
        $result.Status = "FILE_NOT_FOUND"
        $result.Message = $resolved.Message
        $result.ExitCode = 4
        return $result
    }

    $targetFile = $resolved.TargetFile
    $result.TargetFile = $targetFile
    $result.TargetRelativePath = $resolved.RelativeComponentPath
    $result.FileExists = $true

    try {
        $fi = Get-Item -LiteralPath $targetFile -ErrorAction Stop
        $result.FileLength = $fi.Length
        $result.IsReadOnly = (($fi.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0)
    } catch {
        $result.FileLength = 0
    }

    $result.WriteAccessLikely = Test-FileWriteAccessLikely -FilePath $targetFile

    # Strictly read-only hash computation (never opens with write access)
    $currentHash = Compute-Sha256 -FilePath $targetFile
    if (-not $currentHash) {
        $result.IsReadable = $false
        $result.Success = $false
        $result.Status = "LOCKED"
        $result.Message = "Target component cannot be read (locked by another process or read access denied)."
        $result.ExitCode = 5
        return $result
    }

    $result.IsReadable = $true
    $result.CurrentHash = $currentHash

    $roNote = if ($result.IsReadOnly) {
        " Note: target is readable but has ReadOnly attribute set."
    } elseif ($result.WriteAccessLikely -eq $false) {
        " Note: target is readable but ACL appears to deny write access."
    } elseif ($null -eq $result.WriteAccessLikely) {
        " Note: target is readable; write availability could not be determined without attempting a write."
    } else { "" }

    if ($currentHash -eq $profile.ProtectedSha256) {
        $result.Status = "PROTECTED"
        $result.Message = "Update protection is ACTIVE. Automatic Synapse Engine updates are disabled.$roNote"
        $result.ExitCode = 0
    } elseif ($currentHash -eq $profile.OriginalSha256) {
        $result.Status = "UNPROTECTED"
        $result.Message = "Update protection is DISABLED. Standard Razer automatic updates are active.$roNote"
        $result.ExitCode = 0
    } else {
        $result.Status = "UNKNOWN_HASH"
        $result.Message = "Target component hash ($currentHash) does not match expected original or protected hashes.$roNote"
        $result.ExitCode = 3
    }

    return $result
}

function Disable-SynapseAutoUpdate {
    $st = Get-ProtectionStatus
    $st.Action = "Disable"

    if ($st.Status -eq "PROTECTED") {
        $st.Success = $true
        $st.Message = "Automatic update protection is already enabled (idempotent)."
        $st.ExitCode = 0
        return $st
    }

    if (-not $st.Supported) {
        $st.Success = $false
        $st.ExitCode = 2
        return $st
    }

    if ($st.Status -eq "AMBIGUOUS_COMPONENT") {
        $st.Success = $false
        $st.ExitCode = 3
        return $st
    }

    if ($st.Status -eq "FILE_NOT_FOUND") {
        $st.Success = $false
        $st.ExitCode = 4
        return $st
    }

    if ($st.Status -eq "LOCKED") {
        $st.Success = $false
        $st.ExitCode = 5
        return $st
    }

    if ($st.Status -eq "UNKNOWN_HASH") {
        $st.Success = $false
        $st.Message = "Safety Stop: Target file hash ($($st.CurrentHash)) does not match expected original hash. Cannot safely apply patch."
        $st.ExitCode = 3
        return $st
    }

    # Pre-mutation exclusive write-access check
    if (-not (Test-FileWriteAccess -FilePath $st.TargetFile)) {
        $st.Success = $false
        $st.Status = "LOCKED"
        $st.Message = "Target file is read-only or locked by another process (Access Denied)."
        $st.ExitCode = 5
        return $st
    }

    $profile = $SupportedVersions[$st.EngineVersion]

    # Validate structural boundaries & target slice before touching backups or files
    $buffer = [System.IO.File]::ReadAllBytes($st.TargetFile)
    $structCheck = Test-TargetMethodStructure -Buffer $buffer -Profile $profile
    if (-not $structCheck.Valid) {
        $st.Success = $false
        $st.Status = "UNKNOWN_HASH"
        $st.Message = "Safety Stop: Structural verification failed ($($structCheck.Reason))."
        $st.ExitCode = 3
        return $st
    }

    # Fail-closed backup workflow (primary -> fallback; abort cleanly on any failure)
    $bakWorkflow = Invoke-VerifiedBackupWorkflow `
        -TargetFile $st.TargetFile `
        -TargetRelativePath $st.TargetRelativePath `
        -Profile $profile `
        -TimestampPrefix "pre_patch" `
        -CreateMasterIfMissing

    if (-not $bakWorkflow.Success) {
        $st.Success = $false
        $st.Status = $bakWorkflow.Status
        $st.Message = $bakWorkflow.Message
        $st.ExitCode = $bakWorkflow.ExitCode
        return $st
    }

    $st.BackupExists = $true
    $st.BackupValid = $true
    $st.MetadataValid = $true
    $st.BackupFile = $bakWorkflow.MasterBakPath
    $st.ActiveBackupDir = $bakWorkflow.ActiveDir

    # Apply independent exact-length method neutralization
    $replacementBytes = [System.Text.Encoding]::UTF8.GetBytes($profile.ProtectedReplacement)
    if ($replacementBytes.Length -ne $profile.PatchLength) {
        $st.Success = $false
        $st.Message = "Internal Error: Replacement length mismatch."
        $st.ExitCode = 1
        return $st
    }
    [System.Buffer]::BlockCopy($replacementBytes, 0, $buffer, $profile.PatchOffset, $profile.PatchLength)

    $rep = Invoke-AtomicTargetReplacement `
        -TargetFile $st.TargetFile `
        -NewBytes $buffer `
        -ExpectedPostSha256 $profile.ProtectedSha256 `
        -ExpectedPostLength $profile.ExpectedLength

    if ($rep.Success) {
        $st.Success = $true
        $st.Status = "PROTECTED"
        $st.CurrentHash = $rep.CurrentHash
        $st.Message = "Update protection successfully applied. Automatic Synapse Engine updates are disabled."
        $st.ExitCode = 0
    } else {
        $st.Success = $false
        $st.Status = $rep.Status
        $st.CurrentHash = $rep.CurrentHash
        $st.Message = $rep.Message
        $st.ExitCode = $rep.ExitCode
    }

    return $st
}

function Enable-SynapseAutoUpdate {
    $st = Get-ProtectionStatus
    $st.Action = "Enable"

    if ($st.Status -eq "UNPROTECTED") {
        $st.Success = $true
        $st.Message = "Normal automatic updates are already enabled (idempotent)."
        $st.ExitCode = 0
        return $st
    }

    if (-not $st.Supported) {
        $st.Success = $false
        $st.ExitCode = 2
        return $st
    }

    if ($st.Status -eq "AMBIGUOUS_COMPONENT") {
        $st.Success = $false
        $st.ExitCode = 3
        return $st
    }

    if ($st.Status -eq "FILE_NOT_FOUND") {
        $st.Success = $false
        $st.Message = "Safety Stop: Target component was not found. Automatic updates cannot be enabled on missing component."
        $st.ExitCode = 4
        return $st
    }

    if ($st.Status -eq "LOCKED") {
        $st.Success = $false
        $st.ExitCode = 5
        return $st
    }

    if ($st.Status -eq "UNKNOWN_HASH") {
        $st.Success = $false
        $st.Message = "Safety Stop: Target component hash ($($st.CurrentHash)) is unexpected or corrupted. Use Rollback if recovering a supported installation, or perform a clean Razer Synapse repair/reinstall."
        $st.ExitCode = 3
        return $st
    }

    if (-not (Test-FileWriteAccess -FilePath $st.TargetFile)) {
        $st.Success = $false
        $st.Status = "LOCKED"
        $st.Message = "Target file is read-only or locked by another process (Access Denied)."
        $st.ExitCode = 5
        return $st
    }

    $profile = $SupportedVersions[$st.EngineVersion]

    $bakWorkflow = Invoke-VerifiedBackupWorkflow `
        -TargetFile $st.TargetFile `
        -TargetRelativePath $st.TargetRelativePath `
        -Profile $profile `
        -TimestampPrefix "pre_enable"

    if (-not $bakWorkflow.Success) {
        $st.Success = $false
        $st.Status = $bakWorkflow.Status
        $st.Message = $bakWorkflow.Message
        $st.ExitCode = $bakWorkflow.ExitCode
        return $st
    }

    $masterBytes = [System.IO.File]::ReadAllBytes($bakWorkflow.MasterBakPath)
    $rep = Invoke-AtomicTargetReplacement `
        -TargetFile $st.TargetFile `
        -NewBytes $masterBytes `
        -ExpectedPostSha256 $profile.OriginalSha256 `
        -ExpectedPostLength $profile.ExpectedLength

    if ($rep.Success) {
        $st.Success = $true
        $st.Status = "UNPROTECTED"
        $st.CurrentHash = $rep.CurrentHash
        $st.BackupExists = $true
        $st.BackupValid = $true
        $st.MetadataValid = $true
        $st.BackupFile = $bakWorkflow.MasterBakPath
        $st.ActiveBackupDir = $bakWorkflow.ActiveDir
        $st.Message = "Normal automatic update functionality successfully restored from verified master backup."
        $st.ExitCode = 0
    } else {
        $st.Success = $false
        $st.Status = $rep.Status
        $st.CurrentHash = $rep.CurrentHash
        $st.Message = $rep.Message
        $st.ExitCode = $rep.ExitCode
    }

    return $st
}

function Restore-SynapseUpdateRollback {
    $res = New-ResultObject -ActionName "Rollback"
    $res.Success = $false

    $engineVer = Get-EngineVersion -PFRoot $ProgramFilesRoot -DefaultPFRoot $DefaultProgramFilesRoot
    $supported = $SupportedVersions.ContainsKey($engineVer)
    $res.EngineVersion = $engineVer
    $res.Supported = $supported

    if ($engineVer -eq "UNKNOWN" -or (-not $supported)) {
        $res.Status = "UNSUPPORTED_VERSION"
        $res.Message = "Safety Stop: Installed Synapse Engine version '$engineVer' is missing or incompatible with supported profile (4.0.896). Rollback refused."
        $res.ExitCode = 2
        return $res
    }

    $profile = $SupportedVersions[$engineVer]
    $res.ExpectedOriginalHash = $profile.OriginalSha256
    $res.ExpectedProtectedHash = $profile.ProtectedSha256

    $master = Find-ExistingMasterBackup -PrimaryDir $BackupDir -FallbackDir $FallbackBackupDir
    $res.BackupFile = $master.BakPath
    $res.ActiveBackupDir = $master.Dir

    if (-not $master.Exists) {
        $res.Status = "BACKUP_NOT_FOUND"
        $res.Message = "Safety Stop: Master backup file not found in primary ($BackupDir) or fallback ($FallbackBackupDir). Rollback refused."
        $res.ExitCode = 4
        return $res
    }
    $res.BackupExists = $true

    $bakHash = Compute-Sha256 -FilePath $master.BakPath
    if ($bakHash -ne $profile.OriginalSha256) {
        $res.Status = "CORRUPT_BACKUP"
        $res.Message = "Safety Stop: Master backup hash ($bakHash) does not match expected original hash ($($profile.OriginalSha256)). Rollback refused."
        $res.ExitCode = 4
        return $res
    }
    $res.BackupValid = $true

    $metaCheck = Test-MasterMetadata -MetaPath $master.MetaPath -ExpectedEngineVersion $engineVer -ExpectedOriginalSha256 $profile.OriginalSha256 -ExpectedLength $profile.ExpectedLength
    if (-not $metaCheck.Valid) {
        $res.Status = $metaCheck.Status
        $res.MetadataValid = $false
        $res.Message = $metaCheck.Message
        $res.ExitCode = $metaCheck.ExitCode
        return $res
    }
    $res.MetadataValid = $true

    $resolved = Resolve-SynapseTargetComponent -RootPath $TargetRoot -Profile $profile
    $res.Candidates = $resolved.Candidates

    if ($resolved.ResolutionStatus -eq "AMBIGUOUS") {
        $res.Status = "AMBIGUOUS_COMPONENT"
        $res.Message = $resolved.Message
        $res.ExitCode = 3
        return $res
    }

    if ($resolved.ResolutionStatus -eq "NOT_FOUND") {
        $res.Status = "FILE_NOT_FOUND"
        $res.Message = "Safety Stop: $($resolved.Message) Cannot perform rollback on missing component."
        $res.ExitCode = 4
        return $res
    }

    $targetFile = $resolved.TargetFile
    $res.TargetFile = $targetFile
    $res.TargetRelativePath = $resolved.RelativeComponentPath
    $res.FileExists = $true

    $fi = Get-Item -LiteralPath $targetFile
    $res.FileLength = $fi.Length
    $res.IsReadOnly = (($fi.Attributes -band [System.IO.FileAttributes]::ReadOnly) -ne 0)

    if (-not (Test-FileWriteAccess -FilePath $targetFile)) {
        $res.Status = "LOCKED"
        $res.IsReadable = ([bool](Compute-Sha256 -FilePath $targetFile))
        $res.Message = "Target file is read-only or locked by another process (Access Denied). Rollback aborted."
        $res.ExitCode = 5
        return $res
    }

    $res.IsReadable = $true
    $res.WriteAccessLikely = $true
    $currHash = Compute-Sha256 -FilePath $targetFile
    $res.CurrentHash = $currHash

    if ($currHash -eq $profile.OriginalSha256) {
        $res.Success = $true
        $res.Status = "UNPROTECTED"
        $res.Message = "Component is already in original stock state (idempotent). No restoration needed."
        $res.ExitCode = 0
        return $res
    }

    $bakWorkflow = Invoke-VerifiedBackupWorkflow `
        -TargetFile $targetFile `
        -TargetRelativePath $resolved.RelativeComponentPath `
        -Profile $profile `
        -TimestampPrefix "pre_rollback"

    if (-not $bakWorkflow.Success) {
        $res.Status = $bakWorkflow.Status
        $res.Message = $bakWorkflow.Message
        $res.ExitCode = $bakWorkflow.ExitCode
        return $res
    }

    $masterBytes = [System.IO.File]::ReadAllBytes($bakWorkflow.MasterBakPath)
    $rep = Invoke-AtomicTargetReplacement `
        -TargetFile $targetFile `
        -NewBytes $masterBytes `
        -ExpectedPostSha256 $profile.OriginalSha256 `
        -ExpectedPostLength $profile.ExpectedLength

    if ($rep.Success) {
        $res.Success = $true
        $res.Status = "UNPROTECTED"
        $res.CurrentHash = $rep.CurrentHash
        $res.ActiveBackupDir = $bakWorkflow.ActiveDir
        $res.Message = "Rollback completed successfully: original component restored from verified master backup."
        $res.ExitCode = 0
    } else {
        $res.Status = $rep.Status
        $res.CurrentHash = $rep.CurrentHash
        $res.Message = $rep.Message
        $res.ExitCode = $rep.ExitCode
    }

    return $res
}

# Execution Dispatcher
$outputObj = $null
try {
    switch ($Action) {
        "Status"   { $outputObj = Get-ProtectionStatus }
        "Disable"  { $outputObj = Disable-SynapseAutoUpdate }
        "Enable"   { $outputObj = Enable-SynapseAutoUpdate }
        "Rollback" { $outputObj = Restore-SynapseUpdateRollback }
        "Help" {
            Write-Host "SynapseUpdateProtection.ps1 - Command Usage" -ForegroundColor Cyan
            Write-Host "  -Action Status   : Non-destructive query of protection state, hashes, and permissions."
            Write-Host "  -Action Disable  : Structural verification & neutralization to prevent automatic updates."
            Write-Host "  -Action Enable   : Restore standard automatic updates from verified master backup."
            Write-Host "  -Action Rollback : Recover pristine stock state from verified master backup."
            Write-Host "  -Json            : Format output as JSON for installer consumption."
            exit 0
        }
    }
} catch {
    $outputObj = New-ResultObject -ActionName $Action
    $outputObj.Success = $false
    $outputObj.Status = "FAILED"
    $outputObj.Message = "Unhandled error during ${Action}: $($_.Exception.Message)"
    $outputObj.ExitCode = 1
}

if ($Json) {
    $outputObj | ConvertTo-Json -Depth 4
} else {
    Write-Host "`n=== SYNAPSE 4 UPDATE PROTECTION MANAGER ===" -ForegroundColor Cyan
    Write-Host "Action         : $($outputObj.Action)"
    Write-Host "Engine Version : $($outputObj.EngineVersion) (Supported: $($outputObj.Supported))"

    $statusColor = "Yellow"
    if ($outputObj.Status -eq "PROTECTED") { $statusColor = "Green" }
    elseif ($outputObj.Status -eq "UNPROTECTED") { $statusColor = "Yellow" }
    else { $statusColor = "Red" }

    Write-Host "Status         : $($outputObj.Status)" -ForegroundColor $statusColor
    Write-Host "Readable/RO    : Readable=$($outputObj.IsReadable) ReadOnly=$($outputObj.IsReadOnly) WriteLikely=$($outputObj.WriteAccessLikely)"
    Write-Host "Message        : $($outputObj.Message)"
    if ($outputObj.TargetFile) {
        Write-Host "Target File    : $($outputObj.TargetFile)"
        Write-Host "Current Hash   : $($outputObj.CurrentHash)"
    }
    if ($outputObj.BackupFile) {
        Write-Host "Master Backup  : $($outputObj.BackupFile) (Valid: $($outputObj.BackupValid), MetaValid: $($outputObj.MetadataValid))"
    }
    Write-Host "Exit Code      : $($outputObj.ExitCode)" -ForegroundColor $(if ($outputObj.ExitCode -eq 0) { "Green" } else { "Red" })
}

exit $outputObj.ExitCode
