# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

An individual developer and homelab/VPS tinkerer running personal servers (2–5+ Linux VPS nodes) primarily on macOS desktop, with secondary Windows and Android builds. Uses Octo daily to monitor node health, switch between hosts, run one-click custom SSH commands, manage Docker/Systemd services, open local SSH port-forwarding tunnels, inspect listening ports, run network speed/latency diagnostics, and diff host snapshots.

## Product Purpose

Octo is a fast, agentless, cross-platform VPS command deck built on pure SSH (`dartssh2`). Success means checking fleet health, launching a tunnel, or executing a parameterized command in one or two clicks without opening a terminal or installing any server-side agent.

## Positioning

Unlike bloated web panels that require server agents or raw terminal multiplexers that force repetitive typing, Octo turns local SSH configs and custom parameterized commands into a visual, desktop-native operations deck with built-in SOCKS5/HTTP proxy dialing, live topology & speed racing, local port-forwarding, and host snapshot diffs.

## Operating Context

- Primary daily environment: macOS desktop (often alongside Clash proxy, Tailscale, browser tabs, and menu bar utilities like Mole and magpie).
- Frequent short sessions: quick fleet glance from the macOS menu bar or Dock, switching between Dashboard, Host Workbench (7 tabs: Commands, Docker, Services, Tunnels, Ports, Speed Test, Snapshots), Output Console, Terminal, and Settings.
- Secondary platforms: Windows desktop and Android mobile.

## Capabilities and Constraints

- Pure Flutter desktop + mobile app (`flutter_riverpod`, `dartssh2`), zero server-side agent.
- Must preserve all existing functional capabilities: Fleet Dashboard, Live Mesh Topology & Speed Race, 7-tab Host Workbench, Output Console, Interactive Terminal, Local SSH Proxy & Failover, Launch-at-Login, macOS Menu Bar status item, GitHub Releases auto-updater, JSON backup/restore, and SSH config/LAN scanning.
- Strict privacy constraint: zero personal IPs, domains, SSH keys, or tokens committed to the public repository.
- Existing old theme presets (cyberNeon, aurora, matrix, ember) are explicitly discarded in favor of a fresh, cohesive visual world designed around Octo.

## Brand Commitments

- **Name**: `Octo`
- **Mascot & Icon**: Minimalist warm-ivory paper (`#FBF9F4`) + warm charcoal-ink (`#1A1917`) smiling octopus silhouette (`assets/icon/app_icon.png` and monochrome macOS menu bar template `MenuBarIcon`).
- **Aesthetic Kinship**: Sits naturally alongside artisanal macOS indie utilities (`Mole`, `magpie`, `DeepSeek` minimalist icon language).
- **Retained Feature**: Live Mesh Topology view must be preserved.

## Evidence on Hand

- Live Flutter codebase (`vps_pilot/`) with 15 passing core unit tests (`test/core_logic_test.dart`).
- Authored Octo mascot app icon (`assets/icon/app_icon.png`) and macOS menu bar template (`macos/Runner/Assets.xcassets/MenuBarIcon.imageset/`).

## Product Principles

1. **Action-First**: High-frequency SSH operations, tunnels, and refreshes stay one click away.
2. **Agentless Simplicity**: Everything works over standard SSH with zero remote setup.
3. **Calm Precision**: High-density telemetry and controls stay scannable, legible, and free of visual noise.
4. **Artisanal Craft**: The entire app—from menu bar icon to dashboard, workbench, dialogs, and themes—speaks one unified Octo design language.
