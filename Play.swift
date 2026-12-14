import AppKit
import CoreWLAN
import ServiceManagement

// One game session: from the moment a game comes to the front until it quits, or until it
// stays in the background for five minutes.
@MainActor final class Play {
  let pid: Int32
  let game: String
  let start = Date()
  let baseline: [Int32: Double]
  var away: Date?
  var cpu = [Double](), gpu = [Double]()
  var hot = 0
  var server = Latency(), wifi = Latency()
  var serverHost: String?
  var gateway: String?
  var lookups = 0
  var probing = true
  var seq: UInt16 = 0
  init(pid: Int32, game: String, baseline: [Int32: Double]) {
    self.pid = pid
    self.game = game
    self.baseline = baseline
  }
}

extension Manager {
  var boostURL: URL { URL.homeDirectory.appending(path: Boost.file) }

  func track(_ front: NSRunningApplication?) {
    guard let p = play else {
      if let f = front, Manager.isGame(f) { begin(f) }
      return
    }
    let alive = NSRunningApplication(processIdentifier: p.pid).map { !$0.isTerminated } ?? false
    if front?.processIdentifier == p.pid { p.away = nil } else if p.away == nil { p.away = Date() }
    guard alive, Date().timeIntervalSince(p.away ?? Date()) < 300 else {
      finish()
      if let f = front, Manager.isGame(f) { begin(f) }
      return
    }
    if let d = fanValues() {
      if let c = d["cpu"] as? Double, c > 0 { p.cpu.append(c) }
      if let g = d["gpu"] as? Double, g > 0 { p.gpu.append(g) }
    }
    if ProcessInfo.processInfo.thermalState.rawValue >= 2 { p.hot += 2 }
    // The game connects to its server some seconds after launch; look again for a minute.
    if p.serverHost == nil, p.lookups < 12, Date().timeIntervalSince(p.start) > 10 {
      p.lookups += 1
      p.serverHost = remoteHost(shell("/usr/sbin/lsof", "-nP", "-a", "-p", String(p.pid), "-iUDP", "-Fn"))
    }
    writeBoost()
    let w = p.wifi.replies.suffix(5), s = p.server.replies.suffix(5)
    var parts = [String]()
    if !s.isEmpty { parts.append(String(format: "Server %.0f ms", s.reduce(0, +) / Double(s.count))) }
    if !w.isEmpty { parts.append(String(format: "Wi-Fi hop %.0f ms", w.reduce(0, +) / Double(w.count))) }
    if let i = CWWiFiClient.shared().interface(), i.powerOn() {
      if i.wlanChannel()?.channelBand == .band2GHz { parts.append("2.4 GHz, prefer 5 GHz") }
      if i.rssiValue() < -70 && i.rssiValue() != 0 { parts.append("weak signal \(i.rssiValue()) dBm") }
    }
    let line = parts.isEmpty ? nil : parts.joined(separator: " · ")
    if network != line { network = line }
  }

  func begin(_ app: NSRunningApplication) {
    var base = [Int32: Double]()
    for pid in pids() { base[pid] = AutoPolicy.cpuSeconds(pid) }
    let p = Play(
      pid: app.processIdentifier, game: app.localizedName ?? app.bundleIdentifier ?? "Game",
      baseline: base)
    p.gateway = shell("/sbin/route", "-n", "get", "default").split(separator: "\n")
      .first { $0.contains("gateway:") }.map { String($0.split(separator: " ").last ?? "") }
    play = p
    probe(p)
    if focus { shortcut("iGameMode Focus On") }
    writeBoost()
  }

  // One echo per second to the Wi-Fi gateway and to the game server, off the main thread.
  func probe(_ p: Play) {
    guard p.probing else { return }
    p.seq &+= 1
    let seq = p.seq, wifi = p.gateway, server = p.serverHost
    DispatchQueue.global(qos: .utility).async {
      let w = wifi.map { echo($0, seq) }
      let s = server.map { echo($0, seq) }
      DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
        guard p.probing else { return }
        if let w { p.wifi.add(w) }
        if let s { p.server.add(s) }
        self.probe(p)
      }
    }
  }

  func finish() {
    guard let p = play else { return }
    play = nil
    p.probing = false
    network = nil
    try? FileManager.default.removeItem(at: boostURL)
    if focus { shortcut("iGameMode Focus Off") }
    let minutes = Date().timeIntervalSince(p.start) / 60
    guard minutes >= 1 else { return }
    let me = getpid()
    // Helpers share their app's name, so add them up per name.
    var used = [String: Double]()
    for pid in pids() where pid != p.pid && pid != me {
      guard let now = AutoPolicy.cpuSeconds(pid) else { continue }
      let label = NSRunningApplication(processIdentifier: pid)?.localizedName ?? name(pid)
      used[label, default: 0] += now - (p.baseline[pid] ?? 0)
    }
    let busy = used.filter { $0.value >= 5 }.sorted { $0.value > $1.value }.prefix(3)
      .map { String(format: "%@ %.0f s", $0.key, $0.value) }
    let r = Report(
      game: p.game, start: p.start, minutes: minutes, cpu: p.cpu, gpu: p.gpu, hotSeconds: p.hot,
      server: p.server, wifi: p.wifi, busy: Array(busy))
    reports = Array(([r] + reports).prefix(10))
    UserDefaults.standard.set(try? JSONEncoder().encode(reports), forKey: "reports")
  }

  func writeBoost() {
    guard service.status == .enabled, awdl || quiet, play != nil else {
      try? FileManager.default.removeItem(at: boostURL)
      return
    }
    try? FileManager.default.createDirectory(
      at: boostURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try? JSONEncoder().encode(Boost(pid: getpid(), awdl: awdl, quiet: quiet))
      .write(to: boostURL, options: .atomic)
  }

  func setService(_ on: Bool) {
    do {
      if on { try service.register() } else { try service.unregister() }
    } catch {
      if on && service.status == .requiresApproval {
        SMAppService.openSystemSettingsLoginItems()
      } else {
        status = error.localizedDescription
      }
    }
    serviceStatus = service.status
  }

  func shortcut(_ name: String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
    p.arguments = ["run", name]
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    p.terminationHandler = { proc in
      if proc.terminationStatus != 0 {
        DispatchQueue.main.async { self.status = "Shortcut “\(name)” not found." }
      }
    }
    try? p.run()
  }

  func shell(_ tool: String, _ args: String...) -> String {
    let p = Process()
    let out = Pipe()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    p.standardOutput = out
    p.standardError = FileHandle.nullDevice
    guard (try? p.run()) != nil else { return "" }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return String(decoding: data, as: UTF8.self)
  }
}
