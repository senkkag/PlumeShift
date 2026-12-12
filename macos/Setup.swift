import Cocoa
import CryptoKit

enum Setup {
  static let names = ["plumeshift", "plumeshift-logger"]
  static var home: URL {
    let env = ProcessInfo.processInfo.environment
    if let path = env["PHOENIX_HOME"] { return URL(fileURLWithPath: path) }
    let root =
      env["LIBDISCORD_DATA_DIR"].map { URL(fileURLWithPath: $0) }
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("libdiscord")
    return root.appendingPathComponent("sunbird")
  }
  static func install(_ folder: URL) throws {
    let files = try names.map { name -> (URL, Data) in
      guard let src = Bundle.main.url(forResource: name, withExtension: "wasm") else {
        throw CocoaError(.fileNoSuchFile)
      }
      let data = try Data(contentsOf: src)
      guard data.starts(with: [0, 97, 115, 109]) else { throw CocoaError(.fileReadCorruptFile) }
      let dest = folder.appendingPathComponent(name + ".wasm")
      if FileManager.default.fileExists(atPath: dest.path) && (try? Data(contentsOf: dest)) != data
      {
        let digest = SHA256.hash(data: try Data(contentsOf: dest)).map {
          String(format: "%02x", $0)
        }.joined()
        let backup = folder.appendingPathComponent(name + "." + digest + ".bak")
        if !FileManager.default.fileExists(atPath: backup.path) {
          try FileManager.default.copyItem(at: dest, to: backup)
        }
      }
      return (dest, data)
    }
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (dest, data) in files { try data.write(to: dest, options: .atomic) }
  }
  static func prompt() {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "PlumeShift を Discord に追加"
    let launcher = ["/Applications/Sunbird.app", NSHomeDirectory() + "/Applications/Sunbird.app"]
      .first { FileManager.default.fileExists(atPath: $0) }
    let missing =
      launcher == nil
      || (launcher.flatMap {
        try? String(contentsOfFile: $0 + "/Contents/MacOS/sunbird", encoding: .utf8)
      }?.contains("discord='/Applications/Discord Phoenix.app'") == true
        && !FileManager.default.fileExists(atPath: "/Applications/Discord Phoenix.app"))
    alert.informativeText =
      "設定と履歴をまとめて追加します。履歴の記録は初期状態でオフです。"
      + (missing
        ? "\n\nSunbird または起動先が見つかりません。Discord を終了してからパッチを適用し、公式インストーラーで推奨版を選んでください。"
        : "\n\n適用後は Sunbird から Discord を起動し直してください。")
    alert.addButton(withTitle: "パッチを適用")
    if !missing { alert.addButton(withTitle: "Sunbird を再セットアップ") }
    alert.addButton(withTitle: "キャンセル")
    let result = alert.runModal()
    guard result == .alertFirstButtonReturn || (!missing && result == .alertSecondButtonReturn)
    else { return }
    do {
      try install(home.appendingPathComponent("plugins"))
      UserDefaults.standard.set("0.2.0", forKey: "installedVersion")
      if missing || result == .alertSecondButtonReturn {
        guard let url = Bundle.main.url(forResource: "InstallSunbird", withExtension: "command"),
          NSWorkspace.shared.open(url)
        else { throw CocoaError(.fileNoSuchFile) }
      }
      let done = NSAlert()
      done.messageText = "プラグインを配置しました"
      done.informativeText =
        "セットアップ後、Sunbird から Discord を起動し直し、ユーザー設定 → Sunbird → Plugins で PlumeShift を有効にしてください。PlumeShift Logger の記録は設定から開始できます。"
      done.runModal()
    } catch { NSAlert(error: error).runModal() }
  }
}
