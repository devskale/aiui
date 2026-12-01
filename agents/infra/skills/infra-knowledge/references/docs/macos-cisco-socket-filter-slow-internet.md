# ⚠️ IMPORTANT CULPRIT — Cisco Socket Filter Throttling macOS Internet

> **Field guide:** when a Mac suddenly has catastrophic internet throughput but
> pings are fine, **stop blaming the router and DNS**. The real offender is a
> stuck **Cisco Secure Client socket filter** system extension. This doc exists
> so future-me doesn't lose half a day re-discovering it.

**Machine this hit:** jMacAir (MacBook Air, M2, macOS 27.0 beta / build 26A5378j — same
"won't unload network extensions" bug class as macOS 26 Tahoe).
**Date:** 2026-07-12. **Severity: high** — turned a fast link into a 66 KB/s crawl.

---

## TL;DR

- **Symptom:** internet feels "broken", pages time out, downloads crawl.
- **Misdirection:** router (`192.168.0.1`) and DNS (`1.1.1.1`/`8.8.8.8`) are **fine** — pings are 5–12 ms, 0% loss, DNS resolves in 90 ms.
- **Smoking gun:** a 10 MB download runs at **66 KB/s** instead of ~11 MB/s. Latency is healthy, throughput is destroyed → something is **filtering/throttling every packet**.
- **Culprit:** `com.cisco.anyconnect.macos.acsockext` — the **Cisco Secure Client Socket Filter** system extension, running as PID 593 and burning 36+ CPU-min. Load average ~4.0 on an M2.
- **Why you "can't disconnect" it:** two compounding facts (see below): (1) `systemextensionsctl uninstall` is **blocked by SIP**, and (2) the **macOS Tahoe (26) bug "Tahoe Won't Unload Network Extensions"** breaks the on/off toggle in System Settings.
- **Fix that works (preferred):** deactivate the filter with Cisco's own `-deactivateExt` flag — **keeps the Cisco app installed** for TU Vienna, SIP-friendly, no full uninstall: `sudo "/Applications/Cisco/Cisco Secure Client - Socket Filter.app/Contents/MacOS/Cisco Secure Client - Socket Filter" -deactivateExt` then reboot. (Fallback: the GUI uninstaller, which is what we actually did this time.)
- **Result:** 66 KB/s → **~11 MB/s (≈170× faster)**, load avg 4.02 → 2.73, immediately.

---

## The ranked culprit list (what actually matters)

| Extension / process | Running? | Actively throttling? | Action |
|---|---|---|---|
| **Cisco Secure Client — Socket Filter** (`acsockext`) | ✅ yes, 36 CPU-min | **YES — the culprit** | **Uninstall via official uninstaller** |
| Tailscale network extension | running, but `tailscale status` = stopped | no | leave / already stopped |
| Proton VPN WireGuard extension | registered, **no process** | no (orphan, not filtering) | defer; reinstall+uninstall to clean |

> The instinct to "remove Proton, disable Tailscale" was a red herring. Only
> **Cisco's socket filter** had a live process burning CPU and intercepting
> traffic. Tailscale was already stopped; Proton's extension was an orphaned
> registration with no running process.

---

## Why the obvious "just turn it off" levers don't work

### 1. `systemextensionsctl uninstall` is blocked by SIP (by design)
```
$ systemextensionsctl uninstall DE8Y96K9QP com.cisco.anyconnect.macos.acsockext
At this time, this tool cannot be used if System Integrity Protection is enabled.
```
Confirmed by Graham Pugh ("the command requires SIP disabled") and Apple
Community threads. On a normally-secured Mac, **you cannot remove a system
extension from the CLI** — only the owning app can. **Do NOT disable SIP** for
this; it's not worth it.

### 2. The System Settings toggle is broken on the Tahoe beta
Toggles moved to **System Settings → General → Login Items & Extensions →
Network Extensions** (since macOS 15 Sequoia). Under macOS 26 Tahoe there is a
known bug — [Michael Tsai, "Tahoe Won't Unload Network Extensions" (Oct 2025)](https://mjtsai.com/blog/2025/10/20/tahoe-wont-unload-network-extensions/):
apps can't reliably unload/uninstall their network extensions, and the toggle
becomes unresponsive. This is exactly why the filter "couldn't be disconnected"
after a beta update, and why Proton's extension became orphaned when its app
was deleted.

### 3. Killing the process doesn't stick
`sudo kill <pid>` — the OS (`nesessionmanager`) **auto-restarts** system
extensions. Waste of time. The uninstaller is the real lever.

---

## The fix (SIP-friendly — pick one)

> **Going forward, use Option A.** It keeps Cisco installed, so you never have to
> reinstall for TU Vienna. (We already fully uninstalled Cisco during this
> incident, so the *next* TU session requires a one-time reinstall from TU Wien
> ZID — after that, switch to Option A.)

### Option A (preferred): deactivate the filter, keep Cisco installed
Cisco ships a `-deactivateExt` flag on the Socket Filter app that asks macOS to
unload the extension through the sanctioned API — **no SIP disable, no full
uninstall, Cisco app stays for the next TU Vienna session** (ref: Graham Pugh,
Apple Community).

```bash
# Deactivate the socket filter (prompts for admin password)
sudo "/Applications/Cisco/Cisco Secure Client - Socket Filter.app/Contents/MacOS/Cisco Secure Client - Socket Filter" -deactivateExt
# → state becomes [terminated waiting to uninstall on reboot]
systemextensionsctl list | grep -i cisco
sudo reboot    # finalize; filter gone, Cisco app still installed
```

To turn the filter **back on** for TU Vienna: just launch Cisco Secure Client and
connect — it re-activates the extension automatically. Then `-deactivateExt` +
reboot again when you're done. This is the clean on/off cycle.

### Option B (what we did this time): full uninstall via the GUI
Use only if `-deactivateExt` isn't available in your Cisco version, or you want
Cisco fully gone.

```bash
open "/Applications/Cisco/Uninstall Cisco Secure Client.app"   # click Uninstall, enter Mac password
systemextensionsctl list | grep -i ciso   # → [terminated waiting to uninstall on reboot]
sudo reboot    # finalize removal
```

To bring Cisco back later: reinstall Cisco Secure Client (TU Wien ZID download)
→ connect as usual.

### Bonus: stop the socket filter from loading at all
A known admin workaround sets `kext=1` in Cisco's socket-filter config, which
prevents the network extension from loading while leaving VPN functional (ref:
Apple Community). **Verify against your Cisco version first:**
```bash
echo "kext=1" | sudo tee /opt/cisco/anyconnect/acsock.cfg        # older path
# echo "kext=1" | sudo tee /opt/cisco/secureclient/kdf/acsock.cfg # newer Cisco Secure Client
```

### Cleaning up the Proton orphan (optional, not performance-critical)
Proton's app was already deleted, so its extension is orphaned. The clean
removal is: **reinstall Proton VPN → run its uninstaller** (the app's own
uninstall path is the SIP-friendly one). Leaving it is harmless — no process
runs, so it does not throttle.

---

## Known issue? Who fixes it — Apple or Cisco?

**Yes — this is a documented, known defect, and it is Apple's to fix, not Cisco's.**

The socket filter is a client of Apple's **Network Extension / Endpoint Security
framework**. Every failure in this incident lives in Apple's layer:

1. **macOS 26/27 Tahoe-line beta: network filters cause slowdowns/failures.**
   An Apple Developer Forums report on "macOS 26.4 Beta (Tahoe)" describes
   exactly our symptom: the network filter "causes network failures or
   slowdowns … Chrome failing to access websites."
   ([Apple Developer Forums #817008](https://developer.apple.com/forums/thread/817008))
2. **"Tahoe Won't Unload Network Extensions."** macOS 26 (and earlier 15.3)
   doesn't reliably uninstall/unload a system extension when its app is removed
   or toggled off — the extension keeps running "long after you thought you had
   uninstalled the app." This is why the filter stayed on while not connected
   to TU, and why Proton's extension became an orphan.
   ([Michael Tsai, citing obdev / Norbert Heger "Deletion Impossible 2"](https://mjtsai.com/blog/2025/10/20/tahoe-wont-unload-network-extensions/))
3. **`systemextensionsctl uninstall` is SIP-gated by Apple design**, and the
   System Settings toggle (General → Login Items & Extensions → Network
   Extensions) is just the GUI for the same broken unload path.

**Verdict:**
- **Apple** owns the root cause: the framework unload bug + the Tahoe-line
  filter-slowdown regression + the SIP/CLI restrictions. File it via **Feedback
  Assistant** (it's a beta — Apple normally squashes these during the beta cycle
  or in a point release). Cisco literally cannot fix this part.
- **Cisco** can't fix Apple's framework, but it *does* ship the coping mechanism:
  the `-deactivateExt` flag and the `acsock.cfg` `kext=1` switch. Cisco could
  also tune its filter's pass-through efficiency — but the "stuck-on /
  can't-unload / Tahoe slowdown" defects are Apple's regression.

**In one line: wait for Apple to fix macOS (next beta / stable), and use Cisco's
`-deactivateExt` to cope in the meantime.**

---

## Diagnostic playbook (reproduce / verify in ~30 seconds)

```bash
# 1) Is throughput actually destroyed? (the real test — don't trust ping alone)
curl -so /dev/null -w "speed: %{speed_download} B/s  time: %{time_total}s\n" \
  https://speed.cloudflare.com/__down?bytes=10000000
#   Bad:  ~66_000 B/s            Good: ~11_000_000 B/s

# 2) Confirm pings/DNS are fine (rules out router + DNS)
ping -c 4 192.168.0.1          # gateway, ~5 ms
ping -c 4 1.1.1.1              # ~12 ms
time nslookup google.com       # ~90 ms

# 3) List active network extensions — who is registered + enabled?
systemextensionsctl list | grep -iE 'cisco|proton|tailscale'

# 4) Who is actually running and eating CPU?
ps aux | grep -iE 'cisco|anyconnect|acsockext' | grep -v grep
uptime                         # load avg ~4 on an idle M2 = red flag
```

### Decision rule
> Healthy ping + healthy DNS + **trashed throughput** ⇒ suspect a **network
> filter / socket filter / VPN system extension**, not the router. Find the one
> with a live process and high CPU, and uninstall it via its app's own
> uninstaller.

---

## Measured before / after (2026-07-12, jMacAir)

| Metric | Before (Cisco filter active) | After (Cisco uninstalled) |
|---|---|---|
| 10 MB download speed | 66 KB/s | **~11 MB/s** |
| 10 MB download time | 2 min 31 s | **0.89 s** |
| Speedup | — | **≈170×** |
| Load average (idle M2) | 4.02 | 2.73 (falling) |
| Ping gateway | 5–27 ms | unchanged (was never the problem) |
| Ping 1.1.1.1 | ~12 ms | unchanged |
| DNS resolve | ~90 ms | unchanged |

---

## Lessons / red flags to remember

1. **Ping being fine ≠ internet being fine.** Always measure *throughput*, not
   just latency. A socket filter murders throughput while leaving ICMP intact.
2. **Three stacked network extensions** (Tailscale + Proton + Cisco) is a
   recipe for pain. Prefer one VPN at a time.
3. **Stacked filters also break your own tooling:** during this incident,
   `web-search` and `fetch-url` kept timing out — not because the tools were
   broken, but because the Cisco filter was throttling the very HTTP requests
   they make. Slow network poisons all network-dependent diagnostics.
4. **On macOS 26 Tahoe beta, the Network Extensions toggle is unreliable.** If
   a filter won't turn off, go straight to the owning app's **uninstaller**;
   don't waste time on `systemextensionsctl` (SIP-blocked) or `kill` (restarts).
5. **Security:** passwords typed into a chat session should be rotated
   afterward (System Settings → Users & Groups).

---

## References

1. **Michael Tsai — *Tahoe Won't Unload Network Extensions*** (Oct 20, 2025):
   https://mjtsai.com/blog/2025/10/20/tahoe-wont-unload-network-extensions/
   — cites obdev / Norbert Heger, *Deletion Impossible 2*: macOS 26 Tahoe fails
   to remove a system extension when its app is deleted; the extension keeps
   running.
2. **Apple Developer Forums — *Network extension caused network failure/slowdown,
   macOS 26.4 Tahoe Beta***: https://developer.apple.com/forums/thread/817008
   — the exact symptom: a network filter causing slowdowns/failures on the
   Tahoe beta.
3. **Graham Pugh — *How to script the uninstallation of macOS System
   Extensions*** (2021):
   https://grahamrpugh.com/2021/04/06/delete-system-extension-command-line.html
   — the SIP block on `systemextensionsctl uninstall`; the Cisco `-deactivateExt`
   flag; the AppleScript "trash the app" method.
4. **Cisco — *Cisco Secure Client Admin Guide, "macOS 11 and later"***:
   https://www.cisco.com/c/en/us/td/docs/security/vpn_client/anyconnect/Cisco-Secure-Client-5/admin/guide/b-cisco-secure-client-admin-guide-5-0/macos11-on-ac.html
   — confirms Cisco uses a network system extension, "Cisco Secure Client -
   Socket Filter".
5. **Apple Community — *Can't remove anyconnect Content Filter on macOS***:
   https://discussions.apple.com/thread/255549764
   — community `-deactivateExt` + `acsock.cfg` `kext=1` workaround.
6. **Apple Developer Forums — *Unloading a system extension***:
   https://developer.apple.com/forums/thread/124001
   — general difficulty unloading system extensions.
