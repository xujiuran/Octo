<p align="center">
  <img src="assets/icon/app_icon.png" width="88" alt="Octo" />
</p>

<h1 align="center">Octo</h1>

<p align="center">
  面向 <strong>macOS / Windows / Android</strong> 的开源跨平台轻量 VPS 运维工作台（Flutter + 纯 SSH，无需服务端 Agent）
</p>

核心理念是 **Action-First（快捷指令优先）**：把日常高频的 Docker 容器维护、Systemd 服务管理、SSH 隧道转发、端口占用排查、节点测速赛马与实验脚本变成一目了然的一键面板，交互式终端作为兜底工具。

## 核心特性

- **纯 SSH 零侵入连接池**：基于 `dartssh2`，支持密码 / 私钥（含 Passphrase）、多端口自动容灾回退，以及内置 HTTP / SOCKS5 代理（支持自动绕过局域网与 Tailscale 内网）。
- **节点监控看板与实时拓扑赛马**：
  - 一体化细线遥测条 + 2 列主机环形仪表卡片，单次 SSH 往返采集 CPU、内存、磁盘、负载、流量、TCP 连接数与 Top 进程。
  - **实时节点拓扑与延迟赛马**：45°/90° 规整折线拓扑图 + 并发吞吐/延迟竞速赛马模式。
- **自定义快捷指令引擎**：
  - 内置精选模板，支持 `{{变量名:默认值}}` 动态参数表单、命令预览、置顶常用操作与高危命令二次确认。
- **多维度运维工作台**：
  - **Docker 容器**、**Systemd 服务**、**SSH 本地端口转发隧道**、**监听端口占用面板**、**节点测速**、**配置快照对比**与兜底 **xterm 交互终端**。
- **桌面端原生体验**：
  - **三套协调主题**：冰川白、蓝灰双色、深空暗，侧边栏一键切换；支持自定义本地壁纸毛玻璃效果与可收起侧边栏。
  - **macOS 菜单栏常驻**（自适应黑白模板图标）、关闭窗口最小化到状态栏、开机自动启动与 GitHub Releases 静默更新检测。
- **配置扫描与安全备份**：
  - 一键扫描本机 `~/.ssh/config` 与 `known_hosts` 导入主机，支持 JSON 配置包导入/导出（不含敏感私钥与密码）。

## 下载安装

前往 [GitHub Releases](https://github.com/xujiuran/vps-pilot/releases) 下载对应平台安装包：

- **macOS**：`Octo-macOS.dmg`
- **Windows**：`Octo-Windows.zip`
- **Android**：`Octo-Android.apk`

## 本地运行

```bash
flutter pub get
flutter run -d macos    # 或 windows / android 设备
```

## 测试与静态检查

```bash
flutter analyze
dart test test/core_logic_test.dart        # 纯核心逻辑单测
flutter test test/state_behavior_test.dart test/widget_test.dart
```
