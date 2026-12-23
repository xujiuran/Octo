# VPS Pilot

一个面向 **Android / macOS / Windows** 的开源跨平台轻量 VPS 管理工具（Flutter + 纯 SSH，无需在服务端安装任何 Agent）。

核心理念是 **Action-First（快捷指令优先）**：把日常高频的博客构建、Docker 容器维护、代理服务启停、AI 脚本运行变成可配置的一键卡片，交互式终端作为兜底工具。

## 已实现 MVP 功能

- **纯 SSH 连接池**：基于 `dartssh2`，支持密码与 SSH 私钥（含 Passphrase），单主机复用长连接与心跳保活。
- **自定义快捷指令引擎**：
  - 内置「博客」「Docker」「代理」「AI」「系统」精选模板，可自由增删改与置顶。
  - 支持 `{{变量名:默认值}}` 模板语法（工作目录和命令正文均支持），执行时自动弹出参数表单与最终命令预览。
  - 支持「实时输出」「状态徽章」「静默提示」三种展示模式，以及高危命令二次确认。
- **轻量服务器状态概览**：单次 SSH 往返采集 CPU、内存、磁盘、系统负载与运行中的 Docker 容器数。
- **配置导入与导出**：
  - 桌面端（macOS / Windows / Linux）一键扫描 `~/.ssh/config` 导入主机。
  - 支持全平台选择 SSH Config 文件导入，以及 JSON 配置包导入/导出（不含敏感私钥和密码）。
- **兜底交互终端**：基于 `xterm`，附带移动端常用快捷按键栏（Ctrl+C / Tab / Esc / 方向键等）。
- **三端自适应布局**：桌面端三栏工作台（主机列表 + 指令网格 + 实时日志控制台），移动端底部导航 + 底部日志抽屉。

## 本地运行

```bash
flutter pub get
flutter run -d macos    # 或 windows / android 设备
```

## 测试与静态检查

```bash
flutter analyze
flutter test
```
