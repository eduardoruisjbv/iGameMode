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
  try tune.change(to: title.options[0])
  if title == .wow { try tune.change(to: 144) }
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
