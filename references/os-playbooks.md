# OS & Ethernet Optimisation Playbooks (Windows, Linux, macOS)

Always record original values before changing anything, apply **one change at a time**, and immediately revert any tweak that increases packet loss, jitter, or loaded latency.

---

## 1. Windows 10 / 11

### A. Discovery & Snapshot
- Active Ethernet adapter & link speed/duplex:
  ```powershell
  Get-NetAdapter | Where-Object { $_.Status -eq 'Up' } | Select-Object Name, InterfaceDescription, LinkSpeed, FullDuplex, MacAddress
  Get-NetAdapterStatistics -Name "<AdapterName>"
  Get-NetIPConfiguration -InterfaceAlias "<AdapterName>"
  ```
- Active network-using processes & TCP/UDP endpoints:
  ```powershell
  Get-NetTCPConnection -State Established,SynSent | Group-Object OwningProcess | Sort-Object Count -Descending | Select-Object -First 15
  ```

### B. High-Confidence, Low-Risk Optimisations
1. **Close non-essential bandwidth consumers (session):**
   - Peripheral RGB/cloud helpers (e.g., HyperX NGENUITY, Logitech G HUB tray/agent, Razer Synapse, Armoury Crate web helpers).
   - Game-bar / store / media webviews (e.g., Spotify WebView, Xbox background transfers, OneDrive/Dropbox sync, cloud backup clients).
   - *Preserve:* Active games, Discord/TeamSpeak, browser/editor, anti-cheat trays (`vgtray.exe`, etc.), and core Windows UI.
2. **Stop background OS/app transfer services (requires Admin):**
   - Pause `BITS` (Background Intelligent Transfer Service), `DoSvc` (Delivery Optimization), and vendor updaters (`LGHUBUpdaterService`, `DSAUpdateService`, etc.) during gaming.
   - Set Delivery Optimization download mode to `0` (HTTP only, no P2P LAN/Internet sharing):
     `HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization\DODownloadMode = 0` (`DWORD`).
3. **Remove Windows 20% QoS bandwidth reservation (requires Admin):**
   - `HKLM:\SOFTWARE\Policies\Microsoft\Windows\Psched\NonBestEffortLimit = 0` (`DWORD`).

### C. Hardware-Dependent Tweaks (Test One-by-One & Auto-Revert on Regression)
Do **not** blindly apply these—test each individually and wait 5–10 seconds after any NIC bounce before measuring:
- `Multimedia\SystemProfile` (`NetworkThrottlingIndex`, `SystemResponsiveness`)
- NIC Advanced Properties (`EnableGreenEthernet` / EEE, `*FlowControl`, `*InterruptModeration`)
- TCP Registry (`TcpAckFrequency`, `TCPNoDelay`)

If any of these causes transient ARP/gateway drops, higher stopwatch ping, or lower throughput, restore the snapshotted original value and verify with a `_reverted` measurement run.

---

## 2. Linux (Ubuntu / Debian / Arch / Fedora)

### A. Discovery & Baseline
```bash
ip -br link show
ip route show default
ethtool <iface> | grep -E "Speed|Duplex|Link detected"
ss -tunap | head -n 30
```
- **Concurrent Upload + UDP/ICMP Baseline:**
  Run `curl -sS -o /dev/null --max-time 6 -T /dev/zero https://speed.cloudflare.com/__up` (or a generated 15 MB temp file) in the background while probing gateway ICMP (`ping -i 0.2 -c 25 <gw>`), external ICMP (`ping -i 0.2 -c 25 1.1.1.1`), and UDP DNS (`dig +tries=1 +time=1 @1.1.1.1 example.com`).

### B. Safe Optimisations
1. **Stop/pause background bandwidth hogs:** Check `nethogs` / `iftop` / `ss -tunap`; pause `packagekitd`, `unattended-upgrades`, cloud sync, or torrent daemons.
2. **Enable `fq_codel` or `cake` qdisc on the Ethernet interface** (reduces local egress queueing):
   ```bash
   sudo tc qdisc replace dev <iface> root fq_codel
   ```
3. **Disable Energy-Efficient Ethernet (EEE) only if tested clean:**
   ```bash
   sudo ethtool --set-eee <iface> eee off
   ```
   (Verify with `ping` + `ethtool -S <iface>` that link stays up with `0` errors; revert if unstable.)

---

## 3. macOS

### A. Discovery & Baseline
```bash
route -n get default
networksetup -listallhardwareports
ifconfig <enX> | grep -E "media|status|inet "
```
- Identify bandwidth-consuming processes with `nettop -P -L 1 -t external`.
- Run baseline latency + bufferbloat test using built-in `networkQuality -v` (macOS 12+) plus concurrent `curl` upload and `dig @1.1.1.1 example.com` / `ping -i 0.2 -c 25 <gw>`.

### B. Safe Optimisations
1. **Pause background bandwidth hogs:** Pause iCloud Drive / Photos sync (`bird`, `cloudd`), Time Machine backups (`tmutil stopbackup`), and automatic App Store / macOS downloads while gaming.
2. **Verify Ethernet service order:** Ensure wired Ethernet is prioritized above Wi-Fi (`networksetup -listnetworkserviceorder`).
3. **Disable Low Data Mode / Limit IP Address Tracking** on the Ethernet interface if they route traffic through extra proxies.
