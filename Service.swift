import Foundation
import SystemConfiguration

nonisolated(unsafe) var stopping: sig_atomic_t = 0
// Survives a crash of the service, cleared by a restart of the Mac (when AWDL is up again).
let marker = "/var/run/io.github.eduardoruisjbv.iGameMode.awdl"

// Root background service. Applies only what a fresh session file asks for and undoes it
// as soon as the file stops, goes stale or the service stops.
@main struct Service {
  static func main() {
    guard geteuid() == 0 else { exit(1) }
    signal(SIGTERM) { _ in stopping = 1 }
    var exe = [CChar](repeating: 0, count: 4096)
    guard proc_pidpath(getpid(), &exe, 4096) > 0 else { exit(1) }
    let app = (String(cString: exe) as NSString).deletingLastPathComponent + "/iGameMode"
    var state = State(awdlDown: access(marker, F_OK) == 0)
    while stopping == 0 {
      state.apply(boost(app: app))
      sleep(2)
    }
    state.apply(nil)
  }

  static func boost(app: String) -> Boost? {
    var uid: uid_t = 0
    guard let user = SCDynamicStoreCopyConsoleUser(nil, &uid, nil) as String?,
      user != "loginwindow", uid != 0, let pw = getpwuid(uid)
    else { return nil }
    let fd = open(String(cString: pw.pointee.pw_dir) + "/" + Boost.file, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else { return nil }
    defer { close(fd) }
    var st = stat()
    guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG, st.st_nlink == 1,
      st.st_uid == uid, st.st_size <= 4096, abs(time(nil) - st.st_mtimespec.tv_sec) < 10
    else { return nil }
    var data = Data(count: Int(st.st_size))
    let n = data.withUnsafeMutableBytes { read(fd, $0.baseAddress, Int(st.st_size)) }
    guard n == Int(st.st_size), let b = try? JSONDecoder().decode(Boost.self, from: data), b.valid
    else { return nil }
    var path = [CChar](repeating: 0, count: 4096)
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidpath(b.pid, &path, 4096) > 0, String(cString: path) == app,
      proc_pidinfo(b.pid, PROC_PIDTBSDINFO, 0, &info, size) == size, info.pbi_uid == uid
    else { return nil }
    return b
  }
}

struct State {
  var awdlDown: Bool
  var lowered = Set<pid_t>()
  var backupCheck = 0.0

  mutating func apply(_ b: Boost?) {
    if b?.awdl == true {
      // AirDrop and Continuity bring AWDL back on their own, so check every cycle.
      if awdlUp() {
        run("/sbin/ifconfig", "awdl0", "down")
        awdlDown = true
        close(open(marker, O_CREAT | O_WRONLY, 0o644))
      }
    } else if awdlDown {
      run("/sbin/ifconfig", "awdl0", "up")
      awdlDown = false
      unlink(marker)
    }
    if b?.quiet == true {
      for pid in pids() where !lowered.contains(pid) && Boost.quietNames.contains(name(pid)) {
        if setpriority(PRIO_DARWIN_PROCESS, id_t(pid), PRIO_DARWIN_BG) == 0 { lowered.insert(pid) }
      }
      let now = ProcessInfo.processInfo.systemUptime
      if now - backupCheck > 30 {
        backupCheck = now
        if run("/usr/bin/tmutil", "status").contains("Running = 1") { run("/usr/bin/tmutil", "stopbackup") }
      }
    } else if !lowered.isEmpty {
      // Only restore processes that are still the ones lowered (a reused pid has another name).
      for pid in lowered where Boost.quietNames.contains(name(pid)) {
        setpriority(PRIO_DARWIN_PROCESS, id_t(pid), 0)
      }
      lowered.removeAll()
    }
  }
}

func awdlUp() -> Bool {
  var list: UnsafeMutablePointer<ifaddrs>?
  guard getifaddrs(&list) == 0 else { return false }
  defer { freeifaddrs(list) }
  var p = list
  while let a = p {
    if String(cString: a.pointee.ifa_name) == "awdl0" { return a.pointee.ifa_flags & UInt32(IFF_UP) != 0 }
    p = a.pointee.ifa_next
  }
  return false
}
@discardableResult func run(_ tool: String, _ args: String...) -> String {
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
