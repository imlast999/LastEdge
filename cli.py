#!/usr/bin/env python
# -*- coding: utf-8 -*-
"""LastEdge — Ecosystem Interactive Mini CLI (cli.py)."""

from __future__ import annotations

import json
import os
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

if hasattr(sys.stdout, "reconfigure"):
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
        sys.stderr.reconfigure(encoding="utf-8", errors="replace")
    except Exception:
        pass

ROOT_DIR = Path(__file__).parent.resolve()


def _resolve_dir(primary: str, legacy: str) -> Path:
    p = ROOT_DIR / primary
    return p if p.exists() else (ROOT_DIR / legacy)


ENGINE_DIR = _resolve_dir("engine", "LastEdge Trading Engine")
LAB_DIR = _resolve_dir("lab", "LastEdge Strategy Lab")
APP_DIR = _resolve_dir("app", "LastEdge App")


def _python_exe() -> str:
    venv_win = ROOT_DIR / ".venv" / "Scripts" / "python.exe"
    venv_nix = ROOT_DIR / ".venv" / "bin" / "python"
    if venv_win.exists():
        return str(venv_win)
    if venv_nix.exists():
        return str(venv_nix)
    return sys.executable or "python"


os.system("")

CYAN = "\033[96m"
GREEN = "\033[92m"
YELLOW = "\033[93m"
RED = "\033[91m"
GRAY = "\033[90m"
BOLD = "\033[1m"
RESET = "\033[0m"


def clear_screen():
    os.system("cls" if os.name == "nt" else "clear")


def get_lan_ip() -> str:
    try:
        import socket

        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.connect(("8.8.8.8", 80))
        ip = s.getsockname()[0]
        s.close()
        return ip
    except Exception:
        return "127.0.0.1"


def print_banner():
    clear_screen()
    print(f"{CYAN}{BOLD}{'=' * 75}{RESET}")
    print(f"{CYAN}{BOLD}       LASTEDGE QUANTITATIVE TRADING SUITE — INTERACTIVE LAUNCHER{RESET}")
    print(f"{CYAN}{BOLD}{'=' * 75}{RESET}\n")
    print(f" {BOLD}--- [ START SERVICES ] ---{RESET}")
    print(f"  [{GREEN}1{RESET}] Start Trading Engine (Port 8081 — REST API & Execution)")
    print(f"  [{GREEN}2{RESET}] Start Web Dashboard & Bots (Port 8080 — LastEdge App)")
    print(f"  [{GREEN}3{RESET}] Start Strategy Lab API (Port 8082 — Research Tracker)")
    print(f"  [{GREEN}4{RESET}] Start Full Suite ({BOLD}Engine + Web Dashboard + Strategy Lab{RESET})\n")
    print(f" {BOLD}--- [ DIAGNOSTICS & MAINTENANCE ] ---{RESET}")
    print(f"  [{CYAN}5{RESET}] Health Check (Ports 8081, 8080, 8082)")
    print(f"  [{CYAN}6{RESET}] Run Unit Test Suites (Engine, Lab, App)")
    print(f"  [{RED}7{RESET}] Stop All Services (Free ports 8080, 8081, 8082)")
    print(f"  [{CYAN}8{RESET}] Clone / Sync Suite Repositories (clone_repos.bat)")
    print(f"  [{YELLOW}9{RESET}] Verify Installation (install.ps1 -Check)\n")
    print(f"  [{GRAY}0{RESET}] Exit")
    print(f"{CYAN}{'=' * 75}{RESET}")


def launch_in_window(title: str, cwd: Path, args: str):
    if not cwd.exists():
        print(f"{RED}[!] Folder not found: {cwd}{RESET}")
        return
    py = _python_exe()
    safe_title = title.replace("(", "").replace(")", "").replace(":", "-").strip()
    env = os.environ.copy()
    env["PYTHONUNBUFFERED"] = "1"
    env["PYTHONIOENCODING"] = "utf-8"
    if os.name == "nt":
        cmd_str = f'title {safe_title} & "{py}" -u -X utf8 {args}'
        subprocess.Popen(["cmd.exe", "/k", cmd_str], cwd=str(cwd), creationflags=subprocess.CREATE_NEW_CONSOLE, env=env)
    else:
        subprocess.Popen([py, "-u", "-X", "utf8", *args.split()], cwd=str(cwd), env=env)


def check_health_endpoints():
    print(f"\n{BOLD}Checking LastEdge ecosystem services...{RESET}\n")
    endpoints = [
        ("Trading Engine (:8081)", "http://127.0.0.1:8081/api/health"),
        ("Web Dashboard (:8080)", "http://127.0.0.1:8080/api/health"),
        ("Strategy Lab (:8082)", "http://127.0.0.1:8082/api/health"),
    ]
    for name, url in endpoints:
        try:
            req = urllib.request.Request(url, headers={"User-Agent": "LastEdgeCLI/1.0"})
            with urllib.request.urlopen(req, timeout=4.0) as resp:
                data = json.loads(resp.read().decode("utf-8"))
                print(f"  {name:26} : {GREEN}[ONLINE — HTTP {resp.status}]{RESET} ({data.get('service', 'ok')})")
        except Exception as e:
            print(f"  {name:26} : {RED}[OFFLINE]{RESET} ({e})")


def stop_services():
    print(f"\n{BOLD}{YELLOW}Stopping services on ports 8080, 8081, and 8082...{RESET}")
    ports = [8080, 8081, 8082]
    stopped = 0
    if os.name == "nt":
        for p in ports:
            try:
                out = subprocess.check_output(f"netstat -ano | findstr :{p}", shell=True, stderr=subprocess.DEVNULL).decode("utf-8")
                pids = {line.strip().split()[-1] for line in out.strip().splitlines() if len(line.strip().split()) >= 5 and f":{p}" in line.strip().split()[1]}
                for pid in pids:
                    subprocess.run(f"taskkill /PID {pid} /F", shell=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    print(f"  {GREEN}✓{RESET} Stopped PID {pid} on port {p}.")
                    stopped += 1
            except Exception:
                print(f"  {GRAY}• Port {p} is already free.{RESET}")
    else:
        print("Stop-by-port helper is Windows-only.")
    print(f"\n{GREEN}Done. {stopped} process(es) stopped.{RESET}")


def main():
    if not sys.stdin.isatty():
        sys.exit(0)
    py = _python_exe()
    while True:
        try:
            print_banner()
            choice = input(f" {BOLD}Select an option [0-9]: {RESET}").strip()

            if choice == "1":
                print(f"\n{GREEN}[+] Starting Trading Engine in a new window...{RESET}")
                launch_in_window("LastEdge Trading Engine (:8081)", ENGINE_DIR, "main.py")
                time.sleep(1)

            elif choice == "2":
                print(f"\n{GREEN}[+] Starting Web Dashboard & Bots in a new window...{RESET}")
                launch_in_window("LastEdge Web Dashboard (:8080)", APP_DIR, "main.py")
                lan_ip = get_lan_ip()
                print(f"  {GREEN}✓ Local Dashboard:{RESET} http://localhost:8080")
                print(f"  {GREEN}✓ Mobile Gateway:{RESET}  http://{lan_ip}:8080\n")
                time.sleep(1)

            elif choice == "3":
                print(f"\n{GREEN}[+] Starting Strategy Lab API in a new window...{RESET}")
                launch_in_window("LastEdge Strategy Lab (:8082)", LAB_DIR, "-m services.api_server 8082")
                time.sleep(1)

            elif choice == "4":
                print(f"\n{GREEN}[+] Starting full LastEdge suite...{RESET}")
                launch_in_window("LastEdge Trading Engine (:8081)", ENGINE_DIR, "main.py")
                launch_in_window("LastEdge Strategy Lab (:8082)", LAB_DIR, "-m services.api_server 8082")
                launch_in_window("LastEdge Web Dashboard (:8080)", APP_DIR, "main.py")
                lan_ip = get_lan_ip()
                print(f"\n  {GREEN}✓ Trading Engine:{RESET}  http://localhost:8081")
                print(f"  {GREEN}✓ Web Dashboard:{RESET}   http://localhost:8080 (LAN: http://{lan_ip}:8080)")
                print(f"  {GREEN}✓ Strategy Lab:{RESET}    http://localhost:8082\n")
                input(f"{GRAY}Press Enter to return to menu...{RESET}")

            elif choice == "5":
                clear_screen()
                print_banner()
                check_health_endpoints()
                input(f"\n{GRAY}Press Enter to return to menu...{RESET}")

            elif choice == "6":
                clear_screen()
                print(f"{CYAN}{BOLD}[+] Running unit test suites...{RESET}\n")
                for label, d in (("Engine", ENGINE_DIR), ("Lab", LAB_DIR), ("App", APP_DIR)):
                    if d.exists():
                        print(f"{BOLD}--- {label} ---{RESET}")
                        subprocess.run([py, "-m", "pytest", "-q", "tests"], cwd=d)
                input(f"\n{GRAY}Press Enter to return to menu...{RESET}")

            elif choice == "7":
                clear_screen()
                print_banner()
                stop_services()
                input(f"\n{GRAY}Press Enter to return to menu...{RESET}")

            elif choice == "8":
                clear_screen()
                bat_path = ROOT_DIR / "clone_repos.bat"
                if bat_path.exists():
                    subprocess.run(["cmd.exe", "/c", str(bat_path)], cwd=ROOT_DIR)
                else:
                    print(f"{RED}[!] clone_repos.bat not found in {ROOT_DIR}{RESET}")
                input(f"\n{GRAY}Press Enter to return to menu...{RESET}")

            elif choice == "9":
                clear_screen()
                ps1 = ROOT_DIR / "install.ps1"
                if ps1.exists():
                    subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ps1), "-Check"], cwd=ROOT_DIR)
                input(f"\n{GRAY}Press Enter to return to menu...{RESET}")

            elif choice == "0":
                print(f"\n{GREEN}Goodbye!{RESET}\n")
                sys.exit(0)

            else:
                print(f"\n{RED}[!] Invalid option '{choice}'.{RESET}")
                time.sleep(1)

        except KeyboardInterrupt:
            print(f"\n\n{YELLOW}Interrupted. Exiting CLI...{RESET}")
            sys.exit(0)


if __name__ == "__main__":
    main()
