#!/usr/bin/env bash
# =============================================================================
# LastEdge — one-command installer (Linux; Debian/Ubuntu first). No root needed.
#
#   ./install.sh                         guided install of every package found
#   ./install.sh --non-interactive       same, with defaults (sim backend, dry-run)
#   ./install.sh --check                 validate an existing install, change nothing
#   ./install.sh --help
#
# Works from the monorepo / umbrella checkout (engine/ lab/ app/ next to this file)
# and from a single package checkout (this file inside engine/, lab/ or app/;
# sibling packages in the parent folder are picked up when asked for).
#
# Safe by default: new env files get LASTEDGE_DRY_RUN=1, BROKER_BACKEND=sim and
# AUTO_EXECUTE_SIGNALS=0, so a fresh clone can never send an order. Existing env
# files are NEVER modified. Re-running is safe (idempotent).
# Services are not started and nothing is registered at boot: next steps are printed.
# =============================================================================
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MIN_PY="3.10"
RECOMMENDED_PY="3.12"

# ── options ───────────────────────────────────────────────────────────────────
COMPONENTS=""
VENV=""
PYTHON_BIN="${PYTHON:-}"
BACKEND=""
ENGINE_PORT=""
LAB_PORT=""
APP_PORT=""
DATA_ROOT=""
INTERACTIVE=1
CHECK_ONLY=0
SKIP_DEPS=0
WITH_APT=0

usage() {
    cat <<'EOF'
Usage: ./install.sh [options]

  --components LIST    engine,lab,app (default: every package found next to this script,
                       or this package only in a single-package checkout)
  --python EXE         Python interpreter (default: first of python3.12, 3.13, 3.11, 3.10, python3)
  --venv DIR           virtualenv (default: <base>/.venv)
  --data-dir DIR       runtime data/log root (default: <base>/.runtime/local)
  --backend NAME       sim | mt5 | ctrader for NEW engine env files (default: sim)
  --engine-port N      Trading Engine API port (default 8081)
  --lab-port N         Strategy Lab API port (default 8082)
  --app-port N         App dashboard port (default 8080)
  --non-interactive    no prompts, defaults for everything not given (alias: -y)
  --check              validate an existing install (venv, imports, env files, safety flags)
  --skip-deps          do not run pip (env files / dirs / validation only)
  --apt                show the apt-get command for missing system packages and, after
                       confirmation (interactive only), run it with sudo
  -h, --help           this help
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --components) COMPONENTS="${2:?}"; shift 2 ;;
        --python) PYTHON_BIN="${2:?}"; shift 2 ;;
        --venv) VENV="${2:?}"; shift 2 ;;
        --data-dir) DATA_ROOT="${2:?}"; shift 2 ;;
        --backend) BACKEND="${2:?}"; shift 2 ;;
        --engine-port) ENGINE_PORT="${2:?}"; shift 2 ;;
        --lab-port) LAB_PORT="${2:?}"; shift 2 ;;
        --app-port) APP_PORT="${2:?}"; shift 2 ;;
        --non-interactive|-y) INTERACTIVE=0; shift ;;
        --check) CHECK_ONLY=1; INTERACTIVE=0; shift ;;
        --skip-deps) SKIP_DEPS=1; shift ;;
        --apt) WITH_APT=1; shift ;;
        -h|--help) usage; exit 0 ;;
        *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
done
[ -t 0 ] || INTERACTIVE=0

ERRORS=0
WARNINGS=0
info()  { printf '  %s\n' "$*"; }
ok()    { printf '  [ok]   %s\n' "$*"; }
warn()  { printf '  [warn] %s\n' "$*"; WARNINGS=$((WARNINGS + 1)); }
fail()  { printf '  [FAIL] %s\n' "$*"; ERRORS=$((ERRORS + 1)); }
step()  { printf '\n== %s\n' "$*"; }

ask() {   # ask VAR "question" default
    local __var="$1" __q="$2" __def="$3" __ans=""
    if [ "$INTERACTIVE" = 1 ]; then
        read -r -p "  $__q [$__def]: " __ans || true
    fi
    printf -v "$__var" '%s' "${__ans:-$__def}"
}

# ── layout ────────────────────────────────────────────────────────────────────
# Package markers (same rules in install.ps1).
is_pkg() {  # is_pkg DIR NAME
    case "$2" in
        engine) [ -f "$1/core/broker/__init__.py" ] && [ -f "$1/main.py" ] ;;
        lab)    [ -d "$1/core/six_pillars" ] && [ -f "$1/run_validation.py" ] ;;
        app)    [ -d "$1/dashboard" ] && [ -f "$1/main.py" ] && [ -d "$1/services/clients" ] ;;
        *) return 1 ;;
    esac
}

# Folder names of each package (monorepo name first, then public repository names).
pkg_names() {
    case "$1" in
        engine) echo "engine lastedge-trading-engine LastEdge-Engine LastEdge-TradingEngine" ;;
        lab)    echo "lab lastedge-strategy-lab LastEdge-Lab LastEdge-StrategyLab" ;;
        app)    echo "app lastedge-app LastEdge-App" ;;
    esac
}

SELF_PKG=""
for p in engine lab app; do
    if is_pkg "$HERE" "$p"; then SELF_PKG="$p"; fi
done
BASE="$HERE"
if [ -n "$SELF_PKG" ]; then
    MODE="single-package ($SELF_PKG)"
    SEARCH_ROOT="$(cd "$HERE/.." && pwd)"
else
    MODE="monorepo / umbrella"
    SEARCH_ROOT="$HERE"
fi

find_pkg() {  # find_pkg NAME -> prints the package dir, or nothing
    local name="$1" d
    if [ "$SELF_PKG" = "$name" ]; then echo "$HERE"; return 0; fi
    for d in $(pkg_names "$name"); do
        if is_pkg "$SEARCH_ROOT/$d" "$name"; then (cd "$SEARCH_ROOT/$d" && pwd); return 0; fi
    done
    return 0
}

if [ -z "$COMPONENTS" ]; then
    if [ -n "$SELF_PKG" ]; then
        COMPONENTS="$SELF_PKG"
    else
        for p in engine lab app; do
            if [ -n "$(find_pkg "$p")" ]; then COMPONENTS="${COMPONENTS:+$COMPONENTS,}$p"; fi
        done
    fi
fi
[ -n "$COMPONENTS" ] || { echo "No LastEdge package found next to $HERE" >&2; exit 1; }

declare -A DIR=()
for p in ${COMPONENTS//,/ }; do
    case "$p" in engine|lab|app) ;; *) echo "Unknown component: $p" >&2; exit 2 ;; esac
    d="$(find_pkg "$p")"
    [ -n "$d" ] || { echo "Component '$p' not found (looked for: $(pkg_names "$p") in $SEARCH_ROOT)" >&2; exit 1; }
    DIR[$p]="$d"
done
has() { [ -n "${DIR[$1]:-}" ]; }
ENGINE_DIR_FOUND="${DIR[engine]:-$(find_pkg engine)}"
LAB_DIR_FOUND="${DIR[lab]:-$(find_pkg lab)}"

VENV="${VENV:-$BASE/.venv}"
DATA_ROOT="${DATA_ROOT:-$BASE/.runtime/local}"
VPY="$VENV/bin/python"

printf 'LastEdge installer — %s\n  base: %s\n  components: %s\n' "$MODE" "$BASE" "$COMPONENTS"
if [ "$CHECK_ONLY" = 1 ]; then printf '  mode: --check (read-only)\n'; fi

# ── Python ────────────────────────────────────────────────────────────────────
py_version() { "$1" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null; }
py_ok() {
    "$1" -c "import sys; sys.exit(0 if sys.version_info[:2] >= tuple(map(int, '$MIN_PY'.split('.'))) else 1)" \
        2>/dev/null
}

APT_PKGS="python3 python3-venv python3-pip git"
print_apt() {
    info "System packages (Debian/Ubuntu) — run as an administrator:"
    info "    sudo apt-get update && sudo apt-get install -y $APT_PKGS"
    info "No root? Install a user-level Python instead, e.g. with uv: uv python install $RECOMMENDED_PY"
    if [ "$WITH_APT" = 1 ] && [ "$INTERACTIVE" = 1 ]; then
        local yn=""
        read -r -p "  Run it now with sudo? [y/N]: " yn || true
        if [ "$yn" = "y" ] || [ "$yn" = "Y" ]; then
            # shellcheck disable=SC2086
            sudo apt-get update && sudo apt-get install -y $APT_PKGS
        fi
    fi
}

pick_python() {
    local c
    if [ -n "$PYTHON_BIN" ]; then echo "$PYTHON_BIN"; return 0; fi
    for c in python3.12 python3.13 python3.11 python3.10 python3 \
             "$HOME/.local/bin/python3.12" "$HOME/.local/bin/python3.13"; do
        if command -v "$c" >/dev/null 2>&1 && py_ok "$c"; then command -v "$c"; return 0; fi
    done
    return 0
}

step "Python"
if [ "$CHECK_ONLY" = 1 ]; then
    if [ -x "$VPY" ]; then
        v="$(py_version "$VPY")"
        if py_ok "$VPY"; then ok "virtualenv $VENV (Python $v)"; else fail "virtualenv Python $v < $MIN_PY"; fi
    else
        fail "no virtualenv at $VENV (run ./install.sh first)"
    fi
else
    PY="$(pick_python)"
    if [ -z "$PY" ] || ! py_ok "$PY"; then
        fail "no Python >= $MIN_PY found (recommended: $RECOMMENDED_PY, the CI version)"
        print_apt
        exit 1
    fi
    v="$(py_version "$PY")"
    ok "interpreter $PY (Python $v)"
    case "$v" in
        "$RECOMMENDED_PY") ;;
        3.10|3.11|3.13) warn "Python $v should work, but CI tests $RECOMMENDED_PY" ;;
        *) warn "Python $v is newer than the tested $RECOMMENDED_PY; some wheels may be missing" ;;
    esac
    if [ ! -x "$VPY" ]; then
        info "creating virtualenv $VENV"
        if ! "$PY" -m venv "$VENV" >/dev/null 2>&1; then
            rm -rf "$VENV"
            if command -v uv >/dev/null 2>&1; then
                info "python -m venv is unavailable; using uv"
                uv venv -q --seed --python "$PY" "$VENV"
            else
                fail "cannot create a virtualenv (Debian/Ubuntu package: python3-venv)"
                print_apt
                exit 1
            fi
        fi
    fi
    ok "virtualenv $VENV (Python $(py_version "$VPY"))"
fi

# ── dependencies ──────────────────────────────────────────────────────────────
if [ "$CHECK_ONLY" = 0 ] && [ "$SKIP_DEPS" = 0 ]; then
    step "Dependencies"
    "$VPY" -m pip install --disable-pip-version-check -q --upgrade pip
    for p in engine lab app; do
        has "$p" || continue
        info "pip install -r $p/requirements.txt"
        "$VPY" -m pip install --disable-pip-version-check -q -r "${DIR[$p]}/requirements.txt"
        ok "$p requirements"
    done
fi

# ── configuration ─────────────────────────────────────────────────────────────
env_get() {  # env_get FILE KEY -> value of the first uncommented KEY= line
    [ -f "$1" ] || return 0
    sed -n "s/^$2=//p" "$1" | head -n 1 | tr -d '\r'
}

env_set() {  # env_set FILE KEY VALUE: replace 'KEY=' or '# KEY=' (first match), else append
    local f="$1" k="$2" v="$3" tmp
    tmp="$(mktemp "$f.XXXXXX")"
    K="$k" V="$v" awk '
        BEGIN { k = ENVIRON["K"]; v = ENVIRON["V"]; done = 0 }
        {
            line = $0; sub(/\r$/, "", line)
            if (!done && (index(line, k "=") == 1 || line ~ ("^#[ ]*" k "="))) { print k "=" v; done = 1; next }
            print $0
        }
        END { if (!done) print k "=" v }' "$f" > "$tmp"
    cat "$tmp" > "$f"
    rm -f "$tmp"
}

new_env() {  # new_env PKG -> success only when a new .env was created from .env.example
    local d="${DIR[$1]}"
    if [ -f "$d/.env" ]; then
        ok "$1/.env exists (left untouched)"
        return 1
    fi
    if [ ! -f "$d/.env.example" ]; then
        warn "$1/.env.example missing; no env file created"
        return 1
    fi
    (umask 077 && cp "$d/.env.example" "$d/.env")
    chmod 600 "$d/.env"
    return 0
}

if [ "$CHECK_ONLY" = 0 ]; then
    step "Configuration"
    ask BACKEND "Broker backend for a new engine env file (sim | mt5 | ctrader)" "${BACKEND:-sim}"
    case "$BACKEND" in sim|mt5|ctrader) ;; *) echo "Invalid backend: $BACKEND" >&2; exit 2 ;; esac
    if has engine; then ask ENGINE_PORT "Trading Engine API port" "${ENGINE_PORT:-8081}"; fi
    if has lab; then ask LAB_PORT "Strategy Lab API port" "${LAB_PORT:-8082}"; fi
    if has app; then ask APP_PORT "App dashboard port" "${APP_PORT:-8080}"; fi
    ENGINE_PORT="${ENGINE_PORT:-8081}"; LAB_PORT="${LAB_PORT:-8082}"; APP_PORT="${APP_PORT:-8080}"

    # One internal token shared by engine, lab and app: reuse an existing one, else generate. Never printed.
    TOKEN=""
    for p in engine lab app; do
        has "$p" || continue
        t="$(env_get "${DIR[$p]}/.env" LASTEDGE_INTERNAL_TOKEN)"
        if [ -n "$t" ]; then TOKEN="$t"; break; fi
    done
    if [ -z "$TOKEN" ]; then TOKEN="$("$VPY" -c 'import secrets; print(secrets.token_urlsafe(32))')"; fi

    mkdir -p "$DATA_ROOT/logs"
    chmod 700 "$DATA_ROOT" 2>/dev/null || true

    if has engine && new_env engine; then
        f="${DIR[engine]}/.env"
        env_set "$f" BROKER_BACKEND "$BACKEND"
        env_set "$f" LASTEDGE_DRY_RUN 1
        env_set "$f" AUTO_EXECUTE_SIGNALS 0
        env_set "$f" TRADING_API_HOST 127.0.0.1
        env_set "$f" TRADING_API_PORT "$ENGINE_PORT"
        env_set "$f" LASTEDGE_INTERNAL_TOKEN "$TOKEN"
        env_set "$f" LASTEDGE_DATA_DIR "$DATA_ROOT/engine"
        if [ "$BACKEND" = sim ]; then
            if [ -n "$LAB_DIR_FOUND" ]; then sim="$LAB_DIR_FOUND/data/historical"; else sim="$DATA_ROOT/parquet"; fi
            mkdir -p "$sim"
            env_set "$f" SIM_DATA_DIR "$sim"
        fi
        ok "engine/.env created (backend=$BACKEND, LASTEDGE_DRY_RUN=1, AUTO_EXECUTE_SIGNALS=0, chmod 600)"
    fi
    if has lab && new_env lab; then
        f="${DIR[lab]}/.env"
        env_set "$f" RESEARCH_API_HOST 127.0.0.1
        env_set "$f" RESEARCH_API_PORT "$LAB_PORT"
        env_set "$f" LASTEDGE_INTERNAL_TOKEN "$TOKEN"
        ok "lab/.env created (port $LAB_PORT, chmod 600)"
    fi
    if has app && new_env app; then
        f="${DIR[app]}/.env"
        env_set "$f" APP_HOST 127.0.0.1
        env_set "$f" APP_PORT "$APP_PORT"
        env_set "$f" TRADING_ENGINE_URL "http://127.0.0.1:$ENGINE_PORT"
        env_set "$f" STRATEGY_LAB_URL "http://127.0.0.1:$LAB_PORT"
        env_set "$f" LASTEDGE_INTERNAL_TOKEN "$TOKEN"
        env_set "$f" LASTEDGE_APP_DATA_DIR "$DATA_ROOT/app"
        env_set "$f" ACTIVATE_TELEGRAM_BOT off
        env_set "$f" ACTIVATE_DISCORD_BOT off
        if [ -n "$LAB_DIR_FOUND" ] && [ "$(cd "${DIR[app]}/.." && pwd)/lab" != "$LAB_DIR_FOUND" ]; then
            env_set "$f" LASTEDGE_LAB_DIR "$LAB_DIR_FOUND"
        fi
        ok "app/.env created (port $APP_PORT, bots off, chmod 600)"
    fi
    for p in engine lab app; do
        if has "$p"; then mkdir -p "$DATA_ROOT/$p"; fi
    done
    ok "data and log dirs under $DATA_ROOT"
fi

# ── validation (always runs; it is all that --check does) ─────────────────────
step "Validation"
declare -A SMOKE=()
SMOKE[engine]='import core.paths, core.broker, core.signal_gate, services.strategy_loader'
SMOKE[lab]='import core.six_pillars, services.data_loader, core.engine_gate as g; g.engine_dir()'
SMOKE[app]='import services.dashboard_server, services.clients.trading_client, services.clients.research_client'
if [ -x "$VPY" ]; then
    for p in engine lab app; do
        has "$p" || continue
        if out="$(cd "${DIR[$p]}" && \
                  LASTEDGE_DRY_RUN=1 PYTHONDONTWRITEBYTECODE=1 "$VPY" -c "${SMOKE[$p]}" 2>&1)"; then
            ok "$p imports"
        else
            fail "$p imports: $(printf '%s' "$out" | tail -n 1)"
        fi
    done
fi
TOKEN_SUMS=""
for p in engine lab app; do
    has "$p" || continue
    f="${DIR[$p]}/.env"
    if [ ! -f "$f" ]; then fail "$p/.env missing (run ./install.sh)"; continue; fi
    perm="$(stat -c '%a' "$f" 2>/dev/null || echo '?')"
    if [ "$perm" = 600 ] || [ "$perm" = 400 ]; then
        ok "$p/.env permissions $perm"
    else
        warn "$p/.env permissions $perm (expected 600: chmod 600 $f)"
    fi
    t="$(env_get "$f" LASTEDGE_INTERNAL_TOKEN)"
    if [ -z "$t" ]; then warn "$p: LASTEDGE_INTERNAL_TOKEN is empty (API open on localhost)"; fi
    TOKEN_SUMS="$TOKEN_SUMS $(printf '%s' "$t" | cksum | cut -d' ' -f1)"
done
# shellcheck disable=SC2086  # word splitting of the checksum list is intended
if [ "$(printf '%s\n' $TOKEN_SUMS | sort -u | sed '/^$/d' | wc -l)" -gt 1 ]; then
    fail "LASTEDGE_INTERNAL_TOKEN differs between components (must be identical)"
fi
if has engine && [ -f "${DIR[engine]}/.env" ]; then
    f="${DIR[engine]}/.env"
    dr="$(env_get "$f" LASTEDGE_DRY_RUN)"
    be="$(env_get "$f" BROKER_BACKEND)"
    ae="$(env_get "$f" AUTO_EXECUTE_SIGNALS)"
    case "$dr" in
        1|true|yes|on) ok "engine LASTEDGE_DRY_RUN=$dr (orders are logged, never sent)" ;;
        *) warn "engine LASTEDGE_DRY_RUN is off: orders CAN reach the broker (backend=${be:-mt5}, AUTO_EXECUTE_SIGNALS=${ae:-0})" ;;
    esac
    if [ "${be:-mt5}" = sim ]; then
        sd="$(env_get "$f" SIM_DATA_DIR)"
        if [ -z "$sd" ]; then
            fail "BROKER_BACKEND=sim needs SIM_DATA_DIR"
        elif ! compgen -G "$sd/*/*.parquet" >/dev/null; then
            warn "SIM_DATA_DIR $sd has no <SYMBOL>/<TF>.parquet yet (see next steps)"
        fi
    fi
fi

# ── next steps ────────────────────────────────────────────────────────────────
if [ "$CHECK_ONLY" = 0 ]; then
    step "Next steps"
    info "Activate:  source $VENV/bin/activate"
    if has lab; then
        info "Market data (sim backend and backtests): ${DIR[lab]}/docs/DATA.md, e.g."
        info "    cd ${DIR[lab]} && $VPY scripts/download_binance_klines.py --help"
    fi
    if has engine; then info "Engine (foreground):  cd ${DIR[engine]} && $VPY main.py"; fi
    if has lab; then info "Lab API (foreground): cd ${DIR[lab]} && $VPY services/api_server.py"; fi
    if has app; then info "App (foreground):     cd ${DIR[app]} && $VPY main.py   -> http://127.0.0.1:$APP_PORT"; fi
    info "Secrets (broker, Telegram, Discord, dashboard PIN) go in each package's .env, never in git."
    info "Orders stay simulated until YOU remove LASTEDGE_DRY_RUN=1 from the engine .env and set"
    info "AUTO_EXECUTE_SIGNALS=1 on purpose — validate a strategy first (lab/docs/STRATEGY_RESEARCH_PROTOCOL.md)."
    if has engine; then
        info "Headless server (supervisord, no root; MT5 under Wine + RPyC bridge is a manual setup):"
        info "    runbook: ${DIR[engine]}/deploy/linux/README.md"
        info "    it expects the code in ~/lastedge/{engine,lab,app}: install there with"
        info "    ./install.sh --venv \$HOME/lastedge/.venv, then run ~/lastedge/engine/deploy/linux/start.sh"
    fi
    info "Re-check any time: ./install.sh --check"
fi
if [ "$ERRORS" = 0 ]; then RESULT=OK; else RESULT=FAILED; fi
printf '\n%s: %d error(s), %d warning(s)\n' "$RESULT" "$ERRORS" "$WARNINGS"
[ "$ERRORS" = 0 ]
