# Router Optimisation Playbooks (Any Vendor / Firmware)

Always inspect the live router UI first before assuming menu names, form fields, or capabilities. Save screenshots or HTML snapshots of every page you modify so every change is 100% reversible.

---

## 1. Choosing the Right Anti-Bufferbloat Strategy

| Router Class / Firmware | Best Mechanism | Recommended Configuration |
|---|---|---|
| **OpenWrt, DD-WRT, FreshTomato, Asuswrt-Merlin, Ubiquiti UniFi/EdgeOS, MikroTik** | **SQM (`CAKE` or `fq_codel`)** | Enable SQM on the active WAN interface (`pppoe-wan`, `eth0`, etc.). Set Upload and Download to **85–90%** of measured line speed. Use `piece_of_cake.qos` (or `layer_cake.qos` with DiffServ4) + link-layer overhead (`pppoe-ptm` / `44` for VDSL2, `18`–`22` for DOCSIS, `44` for Fiber/Ethernet). |
| **Gaming Routers (ASUS ROG, Netgear Nighthawk, TP-Link Archer, FRITZ!Box)** | **Adaptive QoS / Dynamic QoS / Prioritization** | Set manual bandwidth limits to **85%** of measured upload (and 90% download if stable). Put Gaming / Real-Time UDP in highest priority and assign the PC's static IP to the gaming priority tier. |
| **ISP / xDSL / Fiber Gateways (Realtek/Broadcom UIs, TP-Link/VN020, ZTE, Huawei, Sagemcom)** | **Traffic Control (HTB) + IP QoS** | See **Section 2 (ISP Router Pitfall)** below—global caps alone often fail to stop TCP upload bursts! |

---

## 2. Critical Pitfall on ISP / Consumer Routers: Global Cap vs. Per-Protocol Rules

On many Realtek/Broadcom ISP gateways (e.g., `ipqostc.htm` + `ipqos.htm`), setting only a global upload cap (`total=6800`) **does not enforce a ceiling on bulk TCP uploads** unless per-protocol traffic-control rules are also bound to the active WAN interface (e.g., `pppoe2` / `wan0`).

**Proven Fix Pattern:**
1. **Global Traffic Control:** Set Upload Total to ~80–85% of measured uplink. Start with Download Total = `0` (unlimited) unless download bufferbloat is severe—software download policing on low-CPU ISP routers often causes packet loss (`>5%`).
2. **Per-Protocol Upload Rules (bound to the active WAN interface):**
   - **Rule 1 (`TCP`):** `uprateFloor` = ~10% of uplink, `uprateCeiling` = **65–75% of uplink** (`down=0`). This stops bulk TCP uploads (cloud sync, streams, browser uploads) from ever filling the ISP/DSLAM buffer.
   - **Rule 2 (`UDP`):** `uprateFloor` = **25–30% of uplink**, `uprateCeiling` = **75–80% of uplink** (`down=0`). Guarantees gaming/VoIP/DNS UDP packets never starve.
3. **IP QoS Priority Rule:** Enable IP QoS (`Strict Priority`) and add a highest-priority (`p0`) rule for `<PC_STATIC_IP>/32` matching `UDP`.
4. **Verify with Live UDP Under Parallel TCP Upload Saturation:** Run two concurrent TCP uploads while sending UDP probes (`1.1.1.1:53` or a game server). Confirm TCP speed is actually capped and UDP packet loss is `0.00%` with minimal latency increase (`<10 ms` bloat).

---

## 3. Additional Router Hygiene Checks

- **Static DHCP Lease:** Bind the PC's Ethernet MAC address to a fixed IPv4 inside the LAN subnet so QoS and port rules never drift.
- **NAT ALGs (Application Layer Gateways):** Disable legacy ALGs (`SIP`, `H.323`, `ICQ`, `MSN`) that interfere with UDP/VoIP/gaming packets; keep `IPsec`, `L2TP`, `PPTP`, `FTP`, `RTSP` unless confirmed unused.
- **UPnP:** Enable and bind explicitly to the active WAN interface (if the UI exposes an interface selector) so games get Open NAT without exposing unused WAN interfaces.
- **Double-NAT Check:** If the router's WAN IP is private (`10.x.x.x`, `192.168.x.x`, `172.16-31.x.x`) or CGNAT (`100.64.0.0/10`), note this to the user—bridging the upstream modem or placing this router in DMZ may be needed for Open NAT.
- **DNS:** Test gateway DNS latency before and after switching to Cloudflare (`1.1.1.1` / `1.0.0.1`), Google (`8.8.8.8` / `8.8.4.4`), or Quad9 (`9.9.9.9`). Keep whichever has `0` failures and lowest latency from the user's region.
- **Persistence:** Many embedded routers keep changes in RAM until a separate **Save / Commit / Apply to Flash** button is triggered. Always commit after verification passes.
