# DanVPN
Popover-only macOS menu-bar WireGuard client UI. Drives existing WireGuard.app
tunnels via `scutil --nc` — no keys, no entitlements, no account.
Staged connection verification: tunnel interface -> handshake (ping tunnel
gateway) -> traffic flowing -> public IP. Green only when fully verified;
handshake failure auto-deactivates and waits for manual retry.
Build: `./build.sh`
