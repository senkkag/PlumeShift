import Cocoa
import SwiftUI

enum Feature: String, CaseIterable, Identifiable {
  case switching, voice, pip, pinning, mirror, snapshot, profiles, badge
  var id: String { rawValue }
  var details: (String, String, String) {
    switch self {
    case .switching: return ("arrow.up.arrow.down", "アカウント切替", "⌃⌥⌘ ↑ ↓ で前後へ移動、1〜5 で直接指定")
    case .voice: return ("headphones", "通話に戻る", "⌃⌥⌘ Return で通話中のアカウントへ")
    case .pip: return ("pip", "配信を引き継ぐ", "切替中だけ純正PiPを他のアプリの上にも表示")
    case .pinning: return ("pin", "プレイヤーを固定", "⌃⌥⌘ P で純正ポップアウトを最前面に固定")
    case .mirror: return ("rectangle.on.rectangle", "ウィンドウのミラー", "選んだウィンドウを映像専用の小窓で表示")
    case .snapshot: return ("viewfinder", "静止画の固定", "選択範囲のスクリーンショットを手元に残す")
    case .profiles: return ("person.2", "追加プロフィール", "メニューバーで別の Phoenix ウィンドウを管理")
    case .badge: return ("sidebar.left", "Discord設定のボタン", "設定サイドバーのそばに PlumeShift を表示")
    }
  }
  var enabled: Bool { UserDefaults.standard.object(forKey: rawValue) as? Bool ?? true }
  func set(_ value: Bool) {
    UserDefaults.standard.set(value, forKey: rawValue)
    if !value && (self == .mirror || self == .snapshot) { pin.panel.close() }
    refreshMenu()
  }
}
struct SettingsView: View {
  @State private var revision = 0
  var body: some View {
    VStack(alignment: .leading, spacing: 18) {
      HStack {
        Image(systemName: "bird.fill").font(.title2).foregroundStyle(.mint)
        Text("PlumeShift").font(.system(size: 22, weight: .bold, design: .rounded))
        Spacer()
        Text("v0.2.0").foregroundStyle(.secondary)
      }
      if !AXIsProcessTrusted() || tap == nil {
        Button("アクセシビリティと入力監視を許可してから再起動してください ↗") {
          NSWorkspace.shared.open(
            URL(
              string:
                "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
      }
      Text("プラグイン").font(.headline)
      VStack(spacing: 0) {
        ForEach(Feature.allCases) { f in
          let d = f.details
          HStack(spacing: 14) {
            Image(systemName: d.0).frame(width: 24).font(.system(size: 17)).foregroundStyle(.mint)
            VStack(alignment: .leading, spacing: 4) {
              Text(d.1).font(.system(size: 14, weight: .semibold))
              Text(d.2).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(
              d.1,
              isOn: Binding(
                get: { f.enabled },
                set: {
                  f.set($0)
                  revision += 1
                })
            ).labelsHidden().toggleStyle(.switch).tint(.mint)
          }.padding(.horizontal, 16).frame(height: 56)
          if f != .badge { Divider().padding(.leading, 54) }
        }
      }.id(revision).background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 14))
      Text("変更は自動で保存されます。切替と配信の操作は Canary が前面のときに有効です。").font(.caption).foregroundStyle(.secondary)
    }.padding(24).frame(width: 510).background(Color(red: 0.08, green: 0.085, blue: 0.11))
      .preferredColorScheme(.dark)
  }
}

final class SettingsController: NSObject {
  private var window: NSWindow?
  private let badge = NSPanel(
    contentRect: NSRect(x: 0, y: 0, width: 144, height: 30),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  private var checking = false
  @objc func show() {
    badge.orderOut(nil)
    if window == nil {
      let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
      w.title = "PlumeShift"
      w.styleMask = [.titled, .closable]
      w.isReleasedWhenClosed = false
      w.appearance = NSAppearance(named: .darkAqua)
      w.center()
      window = w
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
  func start() {
    badge.isOpaque = false
    badge.backgroundColor = .clear
    badge.level = .floating
    badge.hidesOnDeactivate = false
    badge.isReleasedWhenClosed = false
    badge.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let button = NSButton(title: "PlumeShift  ·  設定", target: self, action: #selector(show))
    button.bezelStyle = .rounded
    button.bezelColor = NSColor.systemTeal
    button.font = .systemFont(ofSize: 12, weight: .semibold)
    button.frame = badge.contentView!.bounds
    badge.contentView?.addSubview(button)
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.poll() }
  }
  private func poll() {
    if importPreferences() {
      window?.contentViewController = NSHostingController(rootView: SettingsView())
    }
    guard Feature.badge.enabled, let pid = front(), AXIsProcessTrusted() else {
      badge.orderOut(nil)
      return
    }
    guard !checking else { return }
    checking = true
    DispatchQueue.global(qos: .utility).async {
      let frame = sidebar(pid)
      DispatchQueue.main.async {
        self.checking = false
        guard front() == pid, Feature.badge.enabled, let frame,
          let top = NSScreen.screens.first?.frame.maxY
        else {
          self.badge.orderOut(nil)
          return
        }
        let point = NSPoint(x: frame.minX + 12, y: top - frame.minY + 4)
        guard
          NSScreen.screens.contains(where: {
            $0.visibleFrame.contains(NSRect(origin: point, size: self.badge.frame.size))
          })
        else {
          self.badge.orderOut(nil)
          return
        }
        self.badge.setFrameOrigin(point)
        self.badge.orderFrontRegardless()
      }
    }
  }
}
// Phoenix exposes blank link names on some builds. Locate the settings
// dialog by structure and attach above the sidebar without covering links.
func sidebar(_ pid: pid_t) -> CGRect? {
  for w in pipWindows(pid) {
    guard let root = kids(w).first else { continue }
    for dialog in kids(root) where str(dialog, "Role") == "AXGroup" {
      let parts = kids(dialog)
      guard
        parts.contains(where: {
          str($0, "Role") == "AXButton"
            && ["閉じる", "Close"].contains(label($0).trimmingCharacters(in: .whitespaces))
        })
      else { continue }
      for item in parts where str(item, "Role") == "AXGroup" {
        let size = dims(item)
        guard size.width > 150, size.width < 420, size.height > 300 else { continue }
        let types = kids(item).map { str($0, "Role") }
        if types.contains("AXList") && types.contains("AXTextField") && types.contains("AXHeading")
        {
          return CGRect(origin: pos(item), size: size)
        }
      }
    }
  }
  return nil
}
