#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$Version = 'latest',
    [string]$InstallDir = '',
    [switch]$FromSource,
    [switch]$NoPathUpdate
)

& {
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'
    $repo = 'https://github.com/nyaaarc/kicad-blood'
    $bloodVersion = '0.0.22'
    $asset = 'kicad-blood-windows-x86_64.zip'

    function Install-Release {
        $base = if ($Version -ceq 'latest') { "$repo/releases/latest/download" }
                else { "$repo/releases/download/$Version" }
        $archive = Join-Path $temp $asset
        $sums = Join-Path $temp 'SHA256SUMS.txt'
        try {
            Invoke-WebRequest -UseBasicParsing -Uri "$base/$asset" -OutFile $archive
        } catch {
            if ($_.Exception.Response.StatusCode -eq 404) { return $false }
            throw
        }

        Invoke-WebRequest -UseBasicParsing -Uri "$base/SHA256SUMS.txt" -OutFile $sums
        $pattern = '^([0-9a-fA-F]{64})[ \t]+\*?' + [regex]::Escape($asset) + '$'
        $hashes = @(foreach ($line in Get-Content -LiteralPath $sums) {
            if ($line -cmatch $pattern) { $Matches[1] }
        })
        if ($hashes.Count -ne 1 -or (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne $hashes[0]) {
            throw "Missing, ambiguous or incorrect SHA-256 for $asset."
        }

        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $zip = [IO.Compression.ZipFile]::OpenRead($archive)
        try {
            # Only accept one root file. Never use archive paths as destinations.
            if ($zip.Entries.Count -ne 1 -or $zip.Entries[0].FullName -cne 'kicad-blood.exe') {
                throw 'Unsafe or unexpected ZIP contents. Expected only kicad-blood.exe.'
            }
            $staged = Join-Path $temp 'kicad-blood.exe'
            [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.Entries[0], $staged)
        } finally {
            $zip.Dispose()
        }
        Copy-Item -LiteralPath $staged -Destination $exe -Force
        return $true
    }

    function Find-Checkout {
        $dir = Get-Item -LiteralPath $PWD.Path
        while ($dir) {
            $manifest = Join-Path $dir.FullName 'package.blood'
            if ((Test-Path -LiteralPath (Join-Path $dir.FullName 'workspace.blood')) -and
                (Test-Path -LiteralPath $manifest) -and
                (Select-String -LiteralPath $manifest -Pattern '^\s*name:\s*"kicad-blood"' -Quiet)) {
                return $dir.FullName
            }
            $dir = $dir.Parent
        }
    }

    function Install-Source {
        $env:Path = "$env:LOCALAPPDATA\Programs\Blood\bin;$env:LOCALAPPDATA\Programs\LLVM\bin;$env:Path"
        if (!(Get-Command blood -CommandType Application -ErrorAction SilentlyContinue)) {
            $installer = Join-Path $temp 'install.ps1'
            Invoke-WebRequest -UseBasicParsing -OutFile $installer -Uri "https://raw.githubusercontent.com/anomalyco/blood/v$bloodVersion/tools/install/install.ps1"
            & $installer -Version $bloodVersion -NoPathUpdate
            if (!(Get-Command blood -CommandType Application -ErrorAction SilentlyContinue)) {
                throw 'Blood installation failed.'
            }
        }

        # An explicit tag must never silently build an unrelated local revision.
        $source = if ($Version -ceq 'latest') { Find-Checkout }
        if (!$source) {
            $source = Join-Path $temp 'src'
            $options = @('clone', '--depth', '1')
            if ($Version -cne 'latest') { $options += @('--branch', $Version) }
            git @options "$repo.git" $source
            if ($LASTEXITCODE -ne 0) { throw 'Could not clone kicad-blood.' }
            if ($Version -cne 'latest') {
                git -C $source show-ref --verify --quiet "refs/tags/$Version"
                if ($LASTEXITCODE -ne 0) { throw "No such release tag: $Version" }
            }
        }
        Write-Host "Building kicad-blood from $source"
        Push-Location -LiteralPath $source
        try {
            blood build --release -o $exe
            if ($LASTEXITCODE -ne 0) {
                throw 'Build failed. Check LLVM, Visual Studio C++ Build Tools and the Windows SDK.'
            }
        } finally {
            Pop-Location
        }
    }

    function Test-PathEntry([string]$Value) {
        foreach ($entry in $Value.Split(';')) {
            if ([Environment]::ExpandEnvironmentVariables($entry.Trim().Trim('"')).TrimEnd('\') -eq $bin.TrimEnd('\')) {
                return $true
            }
        }
        return $false
    }

    function Add-UserPath {
        $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment')
        try {
            $raw = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            if (Test-PathEntry $raw) { return }
            if ($raw -and !$raw.EndsWith(';')) { $raw += ';' }
            $key.SetValue('Path', $raw + $bin, [Microsoft.Win32.RegistryValueKind]::ExpandString)
        } finally {
            $key.Dispose()
        }
        if (!('KicadBlood.EnvironmentChange' -as [type])) {
            Add-Type -Namespace KicadBlood -Name EnvironmentChange -MemberDefinition @"
[System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
public static extern System.IntPtr SendMessageTimeout(System.IntPtr hwnd, uint msg, System.UIntPtr wParam,
    string lParam, uint flags, uint timeout, out System.UIntPtr result);
"@
        }
        $result = [UIntPtr]::Zero
        [void][KicadBlood.EnvironmentChange]::SendMessageTimeout(
            [IntPtr]0xffff, 0x001a, [UIntPtr]::Zero, 'Environment', 2, 2000, [ref]$result)
    }

    if ($Version -cnotmatch '\A[A-Za-z0-9][A-Za-z0-9._+-]*\z') { throw 'Expected a release tag or latest.' }
    if (!$InstallDir) { $InstallDir = Join-Path $env:LOCALAPPDATA 'Programs\kicad-blood\bin' }
    $bin = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($InstallDir)
    if ($bin.Contains(';')) { throw 'InstallDir cannot contain a semicolon.' }
    [void][IO.Directory]::CreateDirectory($bin)
    $exe = Join-Path $bin 'kicad-blood.exe'
    $temp = Join-Path ([IO.Path]::GetTempPath()) ("kb-" + [guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Path $temp)
    $originalPath = $env:Path
    $originalTls = [Net.ServicePointManager]::SecurityProtocol
    try {
        [Net.ServicePointManager]::SecurityProtocol = $originalTls -bor [Net.SecurityProtocolType]::Tls12
        if ($FromSource -or !(Install-Release)) { Install-Source }
    } finally {
        $env:Path = $originalPath
        [Net.ServicePointManager]::SecurityProtocol = $originalTls
        Remove-Item -LiteralPath $temp -Recurse -Force
    }

    & $exe --version
    if ($LASTEXITCODE -ne 0) { throw "Smoke test failed: $exe --version" }
    Write-Host "Installed $exe"
    if (!$NoPathUpdate) {
        Add-UserPath
        if (!(Test-PathEntry $env:Path)) { $env:Path = "$bin;$env:Path" }
    } elseif (!(Test-PathEntry $env:Path)) {
        Write-Host ("For this session: `$env:Path = '" + $bin.Replace("'", "''") + ";' + `$env:Path")
    }
    Write-Host 'Next: kicad-blood mcp serve'
}
