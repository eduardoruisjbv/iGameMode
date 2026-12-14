import Foundation

// What the app asks the background service for while a game session runs. The service trusts
// it only from the signed-in user's own iGameMode in the same bundle, and only while fresh.
struct Boost: Codable, Equatable {
  let pid: Int32
  let awdl: Bool
  let quiet: Bool
  var valid: Bool { pid > 1 }
  static let folder = "Library/Application Support/iGameMode"
  static let file = folder + "/boost.json"
  static let daemon = "io.github.eduardoruisjbv.iGameMode.service.plist"
  // Indexing, photo and media analysis, backups and updates. Never games or user apps.
  static let quietNames: Set<String> = [
    "mds", "mds_stores", "mdworker", "mdworker_shared", "mdbulkimport", "corespotlightd",
    "photoanalysisd", "mediaanalysisd", "backupd", "backupd-helper", "softwareupdated",
  ]
}

struct Latency: Codable, Equatable {
  var replies = [Double]()
  var lost = 0
  mutating func add(_ ms: Double?) {
    if let ms { replies.append(ms) } else { lost += 1 }
  }
  var average: Double? { replies.isEmpty ? nil : replies.reduce(0, +) / Double(replies.count) }
  var p95: Double? {
    replies.isEmpty ? nil : replies.sorted()[min(replies.count - 1, Int(Double(replies.count) * 0.95))]
  }
  var loss: Double {
    replies.count + lost == 0 ? 0 : Double(lost) / Double(replies.count + lost) * 100
  }
  var summary: String? {
    guard let a = average, let p = p95 else { return lost > 0 ? "no replies" : nil }
    return String(format: "%.0f ms avg · %.0f ms p95 · %.1f%% loss", a, p, loss)
  }
}

// A finished game session, kept so the player can see what happened during the match.
struct Report: Codable, Identifiable {
  var id: Date { start }
  let game: String
  let start: Date
  let minutes: Double
  let cpu: [Double]
  let gpu: [Double]
  let hotSeconds: Int
  let server: Latency
  let wifi: Latency
  let busy: [String]
  static func peak(_ v: [Double]) -> String {
    v.max().map { String(format: "%.0f°", $0) } ?? "–"
  }
  var lines: [String] {
    var l = [
      String(format: "%@ · %.0f min · %@", game, minutes, start.formatted(date: .abbreviated, time: .shortened)),
      "Peak CPU " + Report.peak(cpu) + " · GPU " + Report.peak(gpu)
        + (hotSeconds > 0 ? " · \(hotSeconds) s throttled" : " · no throttling"),
    ]
    if let s = server.summary { l.append("Server ping " + s) }
    if let w = wifi.summary { l.append("Wi-Fi hop " + w) }
    if !busy.isEmpty { l.append("Busiest in background: " + busy.joined(separator: ", ")) }
    return l
  }
}

func pids() -> [pid_t] {
  var all = [pid_t](repeating: 0, count: 8192)
  let n = proc_listallpids(&all, Int32(all.count * MemoryLayout<pid_t>.size))
  return Array(all.prefix(Int(max(0, n))))
}
func name(_ pid: pid_t) -> String {
  var b = [CChar](repeating: 0, count: 64)
  return proc_name(pid, &b, 64) > 0 ? String(cString: b) : ""
}
// The newest public game connection from lsof -Fn output: LoL plays over UDP, WoW over TCP.
// Web, DNS and IPv6 links (launcher, CDN, telemetry) are skipped.
func remoteHost(_ lsof: String) -> String? {
  var found: String?
  for line in lsof.split(separator: "\n") where line.hasPrefix("n") && line.contains("->") {
    let remote = line.split(separator: "->").last?.split(separator: ":") ?? []
    guard remote.count == 2, !["80", "443", "53"].contains(remote[1]) else { continue }
    let host = String(remote[0])
    let p = host.split(separator: ".").compactMap { Int($0) }
    guard p.count == 4 else { continue }
    let local = p[0] == 10 || p[0] == 127 || (p[0] == 192 && p[1] == 168)
      || (p[0] == 172 && (16...31).contains(p[1])) || (p[0] == 169 && p[1] == 254) || p[0] >= 224
    if !local { found = host }
  }
  return found
}
// One unprivileged ICMP echo (macOS allows datagram ICMP sockets). Milliseconds, or nil if lost.
func echo(_ host: String, _ seq: UInt16) -> Double? {
  var addr = sockaddr_in()
  addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
  addr.sin_family = sa_family_t(AF_INET)
  guard inet_pton(AF_INET, host, &addr.sin_addr) == 1 else { return nil }
  let s = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
  guard s >= 0 else { return nil }
  defer { close(s) }
  var tv = timeval(tv_sec: 1, tv_usec: 0)
  setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
  var packet: [UInt8] = [8, 0, 0, 0, 0x69, 0x47, UInt8(seq >> 8), UInt8(seq & 0xff)] + Array(repeating: 0x2a, count: 24)
  var sum = stride(from: 0, to: packet.count, by: 2).reduce(UInt32(0)) { $0 + UInt32(packet[$1]) << 8 + UInt32(packet[$1 + 1]) }
  while sum >> 16 != 0 { sum = (sum & 0xffff) + (sum >> 16) }
  packet[2] = UInt8(~sum >> 8 & 0xff)
  packet[3] = UInt8(~sum & 0xff)
  let t0 = DispatchTime.now().uptimeNanoseconds
  let sent = withUnsafePointer(to: &addr) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
      sendto(s, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
    }
  }
  guard sent == packet.count else { return nil }
  var buffer = [UInt8](repeating: 0, count: 512)
  while true {
    let n = recv(s, &buffer, buffer.count, 0)
    guard n > 0 else { return nil }
    let ms = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
    if ms > 1000 { return nil }
    // Replies arrive with the IP header; skip it and match our echo reply sequence.
    let ip = buffer[0] >> 4 == 4 ? Int(buffer[0] & 0x0f) * 4 : 0
    if n >= ip + 8, buffer[ip] == 0, buffer[ip + 6] == UInt8(seq >> 8), buffer[ip + 7] == UInt8(seq & 0xff) {
      return ms
    }
  }
}
