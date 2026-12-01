# LastEdge

Algorithmic trading system for **EURUSD, XAUUSD and BTCEUR**: a Trading Engine (MT5 / cTrader / simulator),
a live-faithful Strategy Lab (backtester + Six Pillars validation suite) and the LastEdge App (web dashboard,
Telegram/Discord bots, and API gateway for the official mobile client). One codebase for Windows and Linux.

| Repository | What it is |
| :--- | :--- |
| `LastEdge-TradingEngine` | Execution, risk, signal gate, broker adapters (`BROKER_BACKEND = mt5 \| ctrader \| sim`) |
| `LastEdge-StrategyLab` | Event-driven backtester, Six Pillars validation suite, research protocol |
| `LastEdge-App` | Web dashboard, Telegram/Discord bots, mobile API gateway (`:8080`) |
| `LastEdge` (this one) | Umbrella: one-command installers for the three packages |

> **Official Mobile App:** distributed only via Google Play —
> **[LastEdge on Google Play (placeholder link)](https://play.google.com/store/apps/details?id=com.lastedge.app)**
> *(replace with the final Play Store URL once published)*. Run `LastEdge-App` on your server to generate your
> API key / PIN and connect the mobile app.

Each package ships **one free example strategy per pair** (`strategies/public/`). They are examples to learn the
strategy contract and test the system end to end, **not** trading advice.

---

## Install (one command)

Python 3.12 is the tested version (3.10+ works). The installers need no administrator / root rights, never start
services and default to a **simulated, dry-run** setup: a fresh install cannot send an order.

```bash
# umbrella layout: the three packages side by side
git clone <LastEdge repo> lastedge && cd lastedge
git clone <LastEdge-TradingEngine repo> engine
git clone <LastEdge-StrategyLab repo> lab
git clone <LastEdge-App repo> app

./install.sh                    # Linux (Debian/Ubuntu first)   --non-interactive for defaults
.\install.ps1                   # Windows PowerShell 5.1+        -NonInteractive for defaults
./install.sh --check            # validate an existing install (Windows: .\install.ps1 -Check)
```

A single package can also be installed on its own: every package repository carries the same `install.sh` /
`install.ps1`. Run it inside that package; sibling packages in the parent folder (named `engine`, `lab`, `app` or
by their repository names) are found automatically with `--components engine,lab` (`-Components engine,lab`).
Each package also works alone: the Strategy Lab carries its own pinned copy of the engine's decision code, so it
needs no Trading Engine checkout.

What the installer does:

1. finds a suitable Python and creates a virtualenv (`.venv`);
2. installs each package's `requirements.txt`;
3. creates each package's `.env` from its `.env.example` (existing files are never touched; `chmod 600` on Linux,
   user-only ACL on Windows) with `BROKER_BACKEND=sim`, `LASTEDGE_DRY_RUN=1`, `AUTO_EXECUTE_SIGNALS=0`, one shared
   `LASTEDGE_INTERNAL_TOKEN`, localhost binds and the ports you choose;
4. creates data/log folders under `.runtime/local`;
5. validates the install (imports, env files, safety flags) and prints the next steps.

Options: `--components`, `--python`, `--venv`, `--data-dir`, `--backend sim|mt5|ctrader`, `--engine-port`,
`--lab-port`, `--app-port`, `--skip-deps`, `--apt` (Linux: shows, and only after confirmation runs, the apt-get
command for missing system packages). Run with `--help` / `Get-Help .\install.ps1 -Detailed`.

Minimum hardware, prerequisites and what each part needs to work: [`docs/INSTALLATION.md`](docs/INSTALLATION.md).

Linux servers (headless, supervisord, MetaTrader 5 under Wine + RPyC bridge) follow the engine runbook
`deploy/linux/README.md`; the Wine/MT5 part is a documented manual setup on purpose.

## Safety

- Nothing trades with real money unless **you** remove `LASTEDGE_DRY_RUN=1` and set `AUTO_EXECUTE_SIGNALS=1`.
- Validate any strategy with the Strategy Lab protocol before going near a live account.
- Secrets live only in the local `.env` files; never commit them.

## License

MIT — see `LICENSE`.
