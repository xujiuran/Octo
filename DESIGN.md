# Octo — Design System (`DESIGN.md`)

> Documented design language for **Octo**, an agentless cross-platform SSH & VPS operations cockpit (macOS, Windows, Android).

---

## 1. Brand Identity
- **Name**: **Octo** (little smiling octopus mascot — evokes multi-tentacle parallel VPS orchestration, SSH tunnels, Docker containers, and speed racing).
- **App Icon**: Minimalist warm-ivory paper (`#FAF7F0`) + charcoal-ink smiling octopus (`assets/icon/app_icon.png`), aligned with artisanal macOS utility icons (`Mole`, `magpie`, `DeepSeek`).
- **macOS Menu Bar Icon**: Transparent monochrome template silhouette (`MenuBarIcon.imageset`, `isTemplate = true`), adapting automatically to light/dark menu bars.

---

## 2. Color System (3 Cohesive Octo Themes)

All legacy neon/cyber themes were retired in favor of three disciplined, zero-glare operational themes centered on **Glacier White** and **Apple Blue / Indigo**:

| Token | 1. 冰川白 (`glacierLight`) | 2. 蓝灰双色 (`midnightSplit`) | 3. 深空暗 (`deepSpaceDark`) |
| --- | --- | --- | --- |
| **Workspace Canvas** | `#F5F7FB` | `#F5F7FB` | `#0D1117` |
| **Card Surface** | `#FFFFFF` | `#FFFFFF` | `#151B23` |
| **Subtle Surface** | `#F8FAFC` | `#F8FAFC` | `#1C2430` |
| **Sidebar Surface** | `#EDF1F7` | `#111827` | `#090C11` |
| **Sidebar Active Row** | `#FFFFFF` | `#1E293B` | `#161D27` |
| **Primary Accent (Apple Blue)** | `#2563EB` | `#2563EB` | `#3B82F6` |
| **Secondary Accent (Indigo)** | `#4F46E5` | `#4F46E5` | `#6366F1` |
| **Hairline Border** | `#E2E8F0` | `#E2E8F0` | `#252E3D` |
| **Primary Text** | `#0F172A` | `#0F172A` | `#F1F5F9` |
| **Muted Text** | `#64748B` | `#64748B` | `#8B98AA` |
| **Online / Healthy** | `#059669` | `#059669` | `#10B981` |
| **Warning / High Load** | `#D97706` | `#D97706` | `#F59E0B` |
| **Offline / Danger** | `#DC2626` | `#DC2626` | `#EF4444` |

### Frosted-Glass Custom Wallpaper Support
When a user selects a local custom wallpaper in Settings, each theme automatically activates its paired translucent glass palette (`glacierLightGlass`, `midnightSplitGlass`, `deepSpaceDarkGlass`) with `BackdropFilter` blur on cards and top bars, while keeping the sidebar cleanly translucent without heavy haze.

---

## 3. Layout & Structural Craft
- **Full-Height Collapsible Sidebar (`228px`)**: Extends behind macOS traffic lights, featuring a top-right collapse toggle, Octo brand header + version pill, live per-host latency pills (`142ms`), and a 3-theme quick switcher strip above Settings.
- **Bento Cockpit Hero Row (5:7 Split)**:
  - **Left (Octo Cluster Health Card)**: Features the real Octo mascot icon with live status dot, bold tabular availability percentage, ops stats summary, and a 2×2 cluster telemetry grid (Memory, Running Docker, Outbound/Inbound Traffic).
  - **Right (Embedded Live Mesh Topology Card)**: Live animated 45°/90° transit-line topology (`本机 Mac → VPS Nodes → Cloudflare`) right on the home screen; clicking any node jumps to its workbench, and the `全节点赛马` button launches the full interactive speed-race arena.
- **3-Column Equal-Height Host Matrix**: Compact Bento host cards (`3` cols on desktop, `2` on medium, `1` on mobile) with clean horizontal CPU / Memory / Disk progress bars, exact tabular metrics, inline offline recovery actions, and `终端` / `工作台` footers.
- **「触手速达」Quick Dock Bar**: Bottom horizontal action dock surfacing pinned one-click SSH commands and active/saved local SSH tunnels (click running tunnel to open directly in browser).

---

## 4. Typography & Numeric Discipline
- **UI Font**: Native system sans (`SF Pro Text` / `PingFang SC` on macOS, `Segoe UI` on Windows).
- **Telemetry & Addresses**: Monospace with `FontFeature.tabularFigures()` on all latencies, percentages, traffic totals, IPs, and memory counters to prevent layout jitter during live SSH refreshes.
