# Disposable compiler-only installation, runnable under pwsh with Wine or on Windows.
param([Parameter(Mandatory=$true)][string]$Archive, [string]$Previous)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path "$PSScriptRoot/../..").Path
$work = Join-Path ([IO.Path]::GetTempPath()) ("eskiu-install-" + [Guid]::NewGuid())
$Archive = (Resolve-Path -LiteralPath $Archive).Path
if ($Previous) { $Previous = (Resolve-Path -LiteralPath $Previous).Path }
New-Item -ItemType Directory -Path $work | Out-Null
$env:ESKIU_PREFIX = Join-Path $work 'new profile/Eskiu SDK'
$env:ESKIU_ROOT = $null
$env:ESKIU_ROLLBACK = $null
$env:ESKIU_RECOVER = $null
$env:ESKIU_WITH_UI = '0'
$env:ESKIU_TOOLCHAIN = '0'
$env:CC = 'gcc'
$env:CLANG = 'missing-clang'
$env:WINEPATH = $null
$compiler = Join-Path $env:ESKIU_PREFIX 'bin/eskiuc.exe'
function Install-Local([string]$File) {
    $env:ESKIU_ARCHIVE = $File
    & "$root/site/install.ps1"
}
function Test-LocalCompiler {
    if ($IsLinux) {
        & wine64 $compiler -c error_exit_order.esk -o result.o
    } else {
        & $compiler -c error_exit_order.esk -o result.o
    }
    if ($LASTEXITCODE -ne 0 -or (Get-Item result.o).Length -eq 0) { throw 'Object compilation failed' }
    Remove-Item -LiteralPath result.o
}
Push-Location $work
try {
    Copy-Item -LiteralPath "$root/tests/error_exit_order.esk" -Destination $work
    if ($Previous) { Install-Local $Previous } else { Install-Local $Archive }
    Test-LocalCompiler
    $old = (Get-FileHash -LiteralPath $compiler).Hash
    $ui = Join-Path $env:ESKIU_PREFIX 'bin/ui.exe'
    $other = Join-Path $env:ESKIU_PREFIX 'lib/unrelated.txt'
    Set-Content -LiteralPath $ui -Value 'kept'
    Set-Content -LiteralPath $other -Value 'unrelated'
    Compress-Archive -LiteralPath error_exit_order.esk -DestinationPath incomplete.zip
    foreach ($validDigest in $false, $true) {
        $hash = if ($validDigest) { (Get-FileHash incomplete.zip).Hash.ToLowerInvariant() } else { '0' * 64 }
        Set-Content -LiteralPath incomplete.zip.sha256 -Value "$hash  incomplete.zip" -Encoding ascii
        try { Install-Local (Join-Path $work 'incomplete.zip'); throw 'Bad ZIP accepted' }
        catch {
            $expected = if ($validDigest) { 'Incomplete compiler archive' } else { 'Invalid local archive checksum' }
            if ($_.Exception.Message -notlike "$expected*") { throw }
        }
        if ((Get-FileHash -LiteralPath $compiler).Hash -ne $old) { throw 'Compiler changed on rejection' }
    }
    Test-LocalCompiler
    Install-Local $Archive
    Test-LocalCompiler
    $new = (Get-FileHash -LiteralPath $compiler).Hash
    if ($Previous -and $new -eq $old) { throw 'Expected distinct compiler builds' }
    Install-Local $Archive
    Test-LocalCompiler
    if ((Get-FileHash -LiteralPath $compiler).Hash -ne $new) { throw 'Reinstall changed compiler' }
    if ((Get-Content $ui) -ne 'kept' -or (Get-Content $other) -ne 'unrelated') { throw 'Lost user files' }
    Write-Host 'ok  Windows offline install, rejection, preservation and reinstall'
    if ($Previous) {
        $env:ESKIU_ROLLBACK = '1'
        try { & "$root/site/install.ps1" } finally { $env:ESKIU_ROLLBACK = $null }
        if ((Get-FileHash -LiteralPath $compiler).Hash -ne $old) { throw 'Wrong previous executable' }
        Test-LocalCompiler
        Install-Local $Archive
    }

    # Add two package-owned files without changing the executable.
    $extra = Join-Path $work 'extra.zip'
    Copy-Item -LiteralPath $Archive -Destination $extra
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::Open($extra, 'Update')
    try {
        foreach ($name in 'obsolete', 'custom') {
            $writer = [IO.StreamWriter]::new($zip.CreateEntry("lib/$name").Open())
            try { $writer.Write('original') } finally { $writer.Dispose() }
        }
    } finally { $zip.Dispose() }
    $digest = (Get-FileHash -LiteralPath $extra).Hash.ToLowerInvariant()
    Set-Content -LiteralPath "$extra.sha256" -Value "$digest  extra.zip" -Encoding ascii
    Install-Local $extra
    $obsolete = Join-Path $env:ESKIU_PREFIX 'lib/obsolete'
    $custom = Join-Path $env:ESKIU_PREFIX 'lib/custom'
    Set-Content -LiteralPath $custom -Value 'modified'

    # Exit the child after applying changes and before the commit rename.
    $env:ESKIU_ARCHIVE = $Archive
    $env:ESKIU_TEST_INSTALLER = Join-Path $root 'site/install.ps1'
    $child = Join-Path $work 'interrupt.ps1'
    Set-Content -LiteralPath $child -Value @'
$match = if ($env:ESKIU_ROLLBACK -eq '1') { 'Set-PackageFile (Join-Path $pending' + " 'old.json')" }
         else { '$result = Read-EskiuVersion $exe' }
$line = (Select-String -LiteralPath $env:ESKIU_TEST_INSTALLER -SimpleMatch $match).LineNumber
$null = Set-PSBreakpoint -Script $env:ESKIU_TEST_INSTALLER -Line $line -Action { [Environment]::Exit(79) }
& $env:ESKIU_TEST_INSTALLER
'@
    & (Get-Process -Id $PID).Path -NoProfile -File $child
    if ($LASTEXITCODE -ne 79 -or (Test-Path $obsolete)) { throw 'Failed to interrupt update' }
    $env:ESKIU_RECOVER = '1'
    try { & "$root/site/install.ps1" } finally { $env:ESKIU_RECOVER = $null }
    if ((Get-Content $obsolete) -ne 'original') { throw 'Recovery lost file' }
    Install-Local $Archive
    if ((Test-Path $obsolete) -or (Get-Content $custom) -ne 'modified') { throw 'Unsafe cleanup' }
    Set-Content -LiteralPath $obsolete -Value 'user'
    $env:ESKIU_ROLLBACK = '1'
    try {
        try { & "$root/site/install.ps1"; throw 'Overwrite allowed' }
        catch { if ($_.Exception.Message -notlike 'Local change blocks restore*') { throw } }
        if ((Get-Content $obsolete) -ne 'user') { throw 'User file overwritten' }
        Remove-Item -LiteralPath $obsolete
        & (Get-Process -Id $PID).Path -NoProfile -File $child
        if ($LASTEXITCODE -ne 79 -or !(Test-Path $obsolete)) { throw 'Failed to interrupt rollback' }
        $env:ESKIU_ROLLBACK = $null
        $env:ESKIU_RECOVER = '1'
        try { & "$root/site/install.ps1" } finally { $env:ESKIU_RECOVER = $null }
    } finally { $env:ESKIU_ROLLBACK = $null }
    if ((Get-Content $obsolete) -ne 'original' -or (Get-Content $custom) -ne 'modified') {
        throw 'Incorrect rollback'
    }
    Test-LocalCompiler
    Write-Host 'ok  Windows process interruption, recovery, cleanup, conflicts and interrupted rollback'
} finally {
    Pop-Location
    Remove-Item -LiteralPath $work -Recurse -Force
}
