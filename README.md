# Router & Ethernet Optimisation Skill

An agent skill and empirical measurement harness for eliminating packet loss, crushing upload/download bufferbloat, and reclaiming full Ethernet bandwidth on **any PC (Windows, Linux, macOS)** and **any router**.

## Core Principles

1. **Snapshot First & 100% Reversible** — Record original OS/NIC settings and router pages before touching anything.
2. **One Change at a Time** — Measure after every single tweak so you know exactly what helped and what hurt.
3. **Live UDP Under Upload Saturation** — ICMP-only ping tests miss real gaming packet loss and 500–900 ms UDP spikes during bulk TCP uploads. The harness probes live UDP (`1.1.1.1:53` or a custom target) concurrently with upload load.
4. **Auto-Revert on Regression** — Hardware-dependent "gaming tweaks" (e.g., disabling Green Ethernet, Flow Control, Interrupt Moderation, `TcpAckFrequency`, or aggressive download policing) are reverted automatically if they worsen loss, jitter, or latency on your hardware.
5. **Household-Safe** — Optimizes for your PC while verifying other LAN/Wi-Fi devices keep working DNS and HTTPS connectivity.

## Repository Layout

```text
router-and-ethernet-optimisation/
├── SKILL.md                        # Main agent skill runbook (4-phase workflow)
├── scripts/
│   └── measure_network.ps1         # Portable, auto-detecting Windows measurement harness
├── references/
│   ├── router-playbooks.md         # Vendor-agnostic router SQM/QoS/HTB & hygiene guide
│   └── os-playbooks.md             # Windows 10/11, Linux, and macOS Ethernet playbooks
├── .gitignore                      # Prevents accidental commits of logs, snapshots, or secrets
└── LICENSE                         # MIT License
```

## Installation

### Antigravity (Global Skill)
Clone into your global skills folder:
```bash
git clone https://github.com/H4TEEN/router-and-ethernet-optimisation.git ~/.gemini/config/skills/router-and-ethernet-optimisation
```

On Windows PowerShell:
```powershell
git clone https://github.com/H4TEEN/router-and-ethernet-optimisation.git "$env:USERPROFILE\.gemini\config\skills\router-and-ethernet-optimisation"
```

### Project / Workspace Skill
Clone into `.agents/skills/router-and-ethernet-optimisation` inside any workspace.

## Standalone Measurement Harness (Windows)

`scripts/measure_network.ps1` auto-detects your active Ethernet adapter and default gateway (no hardcoded IPs or adapter names) and works on any Windows locale:

```powershell
# Baseline measurement (idle + download load + upload load with live UDP probes)
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\measure_network.ps1 -Label "00_baseline"

# Dual-stream upload saturation stress test + custom game server IP
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\measure_network.ps1 -Label "final_stress" -DualUpload -GameServer "1.1.1.1"
```

## Security & Privacy

- This repository contains **no credentials, no router passwords, no MAC addresses, and no private network logs**.
- `.gitignore` excludes `logs/`, `snapshots/`, router captures, `.env`, and key/credential files by default.
- Never commit router admin passwords, personal IPs, or local diagnostic logs to a public repository.

## License

MIT — see [LICENSE](./LICENSE).
