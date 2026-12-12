import AVFoundation
import Cocoa
import ScreenCaptureKit

typealias E = AXUIElement
func attr(_ e: E, _ k: String) -> CFTypeRef? {
  var v: CFTypeRef?
  AXUIElementCopyAttributeValue(e, k as CFString, &v)
  return v
}
func kids(_ e: E) -> [E] { attr(e, "AXChildren") as? [E] ?? [] }
func str(_ e: E, _ k: String) -> String { attr(e, "AX" + k) as? String ?? "" }
func label(_ e: E) -> String { str(e, "Title") + " " + str(e, "Description") }
@_silgen_name("target") func target(
  _ ids: UnsafePointer<UInt64>, _ n: Int, _ active: Int, _ dir: Int32
) -> Int32
@_silgen_name("hotkey") func hotkey(_ key: Int32, _ mods: UInt64) -> Int32
let bundle = "com.hnc.DiscordCanary"
func front() -> pid_t? {
  guard let a = NSWorkspace.shared.frontmostApplication,
    [bundle, "com.discord.DesktopGpui"].contains(a.bundleIdentifier ?? "")
      || (a.bundleIdentifier?.hasPrefix("com.hnc.Discord") == true
        && (a.bundleURL?.lastPathComponent == "Sunbird.app"
          || a.executableURL?.path.contains("/phoenix-") == true))
  else {
    return nil
  }
  return a.processIdentifier
}
func find(_ e: E, _ role: String, _ labels: [String], _ depth: Int = 6) -> E? {
  let r = str(e, "Role")
  if r == role && labels.contains(label(e).trimmingCharacters(in: .whitespaces)) { return e }
  if depth <= 0 || ["AXMenuBar", "AXOutline", "AXScrollArea", "AXTextArea"].contains(r) {
    return nil
  }
  for child in kids(e) where r != "AXList" || depth <= 3 {
    if let x = find(child, role, labels, depth - 1) { return x }
  }
  return nil
}
func waitFor(_ body: () -> E?) -> E? {
  for _ in 0..<75 {
    if let e = body() { return e }
    Thread.sleep(forTimeInterval: 0.012)
  }
  return nil
}
func press(_ e: E?, _ pid: pid_t) -> Bool {
  guard let e, front() == pid else { return false }
  return AXUIElementPerformAction(e, "AXPress" as CFString) == .success
}
struct Accounts {
  let dialog: E
  let ids: [UInt64]
  let active: Int
  var current: UInt64 { ids[active] }
}
let profileNames = [
  "プロフィールとステータスを管理", "Manage your profile and status", "Manage Profile and Status",
]
func accountId(_ name: String) -> UInt64 { UInt64(bitPattern: Int64(name.hashValue)) }
var knownIds = [UInt64]()
var knownPid: pid_t = 0
func profilePanel(_ pid: pid_t) -> (E, E)? {
  let app = AXUIElementCreateApplication(pid)
  for w in kids(app) where str(w, "Role") == "AXWindow" {
    for root in kids(w).prefix(1) {
      for content in kids(root).prefix(1) {
        let groups = kids(content)
        let candidates = groups.indices.sorted { abs($0 - 8) < abs($1 - 8) }
        for i in candidates where str(groups[i], "Role") == "AXGroup" {
          let group = groups[i]
          let buttons = kids(group)
          if buttons.count < 4 || buttons.count > 40 { continue }
          for b in buttons
          where profileNames.contains(label(b).trimmingCharacters(in: .whitespaces))
            && str(b, "Role") == "AXButton"
          { return (group, b) }
        }
      }
    }
  }
  return nil
}
func voiceTarget(_ panel: E) -> (E, UInt64)? {
  for b in kids(panel) where str(b, "Role") == "AXButton" {
    let l = label(b).trimmingCharacters(in: .whitespaces)
    let name: String
    if l.hasSuffix("に切り替え") {
      name = String(l.dropLast("に切り替え".count))
    } else if l.hasPrefix("Switch to ") {
      name = String(l.dropFirst("Switch to ".count))
    } else {
      continue
    }
    if !name.isEmpty
      && kids(b).contains(where: { ["切り替え", "切り替える", "Switch"].contains(str($0, "Value")) })
    {
      return (b, accountId(name))
    }
  }
  return nil
}
func profileIndex(_ p: E) -> Int? {
  for text in kids(p).reversed() {
    if let index = knownIds.firstIndex(of: accountId(str(text, "Value"))) { return index }
  }
  return nil
}
func sendAccount(_ pid: pid_t, _ slot: Int) -> Bool {
  let codes: [CGKeyCode] = [18, 19, 20, 21, 23]
  guard codes.indices.contains(slot), front() == pid,
    let down = CGEvent(keyboardEventSource: nil, virtualKey: codes[slot], keyDown: true),
    let up = CGEvent(keyboardEventSource: nil, virtualKey: codes[slot], keyDown: false)
  else { return false }
  for e in [down, up] {
    e.flags = .maskControl
    e.postToPid(pid)
  }
  return true
}
// Only learn the order on first use or when explicitly requested.
// Account identifiers are per-process hashes and are never written to disk.
func learnOrder(_ pid: pid_t) -> Bool {
  guard front() == pid, let a = accounts(pid, profilePanel(pid)?.1) else { return false }
  closeDialog(a, pid)
  let until = ProcessInfo.processInfo.systemUptime + 1
  repeat {
    if let (_, profile) = profilePanel(pid),
      kids(profile).contains(where: { accountId(str($0, "Value")) == a.current })
    {
      knownIds = a.ids
      knownPid = pid
      return true
    }
    Thread.sleep(forTimeInterval: 0.008)
  } while front() == pid && ProcessInfo.processInfo.systemUptime < until
  return false
}
func elapsed(_ start: UInt64) -> Double {
  Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
}
// The native PiP is a set of sibling controls on the chat surface, or in
// its own floating window. Never select an unrelated "More" menu.
struct Player {
  let window: E
  let options: E
  let floating: Bool
}
func pipWindows(_ pid: pid_t) -> [E] {
  kids(AXUIElementCreateApplication(pid)).filter { str($0, "Role") == "AXWindow" }
}
func player(_ pid: pid_t) -> Player? {
  for window in pipWindows(pid) {
    guard let root = kids(window).first else { continue }
    var more: E?
    var pop = false
    var stop = false
    for item in kids(root) where str(item, "Role") == "AXButton" {
      switch label(item).trimmingCharacters(in: .whitespaces) {
      case "他のオプション", "More Options", "More options": more = item
      case "視聴を中止", "Stop Watching": stop = true
      case "ポップアウト", "Pop Out": pop = true
      default: break
      }
    }
    if let more, stop, pop, let level = windowLevel(window, pid) {
      return Player(window: window, options: more, floating: level > 0)
    }
  }
  return nil
}
func pipChoice(_ pid: pid_t, _ floating: Bool) -> E? {
  let labels =
    floating
    ? ["他のウィンドウの上に表示", "Float Above Other Windows"] : ["Discord内に固定", "Keep Inside Discord"]
  for w in pipWindows(pid) {
    guard let root = kids(w).first else { continue }
    for item in kids(root) where str(item, "Role") == "AXMenu" || str(item, "Role") == "AXGroup" {
      if let row = kids(item).first(where: {
        str($0, "Role") == "AXMenuItem"
          && labels.contains(label($0).trimmingCharacters(in: .whitespaces))
      }) {
        return row
      }
    }
  }
  return nil
}
func setPip(_ pid: pid_t, _ from: Player, _ floating: Bool) -> Bool {
  guard from.floating != floating else { return true }
  if pipChoice(pid, floating) == nil && !press(from.options, pid) { return false }
  guard let row = waitFor({ pipChoice(pid, floating) }), press(row, pid) else { return false }
  let changed =
    waitFor {
      guard let now = player(pid), now.floating == floating else { return nil }
      return now.window
    } != nil
  if CommandLine.arguments.contains("--trace") {
    print("PiP", floating ? "float" : "dock", changed)
    fflush(stdout)
  }
  return changed
}
func profileKey(_ pid: pid_t) -> UInt64? {
  guard let (_, p) = profilePanel(pid), let last = kids(p).last else { return nil }
  let name = str(last, "Value")
  return name.isEmpty ? nil : accountId(name)
}
// Only restore a window this helper floated. A manually floated PiP stays put.
var floatedOwner: UInt64?
func beforeSwitch(_ pid: pid_t, _ slot: Int) {
  guard let pip = player(pid) else {
    floatedOwner = nil
    return
  }
  guard !pip.floating else { return }
  floatedOwner = nil
  guard let owner = profileKey(pid) else { return }
  if knownIds.indices.contains(slot) && knownIds[slot] == owner { return }
  if setPip(pid, pip, true) { floatedOwner = owner }
}
func afterSwitch(_ pid: pid_t, _ slot: Int?) {
  guard let owner = floatedOwner else { return }
  if let slot, knownIds.indices.contains(slot), knownIds[slot] != owner { return }
  let until = ProcessInfo.processInfo.systemUptime + 1.2
  repeat {
    if profileKey(pid) == owner, let pip = player(pid), pip.floating {
      if setPip(pid, pip, false) { floatedOwner = nil }
      return
    }
    Thread.sleep(forTimeInterval: 0.025)
  } while front() == pid && ProcessInfo.processInfo.systemUptime < until
}

func switchFast(_ pid: pid_t, _ dir: Int32, _ start: UInt64, _ auto: Bool) -> Bool {
  if knownPid != pid {
    knownIds = []
    knownPid = pid
    floatedOwner = nil
  }
  if dir == 6 { return learnOrder(pid) }
  if dir == 5 {
    guard let (panel, _) = profilePanel(pid), let (button, _) = voiceTarget(panel) else {
      return false
    }
    guard press(button, pid) else { return false }
    if auto { afterSwitch(pid, nil) }
    return true
  }
  let slot: Int
  if (10...14).contains(dir) {
    slot = Int(dir - 10)
  } else {
    guard !knownIds.isEmpty || learnOrder(pid), let (_, profile) = profilePanel(pid),
      let current = profileIndex(profile)
    else { return false }
    slot = Int(target(knownIds, knownIds.count, current, dir))
    guard knownIds.indices.contains(slot) else { return false }
  }
  let restoring = auto && floatedOwner != nil
  if auto { beforeSwitch(pid, slot) }
  guard sendAccount(pid, slot) else { return false }
  let sent = elapsed(start)
  if restoring { afterSwitch(pid, slot) }
  // Measure only in diagnostic mode. Do not block normal input on rendering.
  if CommandLine.arguments.contains("--trace") {
    var matched = false
    if knownIds.indices.contains(slot) {
      repeat {
        if let (_, p) = profilePanel(pid), profileIndex(p) == slot {
          matched = true
          break
        }
        Thread.sleep(forTimeInterval: 0.005)
      } while front() == pid && elapsed(start) < 1500
    }
    print("native", dir, "sent_ms", sent, "profile_ms", matched ? elapsed(start) : -1)
    fflush(stdout)
  }
  return true
}
func accounts(_ pid: pid_t, _ profile: E? = nil) -> Accounts? {
  let app = AXUIElementCreateApplication(pid)
  func overlays() -> [E] {
    kids(app).filter { str($0, "Role") == "AXWindow" }.flatMap {
      kids($0).prefix(1).flatMap { kids($0) }
    }.filter { str($0, "Role") == "AXGroup" }
  }
  let dialog = {
    overlays().first {
      ["アカウントの管理", "Manage Accounts"].contains(label($0).trimmingCharacters(in: .whitespaces))
    }
  }
  if dialog() == nil {
    if let profile = profile
      ?? find(
        app, "AXButton",
        ["プロフィールとステータスを管理", "Manage your profile and status", "Manage Profile and Status"], 5)
    {
      guard press(profile, pid) else { return nil }
    }
    guard
      press(
        waitFor {
          for group in overlays() {
            for list in kids(group).reversed() where str(list, "Role") == "AXList" {
              if let b = find(list, "AXButton", ["アカウントの切り替え", "Switch Accounts"], 2) { return b }
            }
          }
          return nil
        }, pid)
    else { return nil }
  }
  let deadline = ProcessInfo.processInfo.systemUptime + 1.2
  repeat {
    if let d = dialog(), let list = kids(d).first(where: { str($0, "Role") == "AXList" }),
      let a = readAccounts(d, list)
    {
      return a
    }
    Thread.sleep(forTimeInterval: 0.012)
  } while front() == pid && ProcessInfo.processInfo.systemUptime < deadline
  return nil
}
func readAccounts(_ d: E, _ list: E) -> Accounts? {
  let rows = kids(list).filter { str($0, "Role") == "AXGroup" }
  var ids = [UInt64]()
  var actions = [E?]()
  for row in rows {
    let name = String(label(row).prefix(while: { $0 != "," })).trimmingCharacters(in: .whitespaces)
    guard !name.isEmpty else { return nil }
    ids.append(UInt64(bitPattern: Int64(name.hashValue)))
    let switches = kids(row).filter {
      str($0, "Role") == "AXButton"
        && (label($0).contains("切り替え") || label($0).contains("Switch to"))
    }
    guard switches.count <= 1 else { return nil }
    actions.append(switches.first)
  }
  let active = actions.indices.filter { actions[$0] == nil }
  guard ids.count >= 2, Set(ids).count == ids.count, active.count == 1 else { return nil }
  return Accounts(dialog: d, ids: ids, active: active[0])
}
func closeDialog(_ a: Accounts, _ pid: pid_t) {
  _ = press(find(a.dialog, "AXButton", ["閉じる", "Close"], 1), pid)
}
if CommandLine.arguments.contains("--prime") {
  guard let pid = front(), learnOrder(pid) else {
    print("Order unavailable")
    exit(1)
  }
  print("Order ready", knownIds.count)
  fflush(stdout)
}

final class Pin: NSObject, NSWindowDelegate, SCContentSharingPickerObserver, SCStreamOutput,
  SCStreamDelegate
{
  let panel = NSPanel(
    contentRect: NSRect(x: 100, y: 100, width: 640, height: 360),
    styleMask: [.titled, .closable, .resizable, .nonactivatingPanel], backing: .buffered,
    defer: false)
  let view = NSImageView()
  let renderer = AVSampleBufferDisplayLayer()
  var stream: SCStream?
  override init() {
    super.init()
    panel.level = .floating
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.isMovableByWindowBackground = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    panel.backgroundColor = .black
    panel.delegate = self
    view.imageScaling = .scaleProportionallyUpOrDown
    view.wantsLayer = true
    panel.contentView = view
    renderer.videoGravity = .resizeAspect
    renderer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
    renderer.frame = view.bounds
    view.layer?.addSublayer(renderer)
    SCContentSharingPicker.shared.add(self)
  }
  func stop() {
    stream?.stopCapture(completionHandler: nil)
    stream = nil
    renderer.sampleBufferRenderer.flush(removingDisplayedImage: true, completionHandler: nil)
    renderer.isHidden = true
    view.image = nil
    SCContentSharingPicker.shared.isActive = false
  }
  func windowWillClose(_ notification: Notification) { stop() }
  func show(_ image: NSImage) {
    stop()
    view.image = image
    panel.title = "PlumeShift  •  静止画"
    panel.orderFrontRegardless()
  }
  func snapshot() {
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    do {
      try FileManager.default.createDirectory(
        at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
      let file = temp.appendingPathComponent("pin.png")
      let p = Process()
      p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
      p.arguments = ["-i", "-s", "-x", file.path]
      p.terminationHandler = { _ in
        let data = try? Data(contentsOf: file)
        try? FileManager.default.removeItem(at: temp)
        DispatchQueue.main.async {
          if let data, let image = NSImage(data: data) { self.show(image) }
        }
      }
      try p.run()
    } catch {
      try? FileManager.default.removeItem(at: temp)
      NSSound.beep()
    }
  }
  func pick() {
    let picker = SCContentSharingPicker.shared
    var config = SCContentSharingPickerConfiguration()
    config.allowedPickerModes = [.singleWindow]
    config.excludedWindowIDs = [panel.windowNumber]
    picker.configuration = config
    picker.isActive = true
    picker.present(using: .window)
  }
  func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {}
  func contentSharingPickerStartDidFailWithError(_ error: Error) {
    DispatchQueue.main.async { NSSound.beep() }
  }
  func contentSharingPicker(
    _ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?
  ) {
    DispatchQueue.main.async { self.live(filter) }
  }
  func live(_ filter: SCContentFilter) {
    stop()
    SCContentSharingPicker.shared.isActive = true
    let c = SCStreamConfiguration()
    c.width = 1280
    c.height = max(
      2, Int(1280 * filter.contentRect.height / max(1, filter.contentRect.width)) / 2 * 2)
    c.minimumFrameInterval = CMTime(value: 1, timescale: 30)
    c.showsCursor = false
    c.capturesAudio = false
    let s = SCStream(filter: filter, configuration: c, delegate: self)
    stream = s
    do {
      try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: .main)
      s.startCapture { error in
        if error != nil {
          DispatchQueue.main.async { if self.stream === s { self.panel.title = "共有を開始できませんでした" } }
        }
      }
      renderer.isHidden = false
      panel.title = "PlumeShift  •  ウィンドウ共有"
      panel.orderFrontRegardless()
    } catch {
      stop()
      NSSound.beep()
    }
  }
  var frames = 0
  func stream(
    _ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType
  ) {
    guard self.stream === stream, sample.imageBuffer != nil else { return }
    let output = renderer.sampleBufferRenderer
    if output.requiresFlushToResumeDecoding { output.flush() }
    if output.isReadyForMoreMediaData {
      output.enqueue(sample)
      frames += 1
    }
  }
  func stream(_ stream: SCStream, didStopWithError error: Error) {
    DispatchQueue.main.async {
      if self.stream === stream {
        self.panel.title = "共有終了"
        self.stop()
      }
    }
  }
}
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let pin = Pin()
var busy = false
func dims(_ e: E) -> CGSize {
  var s = CGSize.zero
  if let v = attr(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }
  return s
}
func pos(_ e: E) -> CGPoint {
  var s = CGPoint.zero
  if let v = attr(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &s) }
  return s
}
func resize(_ w: E, _ width: CGFloat, _ height: CGFloat, _ x: CGFloat, _ y: CGFloat) {
  var s = CGSize(width: width, height: height)
  var p = CGPoint(x: x, y: y)
  _ = AXUIElementSetAttributeValue(w, "AXSize" as CFString, AXValueCreate(.cgSize, &s)!)
  _ = AXUIElementSetAttributeValue(w, "AXPosition" as CFString, AXValueCreate(.cgPoint, &p)!)
}
func windowLevel(_ w: E, _ pid: pid_t) -> Int? {
  let frame = CGRect(origin: pos(w), size: dims(w))
  let windows =
    CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
  for item in windows where item["kCGWindowOwnerPID"] as? Int32 == pid {
    guard let bounds = item["kCGWindowBounds"] as? NSDictionary,
      let rect = CGRect(dictionaryRepresentation: bounds)
    else { continue }
    if abs(rect.midX - frame.midX) < 2 && abs(rect.midY - frame.midY) < 2
      && abs(rect.width - frame.width) < 2
    {
      return item["kCGWindowLayer"] as? Int
    }
  }
  return nil
}
func nativePin(_ pid: pid_t) -> Bool {
  let app = AXUIElementCreateApplication(pid)
  let windows = { kids(app).filter { str($0, "Role") == "AXWindow" } }
  let top = { (w: E) in
    find(
      w, "AXButton",
      ["最前面に表示", "Stay On Top", "Stay on Top", "Disable Always On Top", "最前面に表示を解除"], 4)
  }
  let player = {
    windows().first {
      top($0) != nil || find($0, "AXButton", ["背面に表示", "Stop Staying On Top"], 4) != nil
    }
  }
  if player() == nil {
    guard let main = windows().first, find(main, "AXButton", ["視聴を中止", "Stop Watching"], 5) != nil,
      press(find(main, "AXButton", ["ポップアウト", "Pop Out"], 5), pid)
    else { return false }
  }
  guard let video = waitFor(player),
    let main = windows().first(where: {
      !CFEqual($0, video)
        && find($0, "AXButton", ["プロフィールとステータスを管理", "Manage your profile and status"], 5) != nil
    }), front() == pid
  else { return false }
  let frame = CGRect(origin: pos(main), size: dims(main))
  let width = min(440, max(320, frame.width * 0.26))
  let height = round(width * 9 / 16)
  if windowLevel(video, pid) == 0 {
    guard let button = top(video),
      ["最前面に表示", "Stay On Top", "Stay on Top"].contains(
        label(button).trimmingCharacters(in: .whitespaces)), press(button, pid)
    else { return false }
    Thread.sleep(forTimeInterval: 0.25)
  }
  guard (windowLevel(video, pid) ?? 0) > 0 && front() == pid else { return false }
  resize(video, width, height, frame.maxX - width - 18, frame.maxY - height - 96)
  _ = AXUIElementPerformAction(main, "AXRaise" as CFString)
  _ = AXUIElementSetAttributeValue(main, "AXMain" as CFString, kCFBooleanTrue)
  return true
}

func performShortcut(_ action: Int32, _ start: UInt64 = DispatchTime.now().uptimeNanoseconds) {
  if action == 2 {
    pin.pick()
    return
  }
  if action == 3 {
    pin.snapshot()
    return
  }
  guard !busy, let pid = front() else { return }
  busy = true
  let auto = Feature.pip.enabled
  DispatchQueue.global(qos: .userInitiated).async {
    var moved = false
    if action == 4 { moved = nativePin(pid) } else { moved = switchFast(pid, action, start, auto) }
    if CommandLine.arguments.contains("--trace") {
      print("action", action, "success", moved)
      fflush(stdout)
    }
    let success = moved
    DispatchQueue.main.async {
      busy = false
      if !success { NSSound.beep() }
    }
  }
}
var tap: CFMachPort?
func receive(
  _ proxy: CGEventTapProxy, _ type: CGEventType, _ event: CGEvent, _ ptr: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
  if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
    if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
  }
  if type == .keyDown {
    let op = hotkey(Int32(event.getIntegerValueField(.keyboardEventKeycode)), event.flags.rawValue)
    let start = DispatchTime.now().uptimeNanoseconds

    if op == 4 && !Feature.pinning.enabled || op == 5 && !Feature.voice.enabled
      || (abs(op) == 1 || op >= 10) && !Feature.switching.enabled
    {
      return Unmanaged.passUnretained(event)
    }
    if op != 0 && front() != nil {
      if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
        DispatchQueue.main.async { performShortcut(op, start) }
      }
      return nil
    }
  }
  return Unmanaged.passUnretained(event)
}
final class Commands: NSObject {
  @objc func setup() { Setup.prompt() }
  @objc func syncOrder() {
    guard let a = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
    else { return }
    _ = a.activate(options: [])
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { performShortcut(6) }
  }
  @objc func native() {
    guard let a = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
    else { return }
    _ = a.activate(options: [])
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { performShortcut(4) }
  }
  @objc func pick() { pin.pick() }
  @objc func snap() { pin.snapshot() }
  @objc func close() { pin.panel.close() }
}
let commands = Commands()
let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
status.button?.image = NSImage(systemSymbolName: "bird.fill", accessibilityDescription: "PlumeShift")
status.button?.toolTip = "PlumeShift"
let menu = NSMenu()
let settings = SettingsController()
let config = menu.addItem(
  withTitle: "設定・プラグイン…", action: #selector(SettingsController.show), keyEquivalent: ",")
config.target = settings
let setup = menu.addItem(
  withTitle: "Discord にパッチを適用…", action: #selector(Commands.setup), keyEquivalent: "")
setup.target = commands
menu.addItem(.separator())
let profileItem = menu.addItem(withTitle: "プロフィール", action: nil, keyEquivalent: "")
profileItem.submenu = Profiles.shared.menu
Profiles.shared.menu.delegate = Profiles.shared
func refreshMenu() {
  profileItem.isHidden = !Feature.profiles.enabled
  for item in menu.items {
    switch item.action {
    case #selector(Commands.pick): item.isHidden = !Feature.mirror.enabled
    case #selector(Commands.snap): item.isHidden = !Feature.snapshot.enabled
    case #selector(Commands.native): item.isHidden = !Feature.pinning.enabled
    case #selector(Commands.syncOrder): item.isHidden = !Feature.switching.enabled
    default: break
    }
  }
}
for (label, selector) in [
  ("アカウント順を再取得", #selector(Commands.syncOrder)),
  ("純正配信をポップアウトして固定   ⌃⌥⌘P", #selector(Commands.native)), ("別の窓をミラー表示", #selector(Commands.pick)),
  ("範囲を静止画で固定", #selector(Commands.snap)), ("ミラー・静止画を閉じる", #selector(Commands.close)),
] {
  let item = menu.addItem(withTitle: label, action: selector, keyEquivalent: "")
  item.target = commands
}
menu.addItem(.separator())
menu.addItem(withTitle: "終了", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
status.menu = menu
refreshMenu()
settings.start()
tap = CGEvent.tapCreate(
  tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
  eventsOfInterest: 1 << CGEventType.keyDown.rawValue, callback: receive, userInfo: nil)
if let tap {
  if CommandLine.arguments.contains("--trace") {
    print("tap active")
    fflush(stdout)
  }
  CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
} else {
  status.button?.title = "⚠"
  print("event tap unavailable")
}
if CommandLine.arguments.contains("--install-plugins") {
  try Setup.install(Setup.home.appendingPathComponent("plugins"))
  exit(0)
}
if CommandLine.arguments.contains("--selftest") {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try Setup.install(dir)
  try Setup.install(dir)
  precondition(try! FileManager.default.contentsOfDirectory(atPath: dir.path).count == 2)
  try FileManager.default.removeItem(at: dir)
  print("tap", tap != nil, "AX", AXIsProcessTrusted())
  let image = NSImage(size: NSSize(width: 160, height: 90))
  pin.show(image)
  print("floating", pin.panel.isVisible && pin.panel.level == .floating && pin.view.image != nil)
  pin.panel.close()
  print("cleared", pin.view.image == nil)
  exit(0)
}
if UserDefaults.standard.string(forKey: "installedVersion") != "0.2.0"
  && CommandLine.arguments.count == 1
{
  DispatchQueue.main.async { Setup.prompt() }
}
if CommandLine.arguments.contains("--settings") || !AXIsProcessTrusted() || tap == nil {
  settings.show()
}
if CommandLine.arguments.contains("--ui-test") {
  precondition(status.menu === menu && menu.items.first === config)
  menu.performActionForItem(at: 0)
  DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
    let visible = NSApp.windows.contains { $0.title == "PlumeShift" && $0.isVisible }
    print("menu", config.title, "settings", visible)
    exit(visible ? 0 : 1)
  }
}
application.run()
