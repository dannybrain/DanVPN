# DanVPN

Popover-only macOS menu-bar WireGuard client UI. Drives existing WireGuard.app
tunnels via `scutil --nc` — no keys, no entitlements, no account.

WireGuard is stateless: an "active" tunnel does not mean a handshake happened.
DanVPN verifies in stages and only turns green when fully working:

1. Tunnel interface up
2. Handshake verified (ping tunnel gateway)
3. Traffic flowing
4. Public IP via tunnel

Handshake failure auto-deactivates the tunnel and waits for a manual retry.

| Connected | Connecting | Handshake failed | Not connected |
|---|---|---|---|
| ![Connected](screenshots/connected.svg) | ![Connecting](screenshots/connecting.svg) | ![Failed](screenshots/failed.svg) | ![Disconnected](screenshots/disconnected.svg) |

Build: `./build.sh` (requires Xcode Command Line Tools)
