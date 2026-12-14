import Foundation

enum Title: String, CaseIterable {
  case wow = "World of Warcraft"
  case lol = "League of Legends"
  var id: String {
    self == .wow ? "com.blizzard.worldofwarcraft" : "com.riotgames.LeagueofLegends.GameClient"
  }
  var url: URL {
    URL(
      fileURLWithPath: self == .wow
        ? "/Applications/World of Warcraft/_retail_/WTF/Config.wtf"
        : "/Applications/League of Legends.app/Contents/LoL/Config/game.cfg")
  }
  var key: String { self == .wow ? "maxFPS" : "WaitForVerticalSync" }
  var options: [Int] { self == .wow ? [30, 60, 75, 90, 120, 144, 165, 200] : [0] }
  func pattern(_ key: String) throws -> NSRegularExpression {
    try NSRegularExpression(
      pattern: self == .wow
        ? #"(?im)^SET[ \t]+"# + key + #"[ \t]+"([0-9]+)"[ \t]*$"#
        : #"(?im)^"# + key + #"=([0-9]+)[ \t]*$"#)
  }
  func field(_ text: String, _ key: String) throws -> NSRange {
    let found = try pattern(key).matches(in: text, range: NSRange(text.startIndex..., in: text))
    guard found.count == 1 else { throw Problem("Missing or ambiguous setting: " + key) }
    return found[0].range(at: 1)
  }
  func value(_ text: String) throws -> Int {
    let str = text as NSString
    if self == .wow, (try str.substring(with: field(text, "useMaxFPS"))) != "1" {
      throw Problem("Foreground cap disabled or unavailable.")
    }
    guard let n = Int(str.substring(with: try field(text, key))) else {
      throw Problem("Invalid setting.")
    }
    return n
  }
  func label(_ n: Int) -> String {
    self == .wow ? "\(n) FPS cap" : (n == 1 ? "V-Sync on" : "V-Sync off")
  }
}
struct Problem: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}
struct Tuning {
  let title: Title
  let url: URL
  let backup: URL
  struct Record: Codable {
    let before: Int
    let after: Int
  }
  init(_ title: Title, file: URL? = nil, folder: URL? = nil) {
    self.title = title
    url = file ?? title.url
    backup = (folder ?? URL.applicationSupportDirectory.appending(path: "iGameMode")).appending(
      path: title.key + ".json")
  }
  func read() throws -> String {
    let info = try url.resourceValues(forKeys: [
      .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey,
    ])
    guard info.isRegularFile == true, info.isSymbolicLink != true,
      (info.fileSize ?? Int.max) < 2_000_000
    else { throw Problem("Unsupported config file.") }
    return try String(contentsOf: url, encoding: .utf8)
  }
  var saved: Bool { FileManager.default.fileExists(atPath: backup.path) }
  func change(to target: Int?) throws {
    guard !paced else { throw Problem("Restore frame pacing first.") }
    let text = try read()
    let now = try title.value(text)
    let previous =
      saved ? try JSONDecoder().decode(Record.self, from: Data(contentsOf: backup)) : nil
    if let previous, now != previous.after && now != previous.before {
      throw Problem("The game changed this setting. No edits made.")
    }
    let before = previous?.before ?? now
    guard before >= 0 && before <= 10000 && (title == .wow || before <= 1) else {
      throw Problem("Unsupported original value.")
    }
    let next = target ?? before
    if let target {
      guard title.options.contains(target) else { throw Problem("Unsupported preset.") }
      if now == next { return }
      try FileManager.default.createDirectory(
        at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(Record(before: before, after: next)).write(
        to: backup, options: .atomic)
    } else if previous == nil {
      throw Problem("Nothing to restore.")
    }
    let result = (text as NSString).replacingCharacters(
      in: try title.field(text, title.key), with: String(next))
    do {
      guard try read() == text else { throw Problem("Config changed during edit.") }
      try result.write(to: url, atomically: true, encoding: .utf8)
    } catch {
      if let previous {
        try JSONEncoder().encode(previous).write(to: backup, options: .atomic)
      } else {
        try? FileManager.default.removeItem(at: backup)
      }
      throw error
    }
    if target == nil { try FileManager.default.removeItem(at: backup) }
  }
}

// WoW caps itself while in the background. A lower cap cools the Mac while you alt-tab.
// The lines may be missing (WoW then uses its default), so they are added and removed as needed.
struct BackgroundCap {
  static let options = [10, 15, 20, 30]
  static let keys = ["useMaxFPSBk", "maxFPSBk"]
  let tuning: Tuning
  let backup: URL
  struct Record: Codable {
    let original: [Int?]
    let applied: [Int?]
  }
  init(file: URL? = nil, folder: URL? = nil) {
    tuning = Tuning(.wow, file: file, folder: folder)
    backup = tuning.backup.deletingLastPathComponent().appending(path: "maxFPSBk.json")
  }
  static func line(_ text: String, _ key: String) throws -> NSTextCheckingResult? {
    let found = try NSRegularExpression(
      pattern: #"(?im)^SET[ \t]+"# + key + #"[ \t]+"([0-9]+)"[ \t]*(\r?\n|$)"#
    ).matches(in: text, range: NSRange(text.startIndex..., in: text))
    guard found.count <= 1 else { throw Problem("Ambiguous setting: " + key) }
    return found.first
  }
  static func values(_ text: String) throws -> [Int?] {
    try keys.map { key in
      try line(text, key).map { m in
        guard let n = Int((text as NSString).substring(with: m.range(at: 1))), (0...1000).contains(n)
        else { throw Problem("Unsupported setting.") }
        return n
      }
    }
  }
  var saved: Bool { FileManager.default.fileExists(atPath: backup.path) }
  func label() throws -> String {
    let v = try Self.values(tuning.read())
    if v[0] == 0 { return "Background cap off" }
    return v[1].map { "Background \($0) FPS" } ?? "Background cap · game default"
  }
  func change(to target: Int?) throws {
    let text = try tuning.read()
    let now = try Self.values(text)
    let prior = saved ? try JSONDecoder().decode(Record.self, from: Data(contentsOf: backup)) : nil
    if let prior, now != prior.applied && now != prior.original {
      throw Problem("The game changed this setting. No edits made.")
    }
    guard target != nil || prior != nil else { throw Problem("Nothing to restore.") }
    if let target, !Self.options.contains(target) { throw Problem("Unsupported preset.") }
    let original = prior?.original ?? now
    let desired = target.map { [1, $0] } ?? original
    var result = text
    for (key, value) in zip(Self.keys, desired) {
      let entry = value.map { "SET " + key + " \"" + String($0) + "\"\n" } ?? ""
      if let m = try Self.line(result, key) {
        result = (result as NSString).replacingCharacters(in: m.range, with: entry)
      } else if !entry.isEmpty {
        result += (result.isEmpty || result.hasSuffix("\n") ? "" : "\n") + entry
      }
    }
    guard try tuning.read() == text else { throw Problem("Config changed during edit.") }
    if target != nil {
      try FileManager.default.createDirectory(
        at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(Record(original: original, applied: desired)).write(
        to: backup, options: .atomic)
    }
    do { try result.write(to: tuning.url, atomically: true, encoding: .utf8) } catch {
      if let prior {
        try JSONEncoder().encode(prior).write(to: backup, options: .atomic)
      } else {
        try? FileManager.default.removeItem(at: backup)
      }
      throw error
    }
    if target == nil { try FileManager.default.removeItem(at: backup) }
  }
}
