import Cocoa
import FlutterMacOS
import ServiceManagement

class MainFlutterWindow: NSWindow, NSWindowDelegate {
  private var statusItem: NSStatusItem?
  private var statusChannel: FlutterMethodChannel?
  private var menuBarEnabled: Bool = true
  private var closeToMenuBar: Bool = true
  private var hostSummaries: [[String: Any]] = []
  private var updateVersion: String = ""

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController

    let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    let targetW = min(1440.0, visible.width - 32.0)
    let targetH = min(900.0, visible.height - 32.0)
    let targetX = visible.origin.x + (visible.width - targetW) / 2.0
    let targetY = visible.origin.y + (visible.height - targetH) / 2.0
    self.setFrame(NSRect(x: targetX, y: targetY, width: targetW, height: targetH), display: true)

    self.title = "Octo"
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    let toolbar = NSToolbar(identifier: "VPSPilotCompactToolbar")
    toolbar.showsBaselineSeparator = false
    self.toolbar = toolbar
    if #available(macOS 11.0, *) {
      self.toolbarStyle = .unifiedCompact
    }
    self.minSize = NSSize(width: 760, height: 540)
    self.delegate = self

    RegisterGeneratedPlugins(registry: flutterViewController)
    setupStatusBarChannel(controller: flutterViewController)

    super.awakeFromNib()
  }

  private func setupStatusBarChannel(controller: FlutterViewController) {
    let channel = FlutterMethodChannel(
      name: "dev.vpspilot/status_bar",
      binaryMessenger: controller.engine.binaryMessenger
    )
    self.statusChannel = channel

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      if call.method == "updateStatusBar",
         let args = call.arguments as? [String: Any] {
        let enabled = args["enabled"] as? Bool ?? true
        let hideOnClose = args["closeToMenuBar"] as? Bool ?? false
        let title = args["title"] as? String ?? ""
        let hosts = args["hosts"] as? [[String: Any]] ?? []
        let updateVer = args["updateVersion"] as? String ?? ""
        DispatchQueue.main.async {
          self.applyStatusBarUpdate(
            enabled: enabled,
            closeToMenuBar: hideOnClose,
            title: title,
            hosts: hosts,
            updateVersion: updateVer
          )
        }
        result(nil)
      } else if call.method == "setLaunchAtLogin",
                let args = call.arguments as? [String: Any] {
        let enabled = args["enabled"] as? Bool ?? false
        if #available(macOS 13.0, *) {
          let service = SMAppService.mainApp
          do {
            if enabled {
              if service.status != .enabled {
                try service.register()
              }
              let ok = (service.status == .enabled)
              result([
                "ok": ok,
                "status": String(describing: service.status),
              ])
            } else {
              if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
              }
              result(["ok": true, "status": String(describing: service.status)])
            }
          } catch {
            result([
              "ok": false,
              "error": error.localizedDescription,
              "status": String(describing: service.status),
            ])
          }
        } else {
          result(["ok": false, "error": "requires_macos_13"])
        }
      } else if call.method == "getLaunchAtLoginStatus" {
        if #available(macOS 13.0, *) {
          let enabled = (SMAppService.mainApp.status == .enabled)
          result(enabled)
        } else {
          result(false)
        }
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func applyStatusBarUpdate(
    enabled: Bool,
    closeToMenuBar: Bool,
    title: String,
    hosts: [[String: Any]],
    updateVersion: String
  ) {
    self.menuBarEnabled = enabled
    self.closeToMenuBar = enabled && closeToMenuBar
    if let appDelegate = NSApp.delegate as? AppDelegate {
      appDelegate.closeToMenuBar = self.closeToMenuBar
    }
    self.hostSummaries = hosts
    self.updateVersion = updateVersion

    if !enabled {
      if let item = statusItem {
        NSStatusBar.system.removeStatusItem(item)
        statusItem = nil
      }
      return
    }

    if statusItem == nil {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      if let button = item.button {
        if let customImg = NSImage(named: NSImage.Name("MenuBarIcon")) {
          customImg.size = NSSize(width: 18, height: 18)
          customImg.isTemplate = true
          button.image = customImg
          button.imagePosition = .imageLeading
        } else if #available(macOS 11.0, *) {
          let img = NSImage(
            systemSymbolName: "terminal.fill",
            accessibilityDescription: "Octo"
          )
          img?.isTemplate = true
          button.image = img
          button.imagePosition = .imageLeading
        }
      }
      statusItem = item
    }

    if let button = statusItem?.button {
      button.title = title.isEmpty ? "" : " \(title)"
      button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    }

    rebuildMenu()
  }

  private func rebuildMenu() {
    let menu = NSMenu()

    if !updateVersion.isEmpty {
      let updateItem = NSMenuItem(
        title: "↑ 发现新版本 v\(updateVersion)（点击更新）",
        action: #selector(openUpdateDialog),
        keyEquivalent: ""
      )
      updateItem.target = self
      menu.addItem(updateItem)
      menu.addItem(NSMenuItem.separator())
    }

    let header = NSMenuItem(title: "Octo 节点状态", action: nil, keyEquivalent: "")
    header.isEnabled = false
    menu.addItem(header)

    if hostSummaries.isEmpty {
      let empty = NSMenuItem(title: "  暂无已添加主机", action: nil, keyEquivalent: "")
      empty.isEnabled = false
      menu.addItem(empty)
    } else {
      for h in hostSummaries {
        let name = h["name"] as? String ?? "-"
        let online = h["online"] as? Bool ?? false
        let detail = h["detail"] as? String ?? "未探测"
        let dot = online ? "●" : "○"
        let item = NSMenuItem(
          title: "\(dot) \(name)   \(detail)",
          action: #selector(showMainWindow),
          keyEquivalent: ""
        )
        item.target = self
        menu.addItem(item)
      }
    }

    menu.addItem(NSMenuItem.separator())

    let openItem = NSMenuItem(title: "显示主窗口", action: #selector(showMainWindow), keyEquivalent: "o")
    openItem.target = self
    menu.addItem(openItem)

    let refreshItem = NSMenuItem(title: "刷新全部节点", action: #selector(refreshAllHosts), keyEquivalent: "r")
    refreshItem.target = self
    menu.addItem(refreshItem)

    menu.addItem(NSMenuItem.separator())

    let quitItem = NSMenuItem(title: "退出 Octo", action: #selector(quitApp), keyEquivalent: "q")
    quitItem.target = self
    menu.addItem(quitItem)

    statusItem?.menu = menu
  }

  @objc private func showMainWindow() {
    NSApp.setActivationPolicy(.regular)
    NSApp.activate(ignoringOtherApps: true)
    self.makeKeyAndOrderFront(nil)
  }

  @objc private func openUpdateDialog() {
    showMainWindow()
    statusChannel?.invokeMethod("openUpdate", arguments: nil)
  }

  @objc private func refreshAllHosts() {
    statusChannel?.invokeMethod("refreshAll", arguments: nil)
  }

  @objc private func quitApp() {
    NSApp.terminate(nil)
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if menuBarEnabled && closeToMenuBar && statusItem != nil {
      self.orderOut(nil)
      NSApp.setActivationPolicy(.accessory)
      return false
    }
    return true
  }
}
