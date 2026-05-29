<#
    Test-Patcher.ps1
    Unit tests for the LAA patch logic in ../Patch-Railroads.ps1.

    These build tiny synthetic PE files in memory (no real game needed) and
    verify the patcher flips exactly the right bit, is idempotent, backs up and
    restores correctly, and rejects files it shouldn't touch.

    Run via Docker on macOS/Linux:  ../run-tests.sh
    Or directly with PowerShell:     pwsh -File Test-Patcher.ps1
#>

$ErrorActionPreference = 'Stop'

# Load the patcher's functions without running its interactive front-end.
. (Join-Path $PSScriptRoot '..' 'Patch-Railroads.ps1')

$script:Failures = 0
function Assert($condition, $name) {
    if ($condition) {
        Write-Host "  PASS  $name" -ForegroundColor Green
    } else {
        Write-Host "  FAIL  $name" -ForegroundColor Red
        $script:Failures++
    }
}

# Build a minimal valid PE32 byte array with a chosen Characteristics value.
# magic: 0x010B = PE32 (32-bit), 0x020B = PE32+ (64-bit).
function New-FakePe {
    param([int]$PeOffset = 0x80, [uint16]$Characteristics = 0x010F, [uint16]$Magic = 0x010B)
    $b = New-Object byte[] 512
    $b[0] = 0x4D; $b[1] = 0x5A                                   # 'MZ'
    [BitConverter]::GetBytes([int]$PeOffset).CopyTo($b, 0x3C)    # e_lfanew
    $b[$PeOffset] = 0x50; $b[$PeOffset+1] = 0x45                 # 'PE'
    $b[$PeOffset+2] = 0x00; $b[$PeOffset+3] = 0x00               # \0\0
    [BitConverter]::GetBytes($Characteristics).CopyTo($b, $PeOffset + 0x16)
    [BitConverter]::GetBytes($Magic).CopyTo($b, $PeOffset + 0x18)
    return $b
}

$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("railpatch-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

try {
    # --- 1. Patches a normal 32-bit exe and flips only the LAA bit -----------
    $f = Join-Path $tmp 'RailRoads.exe'
    [System.IO.File]::WriteAllBytes($f, (New-FakePe -Characteristics 0x010F))
    $r = Set-LargeAddressAware -Path $f
    Assert ($r.Status -eq 'Patched')        'patches an unpatched 32-bit exe'
    Assert ($r.OldValue -eq '0x010F')       'reports original Characteristics 0x010F'
    Assert ($r.NewValue -eq '0x012F')       'sets LAA bit -> 0x012F (0F -> 2F)'

    $after = [System.IO.File]::ReadAllBytes($f)
    $charOff = 0x80 + 0x16
    $val = [BitConverter]::ToUInt16($after, $charOff)
    Assert (($val -band 0x0020) -ne 0)      'LAA flag (0x20) is now set on disk'
    Assert (($val -band 0xFFDF) -eq 0x010F) 'no other Characteristics bits changed'
    Assert (Test-Path "$f.backup")          'backup file created'

    # --- 2. Idempotent: running again is a no-op ----------------------------
    $r2 = Set-LargeAddressAware -Path $f
    Assert ($r2.Status -eq 'AlreadyPatched') 're-running detects already-patched'

    # --- 3. Restore puts the original back ----------------------------------
    $r3 = Set-LargeAddressAware -Path $f -Restore
    Assert ($r3.Status -eq 'Restored')       'restore reports success'
    $restored = [System.IO.File]::ReadAllBytes($f)
    Assert ([BitConverter]::ToUInt16($restored, $charOff) -eq 0x010F) 'bytes match original after restore'

    # --- 4. Rejects a non-PE file -------------------------------------------
    $junk = Join-Path $tmp 'notes.txt'
    [System.IO.File]::WriteAllBytes($junk, [byte[]](1..50))
    Assert ((Set-LargeAddressAware -Path $junk).Status -eq 'NotPe') 'rejects a non-PE file'

    # --- 5. Refuses to touch a 64-bit exe -----------------------------------
    $x64 = Join-Path $tmp 'x64.exe'
    [System.IO.File]::WriteAllBytes($x64, (New-FakePe -Magic 0x020B))
    Assert ((Set-LargeAddressAware -Path $x64).Status -eq 'Not32Bit') 'skips a 64-bit exe'

    # --- 6. Missing file is an error, not a crash ---------------------------
    Assert ((Set-LargeAddressAware -Path (Join-Path $tmp 'nope.exe')).Status -eq 'Error') 'missing file -> Error status'
}
finally {
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}

Write-Host ''
if ($script:Failures -eq 0) {
    Write-Host 'All tests passed.' -ForegroundColor Green
    exit 0
} else {
    Write-Host ("{0} test(s) failed." -f $script:Failures) -ForegroundColor Red
    exit 1
}
