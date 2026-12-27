# Prepares the isolated environment (only when needed) and starts launcher\run.py.
# ASCII only: Windows PowerShell 5.1 misreads UTF-8 scripts without a BOM.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$clock = [Diagnostics.Stopwatch]::StartNew()

$PythonVersion = '3.10.11'
$UvVersion = '0.14.0'
$UvSha256 = '4599e5fcab7f4eb1c1524c2ead0a95f825971b5d32015cdc22477193b4b7e27f'
$RepairCode = 20   # run.py: a dependency is missing or broken

$Root = Split-Path -Parent $PSScriptRoot
$Runtime = Join-Path $Root '.runtime'
$Logs = Join-Path $Root 'logs'
$Uv = Join-Path $Runtime "uv-$UvVersion\uv.exe"
$Venv = Join-Path $Runtime 'venv'
$Python = Join-Path $Venv 'Scripts\python.exe'
$Stamp = Join-Path $Runtime 'installed.txt'
# An installed NVIDIA driver provides nvcuda.dll. Other computers get the much smaller CPU build.
$Backend = if (Test-Path "$env:SystemRoot\System32\nvcuda.dll") { 'cu124' } else { 'cpu' }
$NeededGB = if ($Backend -eq 'cpu') { 4 } else { 12 }
$LockFile = Join-Path $PSScriptRoot "requirements-$Backend.lock"
$SetupLog = Join-Path $Logs 'setup.log'

function Write-Log([string]$Text, [string]$Color = 'Gray') {
    Write-Host $Text -ForegroundColor $Color
    Add-Content -LiteralPath $SetupLog -Encoding UTF8 -Value ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $Text)
}

function Invoke-Uv([string[]]$UvArgs) {
    # PowerShell 5.1 turns redirected stderr into errors, so relax the preference here.
    $ErrorActionPreference = 'Continue'
    & $Uv @UvArgs 2>&1 | ForEach-Object { Write-Log "  $_" }
    if ($LASTEXITCODE -ne 0) {
        throw "uv $($UvArgs[0]) failed (code $LASTEXITCODE). Check the internet connection and free disk space, then run RUN.bat again; finished downloads are reused."
    }
}

function Install-Uv {
    if (Test-Path -LiteralPath $Uv) { return }
    Write-Log "Downloading uv $UvVersion ..."
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $zip = Join-Path $Runtime 'uv.zip'
    $tmp = Join-Path $Runtime 'uv-partial'
    Invoke-WebRequest -UseBasicParsing "https://github.com/astral-sh/uv/releases/download/$UvVersion/uv-x86_64-pc-windows-msvc.zip" -OutFile $zip
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $UvSha256) { throw 'The uv download is corrupt (checksum mismatch). Run RUN.bat again.' }
    Expand-Archive -LiteralPath $zip -DestinationPath $tmp -Force
    New-Item -ItemType Directory -Force (Split-Path $Uv) | Out-Null
    Move-Item -LiteralPath (Join-Path $tmp 'uv.exe') -Destination $Uv -Force
    Remove-Item -LiteralPath $zip, $tmp -Recurse -Force
}

function Install-Environment([string]$Wanted, [switch]$Reinstall) {
    $previous = if (Test-Path -LiteralPath $Stamp) { @(Get-Content -LiteralPath $Stamp -Encoding UTF8) } else { @() }
    # The stamp exists only while the environment is known to be complete.
    if ($previous) { Remove-Item -LiteralPath $Stamp }
    $free = (New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($Root))).AvailableFreeSpace / 1GB
    if (-not (Test-Path -LiteralPath $Python) -and $free -lt $NeededGB) { throw ("Only {0:N1} GB free on this drive; setup needs about {1} GB." -f $free, $NeededGB) }
    Install-Uv

    # A venv stores absolute paths, so rebuild it if the project folder was moved.
    $moved = $previous.Count -ge 3 -and $previous[2] -ne $Root
    $works = $false
    if (-not $moved -and (Test-Path -LiteralPath $Python)) {
        $ErrorActionPreference = 'Continue'
        $works = "$(& $Python -c 'import platform; print(platform.python_version())' 2>$null)" -eq $PythonVersion
        $ErrorActionPreference = 'Stop'
    }
    if (-not $works) {
        Write-Log "Creating an isolated Python $PythonVersion environment ..."
        Invoke-Uv @('venv', '--clear', '--python', $PythonVersion, $Venv)
    }
    Write-Log 'Installing missing packages (the first time is a large download; please wait) ...'
    $sync = @('pip', 'sync', $LockFile, '--python', $Python, '--torch-backend', $Backend, '--only-binary', ':all:', '--require-hashes')
    if ($Reinstall) { $sync += '--reinstall' }
    Invoke-Uv $sync
    Set-Content -LiteralPath $Stamp -Encoding UTF8 -Value $Wanted
}

$guard = $null
$code = 1
try {
    New-Item -ItemType Directory -Force $Runtime, $Logs | Out-Null
    foreach ($dir in $Runtime, $Logs) {
        $ignore = Join-Path $dir '.gitignore'
        if (-not (Test-Path -LiteralPath $ignore)) { Set-Content -LiteralPath $ignore -Value '*' -Encoding ASCII }
    }
    # Windows releases this handle even after a crash, so the guard never goes stale.
    try { $guard = [IO.File]::Open((Join-Path $Runtime 'running.lock'), 'OpenOrCreate', 'ReadWrite', 'None') }
    catch [IO.IOException] {
        Write-Host 'Dist-Tracker is already running from this folder. Wait for it to finish or close its window.' -ForegroundColor Yellow
        exit 3
    }
    Write-Log "=== Start ($Backend packages)"
    if (-not [Environment]::Is64BitOperatingSystem -or $env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { throw 'A 64-bit x86 edition of Windows is required.' }
    if (-not (Test-Path -LiteralPath $LockFile)) { throw "A project file is missing: $LockFile" }
    if (-not (Test-Path "$env:SystemRoot\System32\mfplat.dll")) { throw 'This Windows N edition lacks media support. Install "Media Feature Pack" from Settings > Optional features, restart, and run again.' }

    # Everything uv does stays in .runtime: no PATH, registry or user-profile changes.
    $env:UV_CACHE_DIR = Join-Path $Runtime 'cache'
    $env:UV_PYTHON_INSTALL_DIR = Join-Path $Runtime 'python'
    $env:UV_PYTHON_PREFERENCE = 'only-managed'
    $env:UV_PYTHON_INSTALL_BIN = '0'
    $env:UV_PYTHON_INSTALL_REGISTRY = '0'
    $env:UV_NO_CONFIG = '1'
    $env:VIRTUAL_ENV = $null
    $env:PYTHONHOME = $null
    $env:PYTHONPATH = $null
    $env:PYTHONNOUSERSITE = '1'
    $env:PYTHONUTF8 = '1'
    $env:PYTHONPYCACHEPREFIX = Join-Path $Runtime 'pycache'

    $wanted = "$((Get-FileHash -LiteralPath $LockFile -Algorithm SHA256).Hash)`n$PythonVersion`n$Root"
    $current = if (Test-Path -LiteralPath $Stamp) { (Get-Content -LiteralPath $Stamp -Encoding UTF8) -join "`n" } else { '' }
    if ($current -eq $wanted -and (Test-Path -LiteralPath $Python)) {
        Write-Log 'Environment is ready; nothing to install.' 'Green'
    } else {
        Install-Environment $wanted
        Write-Log ("Setup finished in {0:N1} s." -f $clock.Elapsed.TotalSeconds) 'Green'
    }

    $run = Join-Path $PSScriptRoot 'run.py'
    $env:LAUNCHER_SETUP_SECONDS = $clock.Elapsed.TotalSeconds.ToString([Globalization.CultureInfo]::InvariantCulture)
    & $Python $run
    $code = $LASTEXITCODE
    if ($code -eq $RepairCode) {
        Write-Log 'A package is damaged; repairing the environment once ...' 'Yellow'
        Install-Environment $wanted -Reinstall
        & $Python $run
        $code = $LASTEXITCODE
        if ($code -eq $RepairCode) { throw 'A required library cannot be loaded even after a repair. See the newest file in the logs folder.' }
    }
    Write-Log "=== End: exit code $code"
} catch {
    $code = 1
    $message = "ERROR: $($_.Exception.Message)"
    try { Write-Log $message 'Red' } catch { Write-Host $message -ForegroundColor Red }
} finally {
    if ($guard) { $guard.Dispose() }
}
exit $code
