import Foundation

struct AutoPolicy {
  // Only opt in known interactive apps. Never infer safety from a process name.
  static let candidates: Set<String> = [
    "com.google.Chrome", "com.microsoft.edgemac", "org.mozilla.firefox", "com.apple.Safari",
    "com.brave.Browser", "company.thebrowser.Browser", "com.operasoftware.Opera",
    "com.openai.codex", "com.openai.chat", "com.anthropic.claudefordesktop",
    "com.microsoft.VSCode", "com.figma.Desktop", "notion.id",
    "com.microsoft.Word", "com.microsoft.Excel", "com.microsoft.Powerpoint",
    "com.apple.iWork.Pages", "com.apple.iWork.Numbers", "com.apple.iWork.Keynote",
  ]
  static func eligible(
    _ id: String, exceptions: [String: String], additions: [String: String] = [:]
  ) -> Bool {
    (candidates.contains(id) || additions[id] != nil) && exceptions[id] == nil
  }
  // Same detection as iFan Control: iGameMode's titles, apps in a games category, Steam games.
  static func isGame(id: String, path: String, category: String?) -> Bool {
    Title.allCases.contains { $0.id == id } || path.contains("/steamapps/")
      || category?.contains("games") == true
  }
  private var previous: (Double, Double)?
  private var high = 0, low = 0
  private var reduce = false
  mutating func sample(cpu: Double, time: Double) -> Bool {
    if let (_, then) = previous, time >= then, time - then < 1 { return reduce }
    defer { previous = (cpu, time) }
    guard let (last, then) = previous, cpu >= last, time > then, time - then < 6 else {
      high = 0
      low = 0
      reduce = false
      return false
    }
    let load = (cpu - last) / (time - then)
    high = load >= 0.05 ? high + 1 : 0
    low = load < 0.02 ? low + 1 : 0
    if high >= 2 { reduce = true }
    if low >= 5 { reduce = false }
    return reduce
  }
  static func cpuSeconds(_ pid: Int32) -> Double? {
    var info = proc_taskinfo()
    let size = Int32(MemoryLayout<proc_taskinfo>.size)
    guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, size) == size else { return nil }
    var scale = mach_timebase_info_data_t()
    mach_timebase_info(&scale)
    return Double(info.pti_total_user + info.pti_total_system) * Double(scale.numer)
      / Double(scale.denom) / 1e9
  }
}
