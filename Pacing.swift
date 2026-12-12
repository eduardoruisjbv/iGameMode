import Foundation

enum Pace: String, CaseIterable {
  case synced = "Smooth 60"
  case display = "Sync 120"
  case free = "Capped 60"
  case fast = "Fast 120"
  var fps: Int { self == .fast || self == .display ? 120 : 60 }
  var sync: Int { self == .synced || self == .display ? 1 : 0 }
  func values(_ title: Title) -> [String: Int] {
    title == .wow
      ? ["maxFPS": fps, "vsync": sync]
      : ["FrameCapType": fps == 60 ? 5 : 7, "WaitForVerticalSync": sync]
  }
  var detail: String {
    switch self {
    case .synced:
      return
        "60 FPS · 16.67 ms · V-Sync on. Try first on a fixed 60 Hz display. Sync may increase input latency."
    case .display:
      return "120 FPS ceiling · V-Sync on. On a fixed 60 Hz display, test whether letting display sync set the pace improves consistency. Check the cap in game."
    case .free:
      return
        "60 FPS · 16.67 ms · V-Sync off. Compare input response at the same cap. Tearing is possible."
    case .fast:
      return
        "120 FPS · 8.33 ms · V-Sync off. More GPU load and possible tearing. A 60 Hz display still refreshes 60 times per second."
    }
  }
}
extension Tuning {
  struct Snapshot: Codable {
    let original: [String: Int]
    let applied: [String: Int]
    let name: String
  }
  var paceURL: URL {
    backup.deletingLastPathComponent().appending(path: title.key + "-pacing.json")
  }
  var paced: Bool { FileManager.default.fileExists(atPath: paceURL.path) }
  func snapshot() throws -> Snapshot {
    try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: paceURL))
  }
  func pacing(_ preset: Pace?) throws {
    let text = try read()
    _ = try title.value(text)
    let keys = Set(Pace.synced.values(title).keys)
    var current = [String: Int]()
    for key in keys {
      let range = try title.field(text, key)
      guard let n = Int((text as NSString).substring(with: range)), (0...10000).contains(n),
        !key.lowercased().contains("sync") || n <= 1
      else { throw Problem("Unsupported setting.") }
      current[key] = n
    }
    let prior = try paced ? snapshot() : nil
    if let prior {
      guard Set(prior.original.keys) == keys,
        prior.original.values.allSatisfy({ (0...10000).contains($0) }),
        current == prior.applied || current == prior.original
      else { throw Problem("Settings changed outside iGameMode. Check the game before restoring.") }
    }
    guard preset != nil || prior != nil else { throw Problem("No pacing backup.") }
    let original = prior?.original ?? current
    let desired = preset?.values(title) ?? original
    var result = text
    for key in keys {
      result = (result as NSString).replacingCharacters(
        in: try title.field(result, key), with: String(desired[key]!))
    }
    guard try read() == text else { throw Problem("Config changed during edit.") }
    if let preset {
      try FileManager.default.createDirectory(
        at: paceURL.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(
        Snapshot(original: original, applied: desired, name: preset.rawValue)
      ).write(to: paceURL, options: .atomic)
    }
    do { try result.write(to: url, atomically: true, encoding: .utf8) } catch {
      if let prior {
        try JSONEncoder().encode(prior).write(to: paceURL, options: .atomic)
      } else {
        try? FileManager.default.removeItem(at: paceURL)
      }
      throw error
    }
    if preset == nil { try FileManager.default.removeItem(at: paceURL) }
  }
}

struct MatchStats: Identifiable {
  let id: String
  let fps, mean, deviation, gpu: Double
  init?(_ id: String, _ text: String) {
    func number(_ name: String) -> Double? {
      guard let range = text.range(of: name + ":", options: .backwards) else { return nil }
      return Double(
        text[range.upperBound...].prefix(80).split(whereSeparator: { $0.isWhitespace }).first ?? "")
    }
    guard let f = number("Average FPS"), let m = number("Average Frame Time"),
      let d = number("StdDev Frame Time"), let g = number("Ave GPU Frame Time")
    else { return nil }
    self.id = id
    fps = f
    mean = m
    deviation = d
    gpu = g
  }
  static func recent() -> [MatchStats] {
    let folder = Title.lol.url.deletingLastPathComponent().deletingLastPathComponent().appending(
      path: "Logs/GameLogs")
    var list = [MatchStats]()
    for name in ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted(
      by: >
    ).prefix(12) {
      let url = folder.appending(path: name).appending(path: name + "_r3dlog.txt")
      guard let file = try? FileHandle(forReadingFrom: url) else { continue }
      defer { try? file.close() }
      guard let end = try? file.seekToEnd(),
        (try? file.seek(toOffset: end > 131072 ? end - 131072 : 0)) != nil,
        let data = try? file.read(upToCount: 131072),
        let row = MatchStats(name, String(decoding: data, as: UTF8.self))
      else { continue }
      list.append(row)
      if list.count == 3 { break }
    }
    return list
  }
}
