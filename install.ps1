<#
.SYNOPSIS
  LastEdge - one-command installer for Windows (PowerShell 5.1+). No administrator rights needed.

.DESCRIPTION
  .\install.ps1                      guided install of every package found
  .\install.ps1 -NonInteractive      same, with defaults (sim backend, dry-run)
  .\install.ps1 -Check               validate an existing install, change nothing

  Works from the monorepo / umbrella checkout (engine\ lab\ app\ next to this file) and from a single
  package checkout (this file inside engine\, lab\ or app\; sibling packages in the parent folder are
  picked up when asked for with -Components).

  Safe by default: new env files get LASTEDGE_DRY_RUN=1, BROKER_BACKEND=sim and AUTO_EXECUTE_SIGNALS=0,
  so a fresh clone can never send an order. Existing env files are NEVER modified. Re-running is safe.
  Services are not started and nothing is registered at logon: the optional commands are printed.

  If script execution is blocked:  powershell -ExecutionPolicy Bypass -File .\install.ps1

.PARAMETER Components
  engine,lab,app (default: every package found next to this script, or this package only).
.PARAMETER Python
  Python interpreter (default: py -3.12, then 3.13, 3.11, 3.10, then python on PATH).
.PARAMETER Venv
  Virtualenv folder (default: <base>\.venv).
.PARAMETER DataDir
  Runtime data/log root (default: <base>\.runtime\local).
.PARAMETER Backend
  sim | mt5 | ctrader for a NEW engine env file (default: sim).
#>
[CmdletBinding()]
param(
    [string]$Components = "",
    [string]$Python = "",
    [string]$Venv = "",
    [string]$DataDir = "",
    [ValidateSet("", "sim", "mt5", "ctrader")][string]$Backend = "",
    [int]$EnginePort = 0,
    [int]$LabPort = 0,
    [int]$AppPort = 0,
    [switch]$NonInteractive,
    [switch]$Check,
    [switch]$SkipDeps,
    [switch]$Help
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = "Stop"
$MinPy = [version]"3.10"
$RecommendedPy = "3.12"
$Here = Split-Path -Parent $MyInvocation.MyCommand.Path

if ($Help) { Get-Help $MyInvocation.MyCommand.Path -Detailed; exit 0 }
if ($Check) { $NonInteractive = $true }
try { if ([Console]::IsInputRedirected) { $NonInteractive = $true } } catch { }

$script:Errors = 0
$script:Warnings = 0
function Write-Info([string]$m) { Write-Host "  $m" }
function Write-Ok([string]$m) { Write-Host "  [ok]   $m" }
function Write-Warn2([string]$m) { Write-Host "  [warn] $m" -ForegroundColor Yellow; $script:Warnings++ }
function Write-Fail([string]$m) { Write-Host "  [FAIL] $m" -ForegroundColor Red; $script:Errors++ }
function Write-Step([string]$m) { Write-Host ""; Write-Host "== $m" }

function Read-Default([string]$question, [string]$default) {
    if ($NonInteractive) { return $default }
    $a = Read-Host "  $question [$default]"
    if ([string]::IsNullOrWhiteSpace($a)) { return $default }
    return $a.Trim()
}

# -- layout (same package markers as install.sh) --------------------------------
function Test-Pkg([string]$dir, [string]$name) {
    switch ($name) {
        "engine" { return (Test-Path (Join-Path $dir "core\broker\__init__.py")) -and (Test-Path (Join-Path $dir "main.py")) }
        "lab"    { return (Test-Path (Join-Path $dir "core\six_pillars")) -and (Test-Path (Join-Path $dir "run_validation.py")) }
        "app"    { return (Test-Path (Join-Path $dir "dashboard")) -and (Test-Path (Join-Path $dir "main.py")) -and (Test-Path (Join-Path $dir "services\clients")) }
    }
    return $false
}
$PkgNames = @{
    engine = @("engine", "lastedge-trading-engine", "LastEdge-Engine", "LastEdge-TradingEngine")
    lab    = @("lab", "lastedge-strategy-lab", "LastEdge-Lab", "LastEdge-StrategyLab")
    app    = @("app", "lastedge-app", "LastEdge-App")
}
$SelfPkg = ""
foreach ($p in @("engine", "lab", "app")) { if (Test-Pkg $Here $p) { $SelfPkg = $p } }
$Base = $Here
if ($SelfPkg) { $Mode = "single-package ($SelfPkg)"; $SearchRoot = Split-Path -Parent $Here }
else { $Mode = "monorepo / umbrella"; $SearchRoot = $Here }

function Find-Pkg([string]$name) {
    if ($SelfPkg -eq $name) { return $Here }
    foreach ($d in $PkgNames[$name]) {
        $c = Join-Path $SearchRoot $d
        if (Test-Pkg $c $name) { return (Resolve-Path $c).Path }
    }
    return ""
}

if (-not $Components) {
    if ($SelfPkg) { $Components = $SelfPkg }
    else { $Components = (@("engine", "lab", "app") | Where-Object { Find-Pkg $_ }) -join "," }
}
if (-not $Components) { Write-Host "No LastEdge package found next to $Here"; exit 1 }
$Dir = @{}
$requested = @($Components -split "," | ForEach-Object { $_.Trim() } | Where-Object { $_ })
foreach ($p in $requested) {
    if (@("engine", "lab", "app") -notcontains $p) { Write-Host "Unknown component: $p"; exit 2 }
    $d = Find-Pkg $p
    if (-not $d) { Write-Host "Component '$p' not found (looked for: $($PkgNames[$p] -join ', ') in $SearchRoot)"; exit 1 }
    $Dir[$p] = $d
}
function Test-Has([string]$p) { return $Dir.ContainsKey($p) }
if (Test-Has "engine") { $EngineDirFound = $Dir["engine"] } else { $EngineDirFound = Find-Pkg "engine" }
if (Test-Has "lab") { $LabDirFound = $Dir["lab"] } else { $LabDirFound = Find-Pkg "lab" }

if (-not $Venv) { $Venv = Join-Path $Base ".venv" }
if (-not $DataDir) { $DataDir = Join-Path $Base ".runtime\local" }
$VPy = Join-Path $Venv "Scripts\python.exe"

Write-Host "LastEdge installer - $Mode"
Write-Host "  base: $Base"
Write-Host "  components: $($requested -join ',')"
if ($Check) { Write-Host "  mode: -Check (read-only)" }

# -- native calls (PowerShell 5.1: stderr of a native exe must not become a terminating error) ----------
function Invoke-Native([string]$exe, [string[]]$arguments) {
    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        $out = & $exe @arguments 2>&1 | ForEach-Object { "$_" }
        return @{ Code = $LASTEXITCODE; Out = (@($out) -join "`n") }
    } catch {
        return @{ Code = 1; Out = "$_" }
    } finally { $ErrorActionPreference = $old }
}

function Get-PyVersion([string]$exe) {
    $r = Invoke-Native $exe @("-c", "import sys; print('%d.%d' % sys.version_info[:2])")
    if ($r.Code -ne 0) { return $null }
    try { return [version]($r.Out.Trim().Split("`n")[-1].Trim()) } catch { return $null }
}

function Find-Python {
    if ($Python) { return $Python }
    $launcher = Get-Command py -ErrorAction SilentlyContinue
    if ($launcher) {
        foreach ($v in @("3.12", "3.13", "3.11", "3.10")) {
            $r = Invoke-Native $launcher.Source @("-$v", "-c", "import sys; print(sys.executable)")
            if ($r.Code -eq 0) { return $r.Out.Trim().Split("`n")[-1].Trim() }
        }
    }
    foreach ($name in @("python", "python3")) {
        $c = Get-Command $name -ErrorAction SilentlyContinue
        if ($c -and ($c.Source -notlike "*\WindowsApps\*")) {
            $ver = Get-PyVersion $c.Source
            if ($ver -and $ver -ge $MinPy) { return $c.Source }
        }
    }
    return ""
}

# -- Python ---------------------------------------------------------------------
Write-Step "Python"
if ($Check) {
    if (Test-Path $VPy) {
        $ver = Get-PyVersion $VPy
        if ($ver -and $ver -ge $MinPy) { Write-Ok "virtualenv $Venv (Python $ver)" } else { Write-Fail "virtualenv Python $ver < $MinPy" }
    } else { Write-Fail "no virtualenv at $Venv (run .\install.ps1 first)" }
} else {
    $Py = Find-Python
    $ver = $null
    if ($Py) { $ver = Get-PyVersion $Py }
    if (-not $ver -or $ver -lt $MinPy) {
        Write-Fail "no Python >= $MinPy found (recommended: $RecommendedPy, the CI version)"
        Write-Info "Install it per user (no admin): winget install -e --id Python.Python.$RecommendedPy --scope user"
        Write-Info "or from https://www.python.org/downloads/windows/ (untick 'for all users')."
        exit 1
    }
    Write-Ok "interpreter $Py (Python $ver)"
    $vs = "$($ver.Major).$($ver.Minor)"
    if ($vs -ne $RecommendedPy) {
        if (@("3.10", "3.11", "3.13") -contains $vs) { Write-Warn2 "Python $vs should work, but CI tests $RecommendedPy" }
        else { Write-Warn2 "Python $vs is newer than the tested $RecommendedPy; some wheels (e.g. MetaTrader5) may be missing" }
    }
    if (-not (Test-Path $VPy)) {
        Write-Info "creating virtualenv $Venv"
        $r = Invoke-Native $Py @("-m", "venv", $Venv)
        if ($r.Code -ne 0) { Write-Fail "python -m venv failed: $($r.Out)"; exit 1 }
    }
    Write-Ok "virtualenv $Venv (Python $(Get-PyVersion $VPy))"
}

# -- dependencies ---------------------------------------------------------------
if (-not $Check -and -not $SkipDeps) {
    Write-Step "Dependencies"
    $r = Invoke-Native $VPy @("-m", "pip", "install", "--disable-pip-version-check", "-q", "--upgrade", "pip")
    if ($r.Code -ne 0) { Write-Warn2 "pip self-upgrade failed (continuing)" }
    foreach ($p in @("engine", "lab", "app")) {
        if (-not (Test-Has $p)) { continue }
        Write-Info "pip install -r $p\requirements.txt"
        $r = Invoke-Native $VPy @("-m", "pip", "install", "--disable-pip-version-check", "-q", "-r", (Join-Path $Dir[$p] "requirements.txt"))
        if ($r.Code -ne 0) { Write-Host $r.Out; Write-Fail "$p requirements"; exit 1 }
        Write-Ok "$p requirements"
    }
}

# -- configuration --------------------------------------------------------------
$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-EnvValue([string]$file, [string]$key) {
    if (-not (Test-Path $file)) { return "" }
    foreach ($line in [System.IO.File]::ReadAllLines($file)) {
        if ($line.StartsWith("$key=")) { return $line.Substring($key.Length + 1).Trim() }
    }
    return ""
}

function Set-EnvValue([string]$file, [string]$key, [string]$value) {
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.AddRange([string[]][System.IO.File]::ReadAllLines($file))
    $done = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i].StartsWith("$key=") -or ($lines[$i] -match ("^#\s*" + [regex]::Escape($key) + "="))) {
            $lines[$i] = "$key=$value"; $done = $true; break
        }
    }
    if (-not $done) { $lines.Add("$key=$value") }
    [System.IO.File]::WriteAllLines($file, $lines, $Utf8NoBom)
}

function Protect-File([string]$file) {
    # Windows equivalent of chmod 600: current user only, no inherited ACEs (no admin needed).
    $r = Invoke-Native "icacls.exe" @($file, "/inheritance:r", "/grant:r", "$($env:USERNAME):(M)")
    return ($r.Code -eq 0)
}

function New-EnvFile([string]$p) {
    $d = $Dir[$p]
    $f = Join-Path $d ".env"
    if (Test-Path $f) { Write-Ok "$p\.env exists (left untouched)"; return "" }
    $ex = Join-Path $d ".env.example"
    if (-not (Test-Path $ex)) { Write-Warn2 "$p\.env.example missing; no env file created"; return "" }
    [System.IO.File]::WriteAllLines($f, [string[]][System.IO.File]::ReadAllLines($ex), $Utf8NoBom)
    if (-not (Protect-File $f)) { Write-Warn2 "could not restrict the ACL of $f" }
    return $f
}

if (-not $Check) {
    Write-Step "Configuration"
    if (-not $Backend) { $Backend = "sim" }
    $Backend = Read-Default "Broker backend for a new engine env file (sim | mt5 | ctrader)" $Backend
    if (@("sim", "mt5", "ctrader") -notcontains $Backend) { Write-Host "Invalid backend: $Backend"; exit 2 }
    if ($EnginePort -le 0) { $EnginePort = 8081 }
    if ($LabPort -le 0) { $LabPort = 8082 }
    if ($AppPort -le 0) { $AppPort = 8080 }
    if (Test-Has "engine") { $EnginePort = [int](Read-Default "Trading Engine API port" "$EnginePort") }
    if (Test-Has "lab") { $LabPort = [int](Read-Default "Strategy Lab API port" "$LabPort") }
    if (Test-Has "app") { $AppPort = [int](Read-Default "App dashboard port" "$AppPort") }

    # One internal token shared by engine, lab and app: reuse an existing one, else generate. Never printed.
    $Token = ""
    foreach ($p in @("engine", "lab", "app")) {
        if (-not (Test-Has $p)) { continue }
        $t = Get-EnvValue (Join-Path $Dir[$p] ".env") "LASTEDGE_INTERNAL_TOKEN"
        if ($t) { $Token = $t; break }
    }
    if (-not $Token) {
        $r = Invoke-Native $VPy @("-c", "import secrets; print(secrets.token_urlsafe(32))")
        $Token = $r.Out.Trim()
    }

    New-Item -ItemType Directory -Force -Path (Join-Path $DataDir "logs") | Out-Null

    if (Test-Has "engine") {
        $f = New-EnvFile "engine"
        if ($f) {
            Set-EnvValue $f "BROKER_BACKEND" $Backend
            Set-EnvValue $f "LASTEDGE_DRY_RUN" "1"
            Set-EnvValue $f "AUTO_EXECUTE_SIGNALS" "0"
            Set-EnvValue $f "TRADING_API_HOST" "127.0.0.1"
            Set-EnvValue $f "TRADING_API_PORT" "$EnginePort"
            Set-EnvValue $f "LASTEDGE_INTERNAL_TOKEN" $Token
            Set-EnvValue $f "LASTEDGE_DATA_DIR" (Join-Path $DataDir "engine")
            if ($Backend -eq "sim") {
                if ($LabDirFound) { $sim = Join-Path $LabDirFound "data\historical" } else { $sim = Join-Path $DataDir "parquet" }
                New-Item -ItemType Directory -Force -Path $sim | Out-Null
                Set-EnvValue $f "SIM_DATA_DIR" $sim
            }
            Write-Ok "engine\.env created (backend=$Backend, LASTEDGE_DRY_RUN=1, AUTO_EXECUTE_SIGNALS=0, user-only ACL)"
        }
    }
    if (Test-Has "lab") {
        $f = New-EnvFile "lab"
        if ($f) {
            Set-EnvValue $f "RESEARCH_API_HOST" "127.0.0.1"
            Set-EnvValue $f "RESEARCH_API_PORT" "$LabPort"
            Set-EnvValue $f "LASTEDGE_INTERNAL_TOKEN" $Token
            Write-Ok "lab\.env created (port $LabPort, user-only ACL)"
        }
    }
    if (Test-Has "app") {
        $f = New-EnvFile "app"
        if ($f) {
            Set-EnvValue $f "APP_HOST" "127.0.0.1"
            Set-EnvValue $f "APP_PORT" "$AppPort"
            Set-EnvValue $f "TRADING_ENGINE_URL" "http://127.0.0.1:$EnginePort"
            Set-EnvValue $f "STRATEGY_LAB_URL" "http://127.0.0.1:$LabPort"
            Set-EnvValue $f "LASTEDGE_INTERNAL_TOKEN" $Token
            Set-EnvValue $f "LASTEDGE_APP_DATA_DIR" (Join-Path $DataDir "app")
            Set-EnvValue $f "ACTIVATE_TELEGRAM_BOT" "off"
            Set-EnvValue $f "ACTIVATE_DISCORD_BOT" "off"
            if ($LabDirFound -and ((Join-Path (Split-Path -Parent $Dir["app"]) "lab") -ne $LabDirFound)) {
                Set-EnvValue $f "LASTEDGE_LAB_DIR" $LabDirFound
            }
            Write-Ok "app\.env created (port $AppPort, bots off, user-only ACL)"
        }
    }
    foreach ($p in @($Dir.Keys)) { New-Item -ItemType Directory -Force -Path (Join-Path $DataDir $p) | Out-Null }
    Write-Ok "data and log dirs under $DataDir"
}

# -- validation (always runs; it is all that -Check does) -----------------------
Write-Step "Validation"
$Smoke = @{
    engine = "import core.paths, core.broker, core.signal_gate, services.strategy_loader"
    lab    = "import core.six_pillars, services.data_loader, core.engine_gate as g; g.engine_dir()"
    app    = "import services.dashboard_server, services.clients.trading_client, services.clients.research_client"
}
if (Test-Path $VPy) {
    $saved = @{ D = $env:LASTEDGE_DRY_RUN; E = $env:LASTEDGE_ENGINE_DIR; B = $env:PYTHONDONTWRITEBYTECODE }
    try {
        $env:LASTEDGE_DRY_RUN = "1"
        $env:PYTHONDONTWRITEBYTECODE = "1"
        foreach ($p in @("engine", "lab", "app")) {
            if (-not (Test-Has $p)) { continue }
            Push-Location $Dir[$p]
            try { $r = Invoke-Native $VPy @("-c", $Smoke[$p]) } finally { Pop-Location }
            if ($r.Code -eq 0) { Write-Ok "$p imports" } else { Write-Fail "$p imports: $($r.Out.Trim().Split("`n")[-1])" }
        }
    } finally {
        $env:LASTEDGE_DRY_RUN = $saved.D; $env:LASTEDGE_ENGINE_DIR = $saved.E; $env:PYTHONDONTWRITEBYTECODE = $saved.B
    }
}
$tokens = @()
foreach ($p in @("engine", "lab", "app")) {
    if (-not (Test-Has $p)) { continue }
    $f = Join-Path $Dir[$p] ".env"
    if (-not (Test-Path $f)) { Write-Fail "$p\.env missing (run .\install.ps1)"; continue }
    Write-Ok "$p\.env present"
    $t = Get-EnvValue $f "LASTEDGE_INTERNAL_TOKEN"
    if (-not $t) { Write-Warn2 "${p}: LASTEDGE_INTERNAL_TOKEN is empty (API open on localhost)" }
    $tokens += $t
}
if (@($tokens | Select-Object -Unique).Count -gt 1) { Write-Fail "LASTEDGE_INTERNAL_TOKEN differs between components (must be identical)" }
$tokens = $null
if ((Test-Has "engine") -and (Test-Path (Join-Path $Dir["engine"] ".env"))) {
    $f = Join-Path $Dir["engine"] ".env"
    $dr = Get-EnvValue $f "LASTEDGE_DRY_RUN"; $be = Get-EnvValue $f "BROKER_BACKEND"; $ae = Get-EnvValue $f "AUTO_EXECUTE_SIGNALS"
    if (-not $be) { $be = "mt5" }
    if (@("1", "true", "yes", "on") -contains $dr.ToLower()) { Write-Ok "engine LASTEDGE_DRY_RUN=$dr (orders are logged, never sent)" }
    else { Write-Warn2 "engine LASTEDGE_DRY_RUN is off: orders CAN reach the broker (backend=$be, AUTO_EXECUTE_SIGNALS=$ae)" }
    if ($be -eq "sim") {
        $sd = Get-EnvValue $f "SIM_DATA_DIR"
        if (-not $sd) { Write-Fail "BROKER_BACKEND=sim needs SIM_DATA_DIR" }
        elseif (-not (Get-ChildItem -Path $sd -Filter *.parquet -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1)) {
            Write-Warn2 "SIM_DATA_DIR $sd has no <SYMBOL>\<TF>.parquet yet (see next steps)"
        }
    }
}

# -- next steps -----------------------------------------------------------------
if (-not $Check) {
    Write-Step "Next steps"
    Write-Info "Activate:  $Venv\Scripts\Activate.ps1"
    if (Test-Has "lab") {
        Write-Info "Market data (sim backend and backtests): $($Dir['lab'])\docs\DATA.md, e.g."
        Write-Info "    cd $($Dir['lab']); & '$VPy' scripts\download_binance_klines.py --help"
    }
    if (Test-Has "engine") { Write-Info "Engine (foreground):  cd $($Dir['engine']); & '$VPy' main.py" }
    if (Test-Has "lab") { Write-Info "Lab API (foreground): cd $($Dir['lab']); & '$VPy' services\api_server.py" }
    if (Test-Has "app") { Write-Info "App (foreground):     cd $($Dir['app']); & '$VPy' main.py   -> http://127.0.0.1:$AppPort" }
    Write-Info "Secrets (broker, Telegram, Discord, dashboard PIN) go in each package's .env, never in git."
    Write-Info "Orders stay simulated until YOU remove LASTEDGE_DRY_RUN=1 from the engine .env and set"
    Write-Info "AUTO_EXECUTE_SIGNALS=1 on purpose - validate a strategy first (lab\docs\STRATEGY_RESEARCH_PROTOCOL.md)."
    if (Test-Has "engine") {
        Write-Info "Optional, start at logon (NOT done by this script; review before running):"
        Write-Info "  pm2 (npm i -g pm2):  cd $($Dir['engine']); pm2 start '$VPy' --name lastedge-engine -- main.py; pm2 save"
        Write-Info "  or a per-user scheduled task:"
        Write-Info "    `$a = New-ScheduledTaskAction -Execute '$VPy' -Argument 'main.py' -WorkingDirectory '$($Dir['engine'])'"
        Write-Info "    Register-ScheduledTask -TaskName LastEdgeEngine -Action `$a -Trigger (New-ScheduledTaskTrigger -AtLogOn -User `$env:USERNAME)"
    }
    Write-Info "Re-check any time: .\install.ps1 -Check"
}
$result = "OK"
if ($script:Errors -gt 0) { $result = "FAILED" }
Write-Host ""
Write-Host "${result}: $($script:Errors) error(s), $($script:Warnings) warning(s)"
if ($script:Errors -gt 0) { exit 1 }
exit 0
