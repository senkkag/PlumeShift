import Cocoa

/// Phoenix owns each profile's accounts, login UI and keychain access.
final class Profiles: NSObject, NSMenuDelegate {
  static let shared = Profiles()
  let menu = NSMenu(title: "プロフィール")
  private let defaults = UserDefaults.standard
  private var running = [Int: Process]()
  private var count: Int { defaults.integer(forKey: "profileCount") }
  private var base: NSRunningApplication? {
    let saved = Set(
      (0..<count).compactMap { i -> pid_t? in
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[
          0]
        let lock = dir.appendingPathComponent("PlumeShift/Profiles/\(i+1)/instance")
        return (try? String(contentsOf: lock, encoding: .utf8)).flatMap { pid_t($0) }
      })
    return NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first { app in
      !saved.contains(app.processIdentifier)
        && !running.values.contains {
          $0.isRunning && $0.processIdentifier == app.processIdentifier
        }
    }
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    add("メインに戻る", 0)
    if count > 0 {
      for n in 1...count { add("プロフィール \(n)" + (running[n]?.isRunning == true ? "  •" : ""), n) }
    }
    menu.addItem(.separator())
    add("新しいプロフィールを追加…", -1)
  }
  func add(_ title: String, _ n: Int) {
    let item = menu.addItem(withTitle: title, action: #selector(pick(_:)), keyEquivalent: "")
    item.target = self
    item.tag = n
  }
  @objc func pick(_ item: NSMenuItem) {
    if item.tag == 0 {
      _ = base?.activate(options: [])
      return
    }
    let n = item.tag < 0 ? count + 1 : item.tag
    if item.tag < 0 {
      let notice = NSAlert()
      notice.messageText = "プロフィール \(n) を作成しますか？"
      notice.informativeText = "独立した Phoenix ウィンドウでログインします。純正の上限は各プロフィール5件です。"
      notice.addButton(withTitle: "追加")
      notice.addButton(withTitle: "キャンセル")
      guard notice.runModal() == .alertFirstButtonReturn else { return }
    }
    do { try open(n) } catch {
      let alert = NSAlert(error: error)
      alert.runModal()
    }
  }
  func open(_ n: Int) throws {
    guard n > 0, n <= count + 1 else { return }
    if let p = running[n], p.isRunning {
      _ = NSRunningApplication(processIdentifier: p.processIdentifier)?.activate(options: [])
      return
    }
    guard let url = base?.executableURL, url.path.contains("/phoenix-"),
      url.lastPathComponent == "Discord Canary"
    else {
      throw NSError(
        domain: "PlumeShift", code: 1,
        userInfo: [NSLocalizedDescriptionKey: "先にメインの Discord Canary (Phoenix) を開いてください。"])
    }
    let fm = FileManager.default
    let dir = try fm.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
    )
    .appendingPathComponent("PlumeShift/Profiles/\(n)", isDirectory: true)
    let home = dir.appendingPathComponent("home")
    let data = dir.appendingPathComponent("data")
    for folder in [dir, home, data] {
      try fm.createDirectory(
        at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
    // Respect the profile lock even after restarting the companion.
    let lock = dir.appendingPathComponent("instance")
    if let text = try? String(contentsOf: lock, encoding: .utf8), let pid = pid_t(text),
      let previous = NSRunningApplication(processIdentifier: pid),
      previous.bundleIdentifier == bundle
    {
      _ = previous.activate(options: [])
      return
    }
    let proc = Process()
    proc.executableURL = url
    proc.arguments = ["--multi-instance", "--no-tray"]
    var env = ProcessInfo.processInfo.environment
    env["HOME"] = home.path
    env["CFFIXED_USER_HOME"] = home.path
    env["LIBDISCORD_DATA_DIR"] = data.path
    proc.environment = env
    proc.standardOutput = FileHandle.nullDevice
    proc.standardError = FileHandle.nullDevice
    try proc.run()
    running[n] = proc
    try String(proc.processIdentifier).write(to: lock, atomically: true, encoding: .utf8)
    defaults.set(max(count, n), forKey: "profileCount")
  }
}
