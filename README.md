<div align="center">

<img src="branding/LastEdge_Banner.png" alt="LastEdge Banner" width="100%">

# LastEdge

**Decoupled Quantitative Trading Ecosystem & Strategy Research Framework**

Research • Six Pillars Validation • MT5 / cTrader / Sim Execution • Risk Engine • Web Dashboard • Official Mobile App (Google Play) • Discord & Telegram Bots

[![Trading Engine](https://img.shields.io/badge/GitHub-Trading--Engine-blue?logo=github)](https://github.com/imlast999/lastedge-trading-engine)
[![Strategy Lab](https://img.shields.io/badge/GitHub-Strategy--Lab-purple?logo=github)](https://github.com/imlast999/lastedge-strategy-lab)
[![App](https://img.shields.io/badge/GitHub-App-green?logo=github)](https://github.com/imlast999/lastedge-app)
[![Google Play](https://img.shields.io/badge/Google%20Play-Official%20App-brightgreen?logo=google-play)](https://play.google.com/store/apps/details?id=com.lastedge.app)
[![Architecture](https://img.shields.io/badge/Architecture-Decoupled%20REST%20Microservices-orange)](https://github.com/imlast999/LastEdge)

> **Status:** In development — no strategy has passed Six Pillars validation yet. One codebase for Windows and Linux.

</div>

---

## 🧭 Ecosystem Overview

**LastEdge** is structured as three independent, decoupled repositories (`EURUSD`, `XAUUSD`, `BTCEUR`), plus the official closed-source mobile app on Google Play:

```text
                                 ┌──────────────────────────────────────────┐
                                 │               LastEdge App               │
                                 │          imlast999/lastedge-app          │
                                 │  • Web Dashboard Bento Grid (:8080)      │
                                 │  • Mobile API Gateway for Google Play    │
                                 │  • Discord & Telegram Bot Adapters       │
                                 └─────────────────────┬────────────────────┘
                                                       │
                                            HTTP REST Communication
                                                       │
                                 ┌─────────────────────┴────────────────────┐
                                 ▼                                          ▼
     ┌──────────────────────────────────────────┐   ┌──────────────────────────────────────────┐
     │         LastEdge Trading Engine          │   │          LastEdge Strategy Lab           │
     │    imlast999/lastedge-trading-engine     │   │      imlast999/lastedge-strategy-lab     │
     │  • Broker Layer (MT5 / cTrader / Sim)    │   │  • UTC-Audited Historical Data (Parquet) │
     │  • Risk Engine & Daily Drawdown Guards   │   │  • Event-Driven Backtester & Costs       │
     │  • Production REST API (:8081)           │   │  • Six Pillars Validation Suite (2.1.0)  │
     │  • Trade Journal SQLite (bot_state.db)   │   │  • Strategy Lab REST API (:8082)         │
     └──────────────────────────────────────────┘   └──────────────────────────────────────────┘
```

| Repository | GitHub Link | Role | Ports |
| :--- | :--- | :--- | :---: |
| ⚡ **LastEdge Trading Engine** | [**`imlast999/lastedge-trading-engine`**](https://github.com/imlast999/lastedge-trading-engine) | Execution, risk, signal gate, broker adapters (`mt5 \| ctrader \| sim`) | `:8081` |
| 🔬 **LastEdge Strategy Lab** | [**`imlast999/lastedge-strategy-lab`**](https://github.com/imlast999/lastedge-strategy-lab) | Event-driven backtester, Six Pillars validation suite, research protocol | `:8082` |
| 📱 **LastEdge App** | [**`imlast999/lastedge-app`**](https://github.com/imlast999/lastedge-app) | Web dashboard, Telegram/Discord bots, API gateway for the Google Play app | `:8080` |
| 🌐 **LastEdge** *(this one)* | [**`imlast999/LastEdge`**](https://github.com/imlast999/LastEdge) | Umbrella: one-command installers (`install.sh` / `install.ps1`) | — |

Each package ships **one free example strategy per pair** (`strategies/public/`) to demonstrate the strategy contract and test the system end to end, **not** trading advice. All three public example strategies are currently **REJECTED** under Six Pillars **2.1.0** on long UTC history (see the Strategy Lab README for reproducible numbers).

> **Official Mobile App:** distributed only via Google Play —
> **[LastEdge on Google Play](https://play.google.com/store/apps/details?id=com.lastedge.app)**.
> Run `LastEdge-App` on your node to connect with your `DASHBOARD_PIN` or `DASHBOARD_API_TOKEN`.

---

## ⚡ Install (One Command)

Python 3.12 is the tested version (`3.10+` works). The installers need no administrator / root rights, never start services, and default to a **simulated, dry-run** setup: a fresh install cannot send an order.

```bash
# Umbrella layout: the three packages side by side
git clone https://github.com/imlast999/LastEdge.git lastedge && cd lastedge
git clone https://github.com/imlast999/lastedge-trading-engine.git engine
git clone https://github.com/imlast999/lastedge-strategy-lab.git lab
git clone https://github.com/imlast999/lastedge-app.git app

./install.sh                    # Linux (Debian/Ubuntu first)   --non-interactive for defaults
.\install.ps1                   # Windows PowerShell 5.1+        -NonInteractive for defaults
./install.sh --check            # validate an existing install (Windows: .\install.ps1 -Check)
```

On Windows, optional convenience helpers (`clone_repos.bat`, `setup.bat`, and the interactive menu launcher `lastedge.bat` / `cli.py`) are also included alongside `install.ps1`.

A single package can also be installed on its own: every package repository carries the same `install.sh` / `install.ps1`. The Strategy Lab carries its own pinned copy of the engine's decision code (`engine_compat/`), so it needs no Trading Engine checkout.

What the installer does:
1. Finds a suitable Python and creates a virtualenv (`.venv`).
2. Installs each package's `requirements.txt`.
3. Creates each package's `.env` from `.env.example` (existing files are never touched; `chmod 600` on Linux, user-only ACL on Windows) with `BROKER_BACKEND=sim`, `LASTEDGE_DRY_RUN=1`, `AUTO_EXECUTE_SIGNALS=0`, one shared `LASTEDGE_INTERNAL_TOKEN`, and localhost binds.
4. Creates data/log folders under `.runtime/local`.
5. Validates imports, env files, and safety flags.

Minimum hardware, prerequisites, and Linux headless setup (`supervisord` + Wine/MT5 RPyC bridge): [`docs/INSTALLATION.md`](docs/INSTALLATION.md).

---

## 🛡️ Safety & License

- Nothing trades with real money unless **you** remove `LASTEDGE_DRY_RUN=1` and set `AUTO_EXECUTE_SIGNALS=1`.
- Validate any strategy with the Strategy Lab protocol before going near a live account.
- Secrets live only in local `.env` files; never commit them.
- **License:** MIT — see [`LICENSE`](LICENSE).
