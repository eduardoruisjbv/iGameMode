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
var policy = AutoPolicy()
precondition(!policy.sample(cpu: 0, time: 0))
precondition(!policy.sample(cpu: 0.15, time: 2))
precondition(policy.sample(cpu: 0.30, time: 4))
for t in [6, 8, 10, 12] { precondition(policy.sample(cpu: 0.3, time: Double(t))) }
precondition(!policy.sample(cpu: 0.3, time: 14))
precondition(AutoPolicy.cpuSeconds(getpid()) != nil)
print("Automatic priority and exclusion tests passed")
