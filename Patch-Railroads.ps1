<#
    Patch-Railroads.ps1
    --------------------
    Makes Sid Meier's Railroads! "Large Address Aware" (LAA) so it can use up to
    4 GB of RAM on 64-bit Windows instead of the old 2 GB limit. That 2 GB limit
    is what causes the game to crash every few minutes on modern PCs.

    This is the automated, safe version of the manual hex-edit fix described here:
        https://steamcommunity.com/sharedfiles/filedetails/?id=1349679487

    What it actually changes:
      * One bit in the program's PE header (the IMAGE_FILE_LARGE_ADDRESS_AWARE
        flag, value 0x0020, inside the "Characteristics" field).
      * It finds the right spot by reading the PE header properly, NOT by trusting
        a fixed offset -- so it works on any version of the .exe.

    It always makes a backup first (RailRoads.exe.backup) and can restore it.

    Usage (normal users): just double-click Run-Patcher.bat -- it calls this.
    Usage (manual):   powershell -ExecutionPolicy Bypass -File Patch-Railroads.ps1
                      powershell ... -File Patch-Railroads.ps1 -ExePath "C:\path\RailRoads.exe"
                      powershell ... -File Patch-Railroads.ps1 -Restore
#>

[CmdletBinding()]
param(
    [string]$ExePath,
    [switch]$Restore
)

# IMAGE_FILE_LARGE_ADDRESS_AWARE flag in the PE "Characteristics" field.
$script:LAA_FLAG = 0x0020

# ---------------------------------------------------------------------------
# Core logic (kept as a function so it can be unit-tested on its own).
# Returns a PSCustomObject: Status = one of
#   Patched | AlreadyPatched | Restored | NoBackup | NotPe | Not32Bit | Error
# ---------------------------------------------------------------------------
function Set-LargeAddressAware {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$Path,
        [switch]$Restore
    )

    if (-not (Test-Path -LiteralPath $Path)) {
        return [pscustomobject]@{ Status = 'Error'; Message = "File not found: $Path" }
    }
    $Path   = (Resolve-Path -LiteralPath $Path).Path
    $backup = "$Path.backup"

    if ($Restore) {
        if (-not (Test-Path -LiteralPath $backup)) {
            return [pscustomobject]@{ Status = 'NoBackup'; Message = "No backup found at $backup" }
        }
        Copy-Item -LiteralPath $backup -Destination $Path -Force
        return [pscustomobject]@{ Status = 'Restored'; Message = "Restored original from $backup" }
    }

    $bytes = [System.IO.File]::ReadAllBytes($Path)

    # DOS header must start with 'MZ'.
    if ($bytes.Length -lt 0x40 -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) {
        return [pscustomobject]@{ Status = 'NotPe'; Message = 'Not a Windows program (missing MZ header).' }
    }

    # e_lfanew (offset 0x3C, 4-byte little-endian) points to the PE header.
    $peOffset = [BitConverter]::ToInt32($bytes, 0x3C)
    if ($peOffset -le 0 -or ($peOffset + 0x18) -ge $bytes.Length) {
        return [pscustomobject]@{ Status = 'NotPe'; Message = 'PE header offset is out of range.' }
    }

    # 'PE\0\0' signature at the PE header.
    if ($bytes[$peOffset]     -ne 0x50 -or $bytes[$peOffset + 1] -ne 0x45 -or
        $bytes[$peOffset + 2] -ne 0x00 -or $bytes[$peOffset + 3] -ne 0x00) {
        return [pscustomobject]@{ Status = 'NotPe'; Message = 'Could not find a valid PE signature.' }
    }

    # Optional-header Magic at PE+0x18: 0x10B = PE32 (32-bit), 0x20B = PE32+ (64-bit).
    $magic = [BitConverter]::ToUInt16($bytes, $peOffset + 0x18)
    if ($magic -eq 0x20B) {
        return [pscustomobject]@{ Status = 'Not32Bit'; Message = 'This is a 64-bit program; the LAA fix does not apply.' }
    }

    # Characteristics field = PE signature (4) + 18 bytes into the COFF file header.
    $charOffset      = $peOffset + 0x16
    $characteristics = [BitConverter]::ToUInt16($bytes, $charOffset)

    if ($characteristics -band $script:LAA_FLAG) {
        return [pscustomobject]@{
            Status = 'AlreadyPatched'
            Message = 'Already Large Address Aware -- no change needed.'
            CharOffset = $charOffset
        }
    }

    # Back up the original once (never overwrite an existing backup).
    if (-not (Test-Path -LiteralPath $backup)) {
        Copy-Item -LiteralPath $Path -Destination $backup
    }

    # Set the LAA bit and write the file back.
    $newChar  = [UInt16]($characteristics -bor $script:LAA_FLAG)
    $newBytes = [BitConverter]::GetBytes($newChar)
    $bytes[$charOffset]     = $newBytes[0]
    $bytes[$charOffset + 1] = $newBytes[1]
    [System.IO.File]::WriteAllBytes($Path, $bytes)

    return [pscustomobject]@{
        Status     = 'Patched'
        Message    = 'Large Address Aware flag set.'
        CharOffset = $charOffset
        Backup     = $backup
        OldValue   = ('0x{0:X4}' -f $characteristics)
        NewValue   = ('0x{0:X4}' -f $newChar)
    }
}

# ---------------------------------------------------------------------------
# Auto-detect RailRoads.exe across likely Steam locations on every drive.
# ---------------------------------------------------------------------------
function Find-RailroadsExe {
    $rel = "steamapps\common\Sid Meier's Railroads\RailRoads.exe"
    $candidates = New-Object System.Collections.Generic.List[string]
    foreach ($d in (Get-PSDrive -PSProvider FileSystem)) {
        $root = $d.Root
        $candidates.Add((Join-Path $root "Program Files (x86)\Steam\$rel"))
        $candidates.Add((Join-Path $root "Program Files\Steam\$rel"))
        $candidates.Add((Join-Path $root "Steam\$rel"))
        $candidates.Add((Join-Path $root "SteamLibrary\$rel"))
        $candidates.Add((Join-Path $root "Games\Steam\$rel"))
    }
    foreach ($c in $candidates) {
        if (Test-Path -LiteralPath $c) { return $c }
    }
    return $null
}

# ---------------------------------------------------------------------------
# Interactive front-end (skipped when this file is dot-sourced by the tests).
# ---------------------------------------------------------------------------
function Invoke-Main {
    Write-Host ''
    Write-Host "=== Sid Meier's Railroads! - 4 GB / Large Address Aware patcher ===" -ForegroundColor Cyan
    Write-Host ''

    $target = $ExePath
    if (-not $target) {
        Write-Host 'Looking for RailRoads.exe ...'
        $target = Find-RailroadsExe
    }

    if (-not $target -or -not (Test-Path -LiteralPath $target)) {
        Write-Host "Couldn't find the game automatically." -ForegroundColor Yellow
        Write-Host 'Drag RailRoads.exe onto this window (or type its full path) and press Enter:'
        $target = (Read-Host).Trim().Trim('"')
    }

    if (-not (Test-Path -LiteralPath $target)) {
        Write-Host "File not found: $target" -ForegroundColor Red
        return
    }
    Write-Host ("Game found: {0}" -f (Resolve-Path -LiteralPath $target).Path)

    $result = Set-LargeAddressAware -Path $target -Restore:$Restore

    Write-Host ''
    switch ($result.Status) {
        'Patched' {
            Write-Host 'SUCCESS! The game can now use up to 4 GB of RAM.' -ForegroundColor Green
            Write-Host ("A backup of the original was saved as:`n  {0}" -f $result.Backup)
            Write-Host ''
            Write-Host 'Just start the game normally. The frequent crashes should be gone.'
        }
        'AlreadyPatched' {
            Write-Host 'This game is ALREADY patched -- nothing to do.' -ForegroundColor Green
            Write-Host 'If it still crashes, the cause is something other than the 2 GB limit.'
        }
        'Restored' {
            Write-Host 'Original RailRoads.exe restored from backup.' -ForegroundColor Green
        }
        'NoBackup' {
            Write-Host $result.Message -ForegroundColor Yellow
        }
        'Not32Bit' {
            Write-Host $result.Message -ForegroundColor Yellow
        }
        'NotPe' {
            Write-Host ("That file doesn't look like the game program.`n  {0}" -f $result.Message) -ForegroundColor Red
            Write-Host 'Make sure you picked RailRoads.exe.'
        }
        default {
            Write-Host ("Something went wrong: {0}" -f $result.Message) -ForegroundColor Red
        }
    }
    Write-Host ''
    Write-Host 'You can undo this any time via Steam: right-click the game ->'
    Write-Host 'Properties -> Installed Files -> Verify integrity of game files,'
    Write-Host 'or re-run with the -Restore option.'
}

# Run the UI only when executed directly (not when dot-sourced by tests).
if ($MyInvocation.InvocationName -ne '.') {
    Invoke-Main
}
