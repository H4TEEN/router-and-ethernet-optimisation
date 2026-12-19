---
name: router-and-ethernet-optimisation
description: >-
  End-to-end, empirically verified router and PC Ethernet optimisation for gaming,
  low ping, minimal jitter, and zero packet loss on any PC (Windows, Linux, macOS)
  and any router. Use whenever the user asks to optimize their router, fix packet
  loss, reduce ping or bufferbloat, configure QoS/SQM, stop Windows or background
  apps from consuming Ethernet bandwidth, or run "router and ethernet optimisation"
  / "router and ethernet optimization".
---

# Router & Ethernet Optimisation (Any PC, Any Router)

Evidence-driven workflow to eliminate packet loss, crush upload/download bufferbloat, and reclaim full Ethernet bandwidth for gaming or real-time workloads—without breaking other household devices.

## Non-Negotiable Rules

1. **Snapshot before touching anything.** Record original OS network/NIC/service settings and router configuration pages before applying any change.
2. **One change at a time, test after every change.** Never batch multiple tuning changes before measuring; otherwise you cannot tell which tweak helped and which caused a regression.
3. **Always test live UDP under upload saturation.** ICMP-only ping tests frequently miss severe UDP packet loss and 500–900 ms bufferbloat spikes when bulk TCP upload saturates the WAN link.
4. **Revert any regression immediately.** Popular "gaming tweaks" (e.g., disabling Green Ethernet, Flow Control, Interrupt Moderation, `TcpAckFrequency`, or aggressive download shaping) are hardware- and ISP-dependent and can *increase* packet loss or latency. If a change worsens loss, jitter, or loaded latency, revert it and re-verify.
5. **Preserve household connectivity.** Optimize for the target PC while keeping LAN/Wi-Fi devices working normally (verify DNS + HTTPS + active clients before finishing).
6. **Commit router changes to NVRAM/flash only after verification passes.**

---

## Workflow

### Phase 1: Discovery, Snapshots & Baseline

1. **Detect the local environment** (never hardcode `192.168.1.1` or `Ethernet`):
   - OS, active wired Ethernet adapter name, link speed/duplex, local IPv4, MAC address, default gateway IP, and current DNS servers.
   - Check physical link health first: if link speed is `100 Mbps` on a gigabit port or Rx/Tx errors/discards are non-zero, note cable/port issues before tuning software.
   - List active network-consuming processes, background updaters, and socket counts.
2. **Create a workspace directory** for snapshots, change ledgers, and logs (e.g., `~/ethernet_optimisation` or user-specified path).
3. **Save original snapshots** of OS network settings and router configuration.
4. **Run the baseline benchmark** (`00_baseline`):
   - On Windows: run [measure_network.ps1](./scripts/measure_network.ps1):
     ```powershell
     powershell -NoProfile -ExecutionPolicy Bypass -File "<skill_dir>\scripts\measure_network.ps1" -Label "00_baseline" -OutputDir "<work_dir>\logs"
     ```
   - On Linux/macOS: follow the equivalent `ping` + `dig`/`nslookup` + `curl` concurrent UDP/ICMP measurement commands in [os-playbooks.md](./references/os-playbooks.md).
   - Record idle gateway ping, external ICMP (`1.1.1.1`, `8.8.8.8`, plus any user-supplied game server), idle UDP (`1.1.1.1:53`), DNS resolution time, idle Ethernet byte rate (kbps), download throughput + loaded ping, and upload throughput + loaded ICMP & UDP latency/loss.

### Phase 2: PC & Ethernet Optimisation (Any OS)

Follow [os-playbooks.md](./references/os-playbooks.md) for OS-specific commands (Windows, Linux, macOS). Apply one step at a time and run the measurement harness after each:

1. **Close non-essential bandwidth consumers** (peripheral RGB/cloud suites, store/game-bar webviews, cloud sync, torrent/media apps, updater tray agents). Always preserve the user's active games, voice chat, browser/editor, and essential services unless told otherwise.
2. **Pause background OS/app update services** (e.g., Windows `DoSvc`, `BITS`, vendor updater services) for the session or configure metered/delivery optimization (`DODownloadMode = 0`) so updates do not steal upload/download bandwidth mid-match.
3. **Remove OS bandwidth reservations** (e.g., Windows `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched\NonBestEffortLimit = 0`).
4. **Optional hardware-dependent NIC/TCP tuning (test & auto-revert):** Only test NIC power-saving/offload/coalescing or TCP stack tweaks one by one with a settle delay after any NIC reset. Immediately revert any setting that introduces ARP/link drops, packet loss, or higher latency.

### Phase 3: Router Optimisation (Any Router)

Access the router admin UI (typically via the `browser` subagent at the detected default gateway URL, or HTTP/SSH if appropriate). Never assume vendor URLs or form fields—inspect the live router UI first. Consult [router-playbooks.md](./references/router-playbooks.md) for firmware-specific patterns.

Apply one change at a time, testing after each:

1. **Inspect WAN / Line Health:** Record WAN type (VDSL2/ADSL/Fiber/DOCSIS/LTE), sync rates, uptime, CRC/FEC/drop counters, and active LAN/Wi-Fi clients.
2. **Static DHCP Reservation:** Pin the gaming PC's MAC address to a fixed LAN IP so QoS/port rules never break after a lease renewal.
3. **Eliminate Bufferbloat with SQM / QoS / Traffic Shaping (Highest Impact):**
   - **If router supports SQM (`CAKE` or `fq_codel`):** Enable on WAN at ~85–90% of measured upload and download speeds.
   - **If router uses HTB / Bandwidth Control / IP QoS:**
     - Set a global upload ceiling (~80–85% of measured upload).
     - **Critical:** Verify whether the global cap actually throttles TCP upload bursts during a live `curl` upload test! Many ISP routers require explicit **per-protocol Traffic Control rules** on the active WAN interface (e.g., `TCP` upload ceiling ~65–75% of uplink + `UDP` guaranteed floor & higher ceiling) to stop TCP uploads from overflowing the upstream queue.
     - Add a strict-priority QoS rule for the gaming PC's static IP (especially UDP).
     - Test download shaping cautiously; on some consumer routers, software download policing causes packet loss—revert download cap to unlimited (`0`) if download ping loss increases.
4. **NAT ALG & Firewall Hygiene:** Disable legacy/unused ALGs (`SIP`, `H.323`, `ICQ`, `MSN`) that inspect/delay UDP packets, while keeping VPN/media ALGs (`IPsec`, `L2TP`, `PPTP`, `FTP`, `RTSP`) unless unused. Keep core router firewall enabled; verify overly aggressive DoS flood thresholds aren't dropping game packets.
5. **UPnP / Port Forwarding:** Ensure UPnP is bound to the active WAN interface (or configure manual port forwarding) to prevent strict/moderate NAT in games.
6. **DNS Optimization:** Benchmark current ISP DNS vs. fast public resolvers (`1.1.1.1`/`1.0.0.1`, `8.8.8.8`/`8.8.4.4`, `9.9.9.9`) and set the lowest-latency, zero-failure option on the router.
7. **Commit / Save Configuration** to router NVRAM/flash so changes survive reboot.

### Phase 4: Final Empirical Verification & Report

1. **Stress Test Under Dual-Stream Upload Saturation:** Run the measurement harness with `-DualUpload` (or two parallel upload streams) while probing live UDP (`1.1.1.1:53` or game server) and ICMP.
2. **Verify Acceptance Criteria:**
   - `0.00%` packet loss across idle, download-loaded, and upload-loaded ICMP & UDP probes.
   - Upload bufferbloat and UDP jitter spikes drastically reduced compared to `00_baseline`.
   - `0` new Ethernet adapter Rx/Tx errors or discards, and stable WAN link (no retrains/drops).
   - Household check passes: LAN/Wi-Fi devices remain connected, DNS resolution via gateway succeeds (`0` failures), and HTTPS requests succeed.
3. **Deliver a concise summary report** (`OPTIMIZATION_REPORT.md`) with a Baseline vs. Final comparison table, list of kept vs. reverted changes, and rollback instructions.
