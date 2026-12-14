import Foundation

let tmp = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tmp) }
for title in Title.allCases {
  let url = tmp.appending(path: "test")
  let source =
    title == .wow
    ? "SET useMaxFPS \"1\"\nSET maxFPS \"61\"\n" : "[General]\r\nWaitForVerticalSync=1\r\n"
  try source.write(to: url, atomically: true, encoding: .utf8)
  let tune = Tuning(title, file: url, folder: tmp)
  for cap in (title == .wow ? [30, 60, 75, 90, 120, 144, 165, 200] : [0]) {
    try tune.change(to: cap)
    let actual = try title.value(tune.read())
    precondition(actual == cap)
  }
  let modified = try tune.read()
  try (modified + "extra=1\n").write(to: url, atomically: true, encoding: .utf8)
  try tune.change(to: nil)
  let restored = try tune.read()
  precondition(restored == source + "extra=1\n" && !tune.saved)
  precondition((try? title.value(source + source)) == nil)
  if FileManager.default.fileExists(atPath: title.url.path) {
    print(title.rawValue, try title.value(Tuning(title).read()))
  }
}
print("Config tests passed")

let chrome = "com.google.Chrome"
precondition(AutoPolicy.eligible(chrome, exceptions: [:]))
precondition(!AutoPolicy.eligible(chrome, exceptions: [chrome: "Chrome"]))
for id in [Title.wow.id, Title.lol.id, "com.apple.finder", "net.whatsapp.WhatsApp", "unknown"] {
  precondition(!AutoPolicy.eligible(id, exceptions: [:]))
}
let added = ["com.spotify.client": "Spotify"]
precondition(AutoPolicy.eligible("com.spotify.client", exceptions: [:], additions: added))
precondition(
  !AutoPolicy.eligible("com.spotify.client", exceptions: added, additions: added))
precondition(AutoPolicy.isGame(id: Title.lol.id, path: "/Applications/x.app", category: nil))
precondition(
  AutoPolicy.isGame(
    id: "a.b", path: "/Users/x/Library/Application Support/Steam/steamapps/common/G/G.app",
    category: nil))
precondition(
  AutoPolicy.isGame(id: "a.b", path: "/Applications/G.app", category: "public.app-category.games"))
precondition(
  AutoPolicy.isGame(
    id: "a.b", path: "/Applications/G.app", category: "public.app-category.action-games"))
precondition(
  !AutoPolicy.isGame(
    id: "com.google.Chrome", path: "/Applications/Chrome.app",
    category: "public.app-category.productivity"))

// Background cap: lines are added when missing and restored byte for byte.
for source in [
  "SET useMaxFPS \"1\"\nSET maxFPS \"60\"\n",
  "SET maxFPSBk \"30\"\nSET useMaxFPS \"1\"\nSET useMaxFPSBk \"0\"\n",
] {
  let url = tmp.appending(path: "bk.wtf")
  try source.write(to: url, atomically: true, encoding: .utf8)
  let bk = BackgroundCap(file: url, folder: tmp)
  try bk.change(to: 15)
  let applied = try BackgroundCap.values(String(contentsOf: url, encoding: .utf8))
  let label = try bk.label()
  precondition(applied == [1, 15] && label == "15 FPS cap")
  try bk.change(to: 10)
  try bk.change(to: nil)
  let restored = try String(contentsOf: url, encoding: .utf8)
  precondition(restored == source && !bk.saved)
  try bk.change(to: 20)
  try (source + "SET maxFPSBk \"5\"\n").write(to: url, atomically: true, encoding: .utf8)
  precondition((try? bk.change(to: nil)) == nil)
  try FileManager.default.removeItem(at: bk.backup)
}
print("Background cap and game detection checks passed")
var policy = AutoPolicy()
precondition(!policy.sample(cpu: 0, time: 0))
precondition(!policy.sample(cpu: 0.15, time: 2))
precondition(policy.sample(cpu: 0.30, time: 4))
for t in [6, 8, 10, 12] { precondition(policy.sample(cpu: 0.3, time: Double(t))) }
precondition(!policy.sample(cpu: 0.3, time: 14))
precondition(AutoPolicy.cpuSeconds(getpid()) != nil)
print("Automatic priority and exclusion tests passed")
for title in Title.allCases {
  let url = tmp.appending(path: "pacing")
  let source =
    title == .wow
    ? "SET useMaxFPS \"1\"\nSET maxFPS \"75\"\nSET vsync \"0\"\n"
    : "[General]\r\nFrameCapType=9\r\nWaitForVerticalSync=0\r\n"
  try source.write(to: url, atomically: true, encoding: .utf8)
  let tune = Tuning(title, file: url, folder: tmp)
  for p in Pace.allCases {
    try tune.pacing(p)
    let result = try tune.read()
    for (key, v) in p.values(title) {
      let range = try title.field(result, key)
      precondition((result as NSString).substring(with: range) == String(v))
    }
    precondition((try? tune.change(to: 0)) == nil)
  }
  try tune.pacing(nil)
  let restored = try tune.read()
  precondition(restored == source && !tune.paced)
}
precondition(
  MatchStats(
    "test",
    "Average FPS: 60 fps\nAverage Frame Time: 16.67\nStdDev Frame Time: 2.1\nAve GPU Frame Time: 8.0\n"
  )?.deviation == 2.1)
print("Pacing tests passed", MatchStats.recent().count, "local matches")

precondition(Pace.display.values(.wow) == ["maxFPS": 120, "vsync": 1])
precondition(Pace.display.values(.lol) == ["FrameCapType": 7, "WaitForVerticalSync": 1])

precondition(remoteHost("p1\nn192.168.0.5:5000->192.168.0.1:53\nn*:5353\nn10.0.0.2:6000->45.7.36.20:5102\n") == "45.7.36.20")
precondition(remoteHost("n127.0.0.1:1->127.0.0.1:2\n") == nil)
precondition(remoteHost("n172.20.10.3:1->2.17.167.166:80\nn172.20.10.3:2->37.244.2.189:3724\nn172.20.10.3:3->34.117.122.6:443\nn172.20.10.3:4->66.40.177.102:3724\n") == "66.40.177.102")
var lat = Latency()
for ms in [10.0, 12, nil, 30, 11] { lat.add(ms) }
precondition(lat.replies.count == 4 && lat.loss == 20 && lat.p95 == 30 && lat.average == 15.75)
precondition(Latency().summary == nil && Boost(pid: 500, awdl: true, quiet: false).valid && !Boost(pid: 1, awdl: true, quiet: true).valid)
let boost = try! JSONEncoder().encode(Boost(pid: 500, awdl: true, quiet: true))
precondition(try! JSONDecoder().decode(Boost.self, from: boost) == Boost(pid: 500, awdl: true, quiet: true))
print("Session, latency and server detection checks passed")
