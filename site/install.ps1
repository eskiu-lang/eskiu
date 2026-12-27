# Install eskiuc on Windows (x86-64):
#
#   powershell -c "irm https://eskiu-lang.org/install.ps1 | iex"
#
# It downloads the release's zip, checks it against the release's SHA256SUMS, unpacks it
# into %USERPROFILE%\.eskiu (bin and lib, kept together: eskiuc finds its standard library
# beside itself) and adds its bin to your PATH. eskiuc links programs with a MinGW C
# driver: when none is on PATH (gcc, clang or cc), it also installs llvm-mingw (about
# 190 MB, checked against a pinned SHA-256) into %USERPROFILE%\.eskiu\toolchain, where
# eskiuc finds it.
#
#   ESKIU_ARCHIVE       trusted offline ZIP with adjacent .sha256, no PATH or toolchain changes
#   ESKIU_ROLLBACK      1 restores the previous compiler installation
#   ESKIU_RECOVER       1 finishes recovery and exits without downloading
#   ESKIU_VERSION       the release tag to install (default: the latest), e.g. v0.14.0
#   ESKIU_PREFIX        where to unpack it (default: %USERPROFILE%\.eskiu)
#   ESKIU_TOOLCHAIN     1: install llvm-mingw even with a C driver on PATH; 0: never
#   ESKIU_WITH_UI       1: also install the ui tool (eskiu-packages/ui) as bin\ui.exe
#   UI_VERSION          the ui release tag to install (default: the latest)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repo = 'eskiu-lang/eskiu'
$asset = 'eskiuc-windows-x86_64.zip'

if ([Environment]::Is64BitOperatingSystem -eq $false -or $env:PROCESSOR_ARCHITECTURE -eq 'ARM64') {
    Write-Error "There is a prebuilt eskiuc for 64-bit x86 Windows only. Build from source: https://github.com/$repo"
}

$version = if ($env:ESKIU_VERSION) { $env:ESKIU_VERSION } else { 'latest' }
$base = if ($version -eq 'latest') { "https://github.com/$repo/releases/latest/download" }
        else { "https://github.com/$repo/releases/download/$version" }
$prefix = if ($env:ESKIU_PREFIX) { $env:ESKIU_PREFIX } else { Join-Path $env:USERPROFILE '.eskiu' }

$prefix = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($prefix)
$state = Join-Path $prefix '.eskiu-installer'
$pending = Join-Path $state 'pending'
$previous = Join-Path $state 'previous'
$retired = Join-Path $state 'retired'
$discard = Join-Path $state 'discard'
$build = Join-Path $state 'build'
$current = Join-Path $state 'manifest.json'
$replacement = Join-Path $state 'replacement'
$spare = Join-Path $state 'spare'

function Assert-NoLink([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Unsafe link: $Path"
    }
}
function Get-PackagePath([string]$Name) {
    if ($Name -notmatch '^(bin|lib|share)/[a-z0-9_./+@-]+$' -or
        $Name -match '(\./|\.$|//|/$)' -or $Name -eq 'bin/ui.exe') {
        throw "Unsafe package path: $Name"
    }
    $target = $prefix
    foreach ($component in $Name.Split('/')) {
        $target = Join-Path $target $component
        Assert-NoLink $target
    }
    if ([IO.Directory]::Exists($target)) { throw "Expected file: $target" }
    return $target
}
function Get-Digest([string]$Path) {
    if (![IO.File]::Exists($Path)) { return '-' }
    return (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash
}
function Set-PackageFile([string]$Source, [string]$Target) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Target))
    [IO.File]::Copy($Source, $replacement, $true)
    if ([IO.File]::Exists($Target)) {
        [IO.File]::Delete($spare)
        [IO.File]::Replace($replacement, $Target, $spare)
    } else {
        [IO.File]::Move($replacement, $Target)
    }
}
function Read-Journal([string]$Dir) {
    return (Get-Content -Raw -LiteralPath (Join-Path $Dir 'journal.json') | ConvertFrom-Json)
}
function Test-Restore([string]$Dir, [bool]$Recover) {
    foreach ($change in (Read-Journal $Dir).Changes) {
        $actual = Get-Digest (Get-PackagePath $change.Name)
        if ($actual -ne $change.After -and !($Recover -and $actual -eq $change.Before)) {
            throw "Local change blocks restore: $($change.Name)"
        }
        $backup = Join-Path $Dir "files/$($change.Name)"
        if ($change.Before -ne '-' -and (Get-Digest $backup) -ne $change.Before) {
            throw "Invalid backup: $backup"
        }
    }
}
function Restore-Installation {
    if ([IO.Directory]::Exists($pending)) {
        Write-Host 'Restoring interrupted installation ...'
        Test-Restore $pending $true
        foreach ($change in (Read-Journal $pending).Changes) {
            $dest = Get-PackagePath $change.Name
            if ((Get-Digest $dest) -eq $change.Before) { continue }
            if ($change.Before -eq '-') {
                [IO.File]::Delete($dest)
            } else {
                Set-PackageFile (Join-Path $pending "files/$($change.Name)") $dest
            }
        }
        Set-PackageFile (Join-Path $pending 'old.json') $current
        [IO.Directory]::Move($pending, $discard)
    }
    if ([IO.Directory]::Exists($retired) -and ![IO.Directory]::Exists($previous)) {
        [IO.Directory]::Move($retired, $previous)
    }
    foreach ($dir in $discard, $retired, $build) {
        if ([IO.Directory]::Exists($dir)) { [IO.Directory]::Delete($dir, $true) }
    }
    [IO.File]::Delete($replacement)
    [IO.File]::Delete($spare)
}
function Install-Compiler {
    [void][IO.Directory]::CreateDirectory($build)
    $old = Join-Path $build 'old.json'
    if ([IO.File]::Exists($current)) { [IO.File]::Copy($current, $old) }
    else { [IO.File]::WriteAllText($old, '{}') }
    $owned = Get-Content -Raw -LiteralPath $old | ConvertFrom-Json
    $next = @{}
    foreach ($entry in Get-ChildItem -LiteralPath $stage -File -Force -Recurse) {
        $name = $entry.FullName.Substring($stage.Length + 1).Replace('\','/')
        $next[$name] = Get-Digest $entry.FullName
    }
    $removed = @{}
    foreach ($property in $owned.PSObject.Properties) {
        if (!$next.ContainsKey($property.Name)) { $removed[$property.Name] = $property.Value }
    }
    $changes = @(
        foreach ($name in (@($next.Keys) + @($removed.Keys) | Sort-Object)) {
            $target = Get-PackagePath $name
            $before = Get-Digest $target
            $after = $next[$name]
            if ($removed.ContainsKey($name)) {
                if ($before -ne $removed[$name]) {
                    Write-Warning "Keeping local change: $name"
                    continue
                }
                $after = '-'
            }
            if ($before -eq $after) { continue }
            if ($before -ne '-') {
                $backup = Join-Path $build "files/$name"
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($backup))
                [IO.File]::Copy($target, $backup)
            }
            @{ Name=$name; Before=$before; After=$after }
        }
    )
    if (!$changes.Count -and !$removed.Count -and [IO.File]::Exists($current) -and
        !($next.Keys | Where-Object { $owned.$_ -ne $next[$_] })) {
        [IO.Directory]::Delete($build, $true)
        return Read-EskiuVersion $exe
    }
    $journal = @{ HadCompiler=[IO.File]::Exists($exe); Changes=$changes }
    [IO.File]::WriteAllText((Join-Path $build 'journal.json'), ($journal | ConvertTo-Json -Depth 4))
    [IO.File]::WriteAllText((Join-Path $build 'new.json'), ($next | ConvertTo-Json))
    # Only complete journals become visible. The last rename commits the update.
    [IO.Directory]::Move($build, $pending)
    try {
        foreach ($change in $changes) {
            $dest = Get-PackagePath $change.Name
            if ((Get-Digest $dest) -ne $change.Before) { throw "File changed during update: $dest" }
            if ($change.After -eq '-') { [IO.File]::Delete($dest) }
            else { Set-PackageFile (Join-Path $stage $change.Name) $dest }
        }
        $result = Read-EskiuVersion $exe
        Set-PackageFile (Join-Path $pending 'new.json') $current
        if ([IO.Directory]::Exists($previous)) { [IO.Directory]::Move($previous, $retired) }
        [IO.Directory]::Move($pending, $previous)
        return $result
    } finally {
        Restore-Installation
    }
}

$lock = $null
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('eskiu-' + [Guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
    # Verify the compiler and standard library before modifying the existing prefix.
    function Read-EskiuVersion([string]$Compiler) {
        if ($IsLinux -and $env:ESKIU_ARCHIVE) {
            $result = & wine64 $Compiler --version
        } else {
            $result = & $Compiler --version
        }
        if ($LASTEXITCODE -ne 0 -or "$result" -notmatch '^Eskiu [0-9]') {
            throw "Compiler cannot run: $Compiler"
        }
        return $result
    }
    Assert-NoLink $state
    [void][IO.Directory]::CreateDirectory($state)
    foreach ($reserved in $pending, $previous, $build, $discard, $retired, $current, $replacement, $spare, (Join-Path $state 'lock')) {
        Assert-NoLink $reserved
    }
    $lock = [IO.File]::Open((Join-Path $state 'lock'), 'OpenOrCreate', 'ReadWrite', 'None')
    $relativeExe = 'bin/eskiuc.exe'
    $bin = Join-Path $prefix 'bin'
    $exe = Join-Path $prefix $relativeExe
    Restore-Installation
    if ($env:ESKIU_ROLLBACK -eq '1') {
        if (![IO.Directory]::Exists($previous) -or !(Read-Journal $previous).HadCompiler) {
            throw 'No previous installation.'
        }
        Test-Restore $previous $false
        [IO.Directory]::Move($previous, $pending)
        Restore-Installation
        Read-EskiuVersion $exe
        return
    }
    if ($env:ESKIU_RECOVER -eq '1') { return }
    $zip = Join-Path $tmp $asset
    if ($env:ESKIU_ARCHIVE) {
        if ($env:ESKIU_WITH_UI -eq '1' -or $env:ESKIU_TOOLCHAIN -eq '1') {
            throw 'Offline installation supports the compiler only.'
        }
        Copy-Item -LiteralPath $env:ESKIU_ARCHIVE -Destination $zip
        $manifest = Get-Content -Raw -LiteralPath "$env:ESKIU_ARCHIVE.sha256"
        $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLowerInvariant()
        $name = [IO.Path]::GetFileName($env:ESKIU_ARCHIVE)
        if ($manifest.TrimEnd([char[]]"`r`n") -cne "$hash  $name") {
            throw 'Invalid local archive checksum.'
        }
    } else {
        Write-Host "Downloading $asset ($version) ..."
        Invoke-WebRequest -Uri "$base/$asset" -OutFile $zip -UseBasicParsing

        $sums = $null
        try { $sums = Invoke-RestMethod -Uri "$base/SHA256SUMS" -UseBasicParsing } catch { }
        if ($sums) {
            if ($sums -is [byte[]]) { $sums = [Text.Encoding]::UTF8.GetString($sums) }
            $line = ($sums -split "`n") | Where-Object { $_ -match " \*?$([regex]::Escape($asset))\s*$" } | Select-Object -First 1
            if ($line) {
                $expected = ($line -split '\s+')[0].ToLower()
                $actual = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash.ToLower()
                if ($expected -ne $actual) { Write-Error "Checksum mismatch for $asset (expected $expected, got $actual)." }
                Write-Host 'Checksum verified.'
            } else {
                Write-Warning "No checksum entry for $asset in SHA256SUMS; skipping verification."
            }
        } else {
            Write-Warning "No SHA256SUMS published for $version; skipping checksum verification."
        }
    }

    $stage = Join-Path $tmp 'stage'
    Expand-Archive -LiteralPath $zip -DestinationPath $stage
    foreach ($file in $relativeExe, 'lib/eskiu/stdlib/result.esk') {
        if (-not (Test-Path -LiteralPath (Join-Path $stage $file) -PathType Leaf)) {
            throw "Incomplete compiler archive: $file"
        }
    }
    $null = Read-EskiuVersion (Join-Path $stage $relativeExe)
    $installed = Install-Compiler
    Write-Host "Installed $installed to $exe"
} finally {
    if ($lock) { $lock.Dispose() }
    Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
if ($env:ESKIU_ARCHIVE) { return }

$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
$parts = if ($userPath) { $userPath -split ';' } else { @() }
if ($parts -notcontains $bin) {
    [Environment]::SetEnvironmentVariable('Path', (($parts + $bin) -join ';').Trim(';'), 'User')
    Write-Host "Added $bin to your PATH (open a new terminal to use it)."
}
$env:Path = "$bin;$env:Path"


# The ui tool (eskiu-packages/ui): one binary, bin\ui.exe, next to eskiuc.
if ($env:ESKIU_WITH_UI -eq '1') {
    $uiVersion = if ($env:UI_VERSION) { $env:UI_VERSION } else { 'latest' }
    $uiBase = if ($uiVersion -eq 'latest') { 'https://github.com/eskiu-packages/ui/releases/latest/download' }
              else { "https://github.com/eskiu-packages/ui/releases/download/$uiVersion" }
    $uiAsset = 'ui-windows-x86_64.zip'
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('eskiu-ui-' + [Guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        $zip = Join-Path $tmp $uiAsset
        Write-Host "Downloading $uiAsset ($uiVersion) ..."
        Invoke-WebRequest -Uri "$uiBase/$uiAsset" -OutFile $zip -UseBasicParsing
        $sums = $null
        try { $sums = Invoke-RestMethod -Uri "$uiBase/SHA256SUMS" -UseBasicParsing } catch { }
        if ($sums) {
            if ($sums -is [byte[]]) { $sums = [Text.Encoding]::UTF8.GetString($sums) }
            $line = ($sums -split "`n") | Where-Object { $_ -match " \*?$([regex]::Escape($uiAsset))\s*$" } | Select-Object -First 1
            if ($line) {
                $expected = ($line -split '\s+')[0].ToLower()
                $actual = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash.ToLower()
                if ($expected -ne $actual) { Write-Error "Checksum mismatch for $uiAsset (expected $expected, got $actual)." }
                Write-Host 'Checksum verified.'
            }
        }
        Expand-Archive -Path $zip -DestinationPath $prefix -Force
    } finally {
        Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    }
    Write-Host "Installed ui to $(Join-Path $bin 'ui.exe')"
}

# A C driver for linking: one on PATH, else llvm-mingw beside eskiuc.
$tcVersion = '20261020'
$tcSha256 = 'fd5462b7f5d93b2ff981fcd3f9c7e427e47f3203c64ea91c27bcc444eebd74cd'
$toolchain = Join-Path $prefix 'toolchain'
$haveCC = @('gcc', 'clang', 'cc') | Where-Object { Get-Command $_ -ErrorAction SilentlyContinue }
$want = if ($env:ESKIU_TOOLCHAIN -eq '1') { $true } elseif ($env:ESKIU_TOOLCHAIN -eq '0') { $false }
        else { -not $haveCC -and -not (Test-Path (Join-Path $toolchain 'bin\clang.exe')) }
if ($want) {
    $tcName = "llvm-mingw-$tcVersion-ucrt-x86_64"
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ('eskiu-tc-' + [Guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        $zip = Join-Path $tmp "$tcName.zip"
        Write-Host "No C driver on PATH: downloading $tcName (about 190 MB) ..."
        Invoke-WebRequest -Uri "https://github.com/mstorsjo/llvm-mingw/releases/download/$tcVersion/$tcName.zip" -OutFile $zip -UseBasicParsing
        $actual = (Get-FileHash -Algorithm SHA256 -Path $zip).Hash.ToLower()
        if ($actual -ne $tcSha256) { Write-Error "Checksum mismatch for $tcName.zip (expected $tcSha256, got $actual)." }
        Expand-Archive -Path $zip -DestinationPath $tmp -Force
        if (Test-Path $toolchain) { Remove-Item -Recurse -Force $toolchain }
        Move-Item -Path (Join-Path $tmp $tcName) -Destination $toolchain
    } finally {
        Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
    }
    Write-Host "Installed llvm-mingw $tcVersion to $toolchain (eskiuc links with it)."
}
# The toolchain's bin holds the runtime DLLs (libc++, libunwind, winpthread) the programs
# it links load, so it goes on PATH too.
$tcBin = Join-Path $toolchain 'bin'
if (Test-Path (Join-Path $tcBin 'clang.exe')) {
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $parts = if ($userPath) { $userPath -split ';' } else { @() }
    if ($parts -notcontains $tcBin) {
        [Environment]::SetEnvironmentVariable('Path', (($parts + $tcBin) -join ';').Trim(';'), 'User')
    }
    $env:Path = "$env:Path;$tcBin"
} elseif (-not $haveCC -and -not (Test-Path (Join-Path $toolchain 'bin\clang.exe'))) {
    Write-Host 'To build programs eskiuc needs a MinGW-w64 C driver: rerun with ESKIU_TOOLCHAIN=1, or install MSYS2 (pacman -S mingw-w64-x86_64-gcc).'
}
Write-Host 'eskiuc doctor lists what each kind of build needs.'
