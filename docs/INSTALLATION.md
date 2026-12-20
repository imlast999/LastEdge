# LastEdge — Suite installation (Windows and Linux)

One page for the whole suite: what each part needs, the minimum hardware, and the shortest path to a working
setup. It belongs to the umbrella repository `LastEdge`.

### Repositories and layout

The suite is three independent components, each in its own repository, plus this umbrella repository:

| Repository | Folder in the umbrella layout | Its own guide |
|---|---|---|
| `LastEdge-TradingEngine` | `engine/` | `docs/INSTALLATION.md`, Linux runbook `deploy/linux/README.md` |
| `LastEdge-StrategyLab` | `lab/` | `docs/INSTALLATION.md` |
| `LastEdge-App` | `app/` | `docs/INSTALLATION.md` |
| `LastEdge` (umbrella) | root | this page, `install.sh`, `install.ps1` |

Each component installs and runs on its own and talks to the others only over HTTP. Clone only what you need;
to run the whole suite, clone the three next to the umbrella with those folder names:

```bash
git clone <LastEdge repo> lastedge && cd lastedge
git clone <LastEdge-TradingEngine repo> engine
git clone <LastEdge-StrategyLab repo> lab
git clone <LastEdge-App repo> app
```

The links below to the component guides
([engine](../engine/docs/INSTALLATION.md), [lab](../lab/docs/INSTALLATION.md),
[app](../app/docs/INSTALLATION.md), [Linux runbook](../engine/deploy/linux/README.md)) resolve in that layout;
when reading a single repository online, open the guide named in the table inside that repository.

---

## 1. What runs where

| Part | What it does | Port (localhost) | Needs a broker? |
|---|---|---|---|
| **Engine** | Strategies, risk engine, order execution, Engine API | 8081 | Yes (MT5 terminal + account) |
| **Strategy Lab** | Backtests, Six Pillars validation, research tracker API | 8082 | No (works on downloaded data) |
| **App** | Web dashboard, Telegram/Discord bots, gateway for the mobile app | 8080 | No (reads the Engine and Lab APIs) |
| **MT5 bridge** (Linux only) | RPyC server that lets the Linux engine talk to MT5 under Wine | 18812 | — |
| **Mobile app** | React Native client of the App | — | No |

**Coupling:** at runtime the services only talk over HTTP (`127.0.0.1` by default, any address you
configure) with a shared `LASTEDGE_INTERNAL_TOKEN`; the App and the Engine need nothing else from each other.
The Strategy Lab needs no Engine either: it carries its own pinned copy of the Engine's decision code
(`engine_compat/`: signal gate, data feeds, costs, exit policy, rules) so a backtest decides exactly like the live
Engine. With both checked out side by side, the Lab warns if its copy is older than the Engine (refresh with
`scripts/sync_engine_compat.py`).

The services talk to each other over `127.0.0.1` with a shared `LASTEDGE_INTERNAL_TOKEN`. Keep every port
bound to localhost; reach the dashboard from outside only through a private VPN (e.g. Tailscale), never by
opening ports to the internet.

---

## 2. Minimum resources

Measured on the reference Linux server with the full stack running (one MT5 terminal on a demo account, Engine,
Lab, App, bridge, Xvfb): **≈ 1.7 GB of RAM in steady state**, MT5 being the largest process (≈ 0.6 GB) and the
only one using CPU continuously (well under one core).

| Setup | CPU | RAM | Free disk | Notes |
|---|---|---|---|---|
| **Windows, full suite** | 2 cores x86_64 | 4 GB (8 GB recommended) | 10 GB | Windows 10/11 64-bit. MT5 history grows with every symbol/timeframe opened. |
| **Linux server, full suite** | 2 vCPU x86_64 | 4 GB (8 GB recommended) | 20 GB (40 GB recommended) | Wine + MT5 prefix ≈ 8 GB including history, Wine build ≈ 2 GB, code + venv ≈ 1 GB. |
| **Lab only** (backtests, no broker) | 2 cores | 4 GB | 5 GB + data | Six Pillars is CPU-bound: more cores = faster (`LAB_SIX_PILLARS_WORKERS`). On a server that also trades, run research with `nice -n 19`. |
| **App only** (dashboard/bots against a remote Engine) | 1 core | 1 GB | 1 GB | |
| **Mobile build** (local APK/AAB) | 4 cores | 8 GB | 15 GB | Or use the CI workflow `app-build-apk.yml` and skip the local toolchain. |

**ARM machines (Raspberry Pi, Apple Silicon servers, ARM VPS) are not supported for the Engine**: MT5 is an
x86_64 Windows program. The Lab and the App run on ARM.

Network: a stable connection to the broker (latency is shown in the dashboard checklist). The Engine decides on
closed bars, so a few hundred ms is fine; frequent disconnections are not.

---

## 3. Software prerequisites

| | Windows | Linux (headless server) |
|---|---|---|
| OS | Windows 10/11 64-bit | Debian 12/13 or Ubuntu 22.04+ x86_64 (validated: Debian 13) |
| Python | 3.12 recommended, 3.10+ works (`install.ps1` checks it) | 3.12 recommended, 3.10+ works (`install.sh` checks it) |
| MT5 | MetaTrader 5 terminal from your broker, logged in | Same terminal, installed inside Wine (see runbook) |
| Extra | — | **Wine 11.6 or newer** (11.22 validated; Debian's Wine 10 does not work), Xvfb, the **Windows** Python 3.12 inside Wine with `MetaTrader5`, `mt5linux`, `rpyc==6.0.2`, `numpy<2`; `supervisor` (installed in the venv) |
| Mobile build | Node.js 20+, pnpm, JDK 17, Android SDK | same |
| Git | to clone the repository | to clone the repository (or ship a tarball) |

Root access is **not** needed on Linux once the system packages exist: the stack runs as an unprivileged user
under supervisord. Starting it automatically after a reboot of a container needs a one-time root step
(runbook §6).

---

## 4. Minimum to make each thing work

Start with the smallest piece you need and add the rest later.

### Run backtests only (no broker, no account)
1. Clone `LastEdge-StrategyLab` (the Engine is not needed, see §1).
2. Python 3.12 + `install.sh` / `install.ps1` (or only the Lab's `requirements.txt`).
3. Historical data in the Lab data folder (Lab guide, `docs/INSTALLATION.md` §3).
4. Run the Lab tests to verify. Nothing else: no `.env` secrets, no MT5.

### See signals without trading (Engine in signal-only mode)
1. Everything above for `engine/`.
2. An MT5 terminal **logged into an account** (a demo is enough) with the strategy symbols visible in Market Watch.
3. `engine/.env` with at least:
   ```ini
   BROKER_BACKEND=mt5
   MT5_LOGIN=<account>
   MT5_PASSWORD=<password>
   MT5_SERVER=<broker-server>
   LASTEDGE_INTERNAL_TOKEN=<long random value>
   AUTO_EXECUTE_SIGNALS=0
   ```
4. Linux only: Wine + MT5 + bridge running (runbook §3–4).

### Let the Engine trade
Everything above, plus:
- **Algo Trading enabled** in the MT5 terminal (Windows: toolbar button; Linux: `AllowLiveTrading=1` in the
  terminal start-up ini).
- `AUTO_EXECUTE_SIGNALS=1`, symbols in `AUTOSIGNAL_SYMBOLS`, risk limits reviewed (`MAX_DAILY_LOSS_PCT`, …).
- Run `python run_go_live_checklist.py` in `engine/` and fix every FAIL before switching on. Start on a demo.

### Dashboard
- App installed, `app/.env` with `LASTEDGE_INTERNAL_TOKEN` (the same value as the Engine and Lab),
  `TRADING_ENGINE_URL`, `STRATEGY_LAB_URL` and a `DASHBOARD_PIN`.
- The Engine must be running for live data; without it the dashboard shows OFFLINE but still loads.

### Telegram / Discord bots (optional)
- A bot token from @BotFather / the Discord developer portal and **your own user id** in
  `TELEGRAM_AUTHORIZED_USER_IDS` / `DISCORD_AUTHORIZED_USER_IDS`. A bot without an authorised id answers nobody.

### Mobile app
- A reachable App backend (same machine, LAN or VPN address) and the dashboard PIN.
- Install a built APK, or build it: `app/mobile-app/README.md`.

---

## 5. Quick install

```bash
# after cloning the components you need (§ Repositories and layout)
./install.sh                 # Linux   (--check validates an existing install and changes nothing)
.\install.ps1                # Windows (-Check does the same)
```

Every component repository carries the same installers, so a single component can be installed from its own
folder. From the umbrella, the installer creates one virtualenv, installs each present component's `requirements.txt`, and creates `engine/.env`,
`lab/.env`, `app/.env` from the examples **only if they are missing** (user-only permissions). Fill them in,
then:

| | Windows | Linux |
|---|---|---|
| Start | `python main.py` in `engine/`, `lab/` (`python -m services.api_server`) and `app/`, in three terminals or with your own process manager | `supervisord -c engine/deploy/linux/supervisord.conf` (runbook §4) |
| Check | `.\install.ps1 -Check`, dashboard at `http://127.0.0.1:8080` | `./install.sh --check`, `supervisorctl status`, runbook §5 |

---

## 6. Security minimums

- Never commit `.env` files; keep them readable only by the service user (`chmod 600` on Linux).
- Use a long random `LASTEDGE_INTERNAL_TOKEN` and change the dashboard PIN from any default.
- Bind services to `127.0.0.1`; use a VPN for remote access, no public tunnels or port forwarding.
- `AUTO_EXECUTE_SIGNALS=0` until the go-live checklist passes; test on a demo account first.
