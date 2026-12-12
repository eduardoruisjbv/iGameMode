import SwiftUI
import UniformTypeIdentifiers

@main @MainActor final class Manager: NSObject, ObservableObject, NSApplicationDelegate {
  static func main() {
    if LoginToggle.handleCommand() { return }
    let app = NSApplication.shared
    let delegate = Manager()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
  }
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  var panel: NSWindow!
  @Published var front: Title?
  @Published var enabled = UserDefaults.standard.object(forKey: "enabled") as? Bool ?? true
  @Published var exceptions =
    (UserDefaults.standard.dictionary(forKey: "exceptions") as? [String: String]) ?? [:]
  @Published var status = "Ready"
  @Published var readings: [Title: String] = [:]
  @Published var workers: [Int32: (Process, Pipe)] = [:]
  @Published var thermal = "Nominal"
  var samples = [Int32: AutoPolicy]()
  @Published var preview = "No supported apps open"
  var failed = Set<Int32>()
  func applicationDidFinishLaunching(_ notification: Notification) {
    signal(SIGPIPE, SIG_IGN)
    item.button?.image = NSImage(
      systemSymbolName: "gamecontroller", accessibilityDescription: "iGameMode")
    item.button?.target = self
    item.button?.action = #selector(show)
    panel = NSWindow(contentViewController: NSHostingController(rootView: Dashboard(model: self)))
    panel.title = "iGameMode"
    panel.styleMask = [.titled, .closable, .miniaturizable]
    panel.isReleasedWhenClosed = false
    panel.center()
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(sync), name: NSWorkspace.didActivateApplicationNotification,
      object: nil)
    NSWorkspace.shared.notificationCenter.addObserver(
      self, selector: #selector(clear), name: NSWorkspace.willSleepNotification, object: nil)
    Timer.scheduledTimer(
      timeInterval: 2, target: self, selector: #selector(sync), userInfo: nil, repeats: true
    ).tolerance = 0.25
    if !LoginToggle.launchedAtLogin { show() }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func applicationWillTerminate(_ n: Notification) { clear() }
  @objc func show() {
    refresh()
    panel.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    sync()
  }
  func refresh() {
    for t in Title.allCases {
      let config = Tuning(t)
      readings[t] = (try? t.label(t.value(config.read()))) ?? "Unavailable"
    }
  }
  func edit(_ title: Title, _ n: Int?) {
    guard NSRunningApplication.runningApplications(withBundleIdentifier: title.id).isEmpty else {
      status = "Quit the game before editing."
      return
    }
    do {
      try Tuning(title).change(to: n)
      status = n == nil ? "Original setting restored." : "Saved. Verify the setting after launch."
    } catch { status = error.localizedDescription }
    refresh()
  }
  func add() {
    let picker = NSOpenPanel()
    picker.allowedContentTypes = [.applicationBundle]
    picker.directoryURL = URL(fileURLWithPath: "/Applications")
    guard picker.runModal() == .OK, let url = picker.url,
      let id = Bundle(url: url)?.bundleIdentifier
    else { return }
    guard AutoPolicy.candidates.contains(id) else {
      status = "Already protected. This app is never targeted."
      return
    }
    status = "Excluded from priority changes."
    exceptions[id] = url.deletingPathExtension().lastPathComponent
    persist()
  }
  func persist() {
    UserDefaults.standard.set(enabled, forKey: "enabled")
    UserDefaults.standard.set(exceptions, forKey: "exceptions")
    failed.removeAll()
    sync()
  }
  @objc func clear() {
    samples.removeAll()
    let old = workers
    workers.removeAll()
    for (_, pipe) in old.values { try? pipe.fileHandleForWriting.close() }
  }
  @objc func sync() {
    let game = Title.allCases.first {
      $0.id == NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }
    if front != game {
      front = game
      failed.removeAll()
    }
    let heat = ["Nominal", "Fair", "Serious", "Critical"][
      min(3, ProcessInfo.processInfo.thermalState.rawValue)]
    if thermal != heat { thermal = heat }
    let playing = enabled && game != nil
    if !playing && !panel.isVisible {
      if !workers.isEmpty || !samples.isEmpty { clear() }
      return
    }
    let apps = NSWorkspace.shared.runningApplications.filter { app in
      guard let id = app.bundleIdentifier, app.activationPolicy == .regular, !app.isTerminated
      else { return false }
      return AutoPolicy.eligible(id, exceptions: exceptions)
    }
    let names = apps.compactMap { $0.localizedName }.sorted().joined(separator: ", ")
    let line = names.isEmpty ? "No eligible apps open" : "Eligible: " + names
    if preview != line { preview = line }
    guard playing else {
      if !workers.isEmpty || !samples.isEmpty { clear() }
      return
    }
    var wanted = [Int32: String]()
    let now = ProcessInfo.processInfo.systemUptime
    var seen = Set<Int32>()
    for app in apps where !app.isActive {
      let pid = app.processIdentifier
      guard let cpu = AutoPolicy.cpuSeconds(pid), let id = app.bundleIdentifier else { continue }
      seen.insert(pid)
      if samples[pid, default: AutoPolicy()].sample(cpu: cpu, time: now) { wanted[pid] = id }
    }
    samples = samples.filter { seen.contains($0.key) }
    for pid in Array(workers.keys) where wanted[pid] == nil {
      if let (_, pipe) = workers.removeValue(forKey: pid) { try? pipe.fileHandleForWriting.close() }
    }
    for (pid, id) in wanted {
      if let (_, pipe) = workers[pid] {
        try? pipe.fileHandleForWriting.write(contentsOf: Data([1]))
        continue
      }
      if failed.contains(pid) { continue }
      let p = Process()
      let input = Pipe()
      let reply = Pipe()
      p.executableURL = Bundle.main.executableURL!.deletingLastPathComponent().appending(
        path: "PolicyWorker")
      p.arguments = [String(pid), id]
      p.standardInput = input
      p.standardOutput = reply
      p.terminationHandler = { proc in
        DispatchQueue.main.async {
          if proc.terminationStatus == 3 {
            self.status = "Restore failed. Restart the affected app."
          }
          if self.workers[pid]?.0 === proc {
            self.workers[pid] = nil
            if proc.terminationStatus != 0 {
              self.failed.insert(pid)
              self.status = "Policy unavailable for " + id
            }
          }
        }
      }
      do {
        try p.run()
        workers[pid] = (p, input)
      } catch {
        failed.insert(pid)
        status = "Worker launch failed."
      }
    }
  }
}

struct Dashboard: View {
  @ObservedObject var model: Manager
  @State private var cap = 120
  @State private var pacingOpen = false
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Image(systemName: "gamecontroller.fill").font(.largeTitle).foregroundStyle(.tint)
        VStack(alignment: .leading) {
          Text(model.front?.rawValue ?? "Waiting for a game").font(.title3.bold())
          Text("Thermal state · " + model.thermal).foregroundStyle(.secondary)
        }
        Spacer()
        Button("Refresh", systemImage: "arrow.clockwise") { model.refresh() }.labelStyle(.iconOnly)
      }
      GroupBox {
        VStack(alignment: .leading, spacing: 12) {
          Toggle("Automatically lower background priority", isOn: $model.enabled).toggleStyle(
            .switch
          ).onChange(
            of: model.enabled
          ) { model.persist() }
          Text(
            "While WoW or League is in front, busy browsers and productivity apps get lower priority. Excluded apps keep normal priority."
          ).foregroundStyle(.secondary)
          Text(model.preview).font(.caption).foregroundStyle(.secondary).lineLimit(2).help(
            model.preview)
          if !model.exceptions.isEmpty {
            Text("Excluded apps").font(.headline)
            ScrollView {
              ForEach(model.exceptions.keys.sorted(), id: \.self) { id in
                HStack {
                  Text(model.exceptions[id] ?? id)
                  Spacer()
                  Button("Remove exclusion") {
                    model.exceptions[id] = nil
                    model.persist()
                  }
                }
              }
            }.frame(height: min(95, CGFloat(model.exceptions.count) * 32))
          }
          HStack {
            Button("Exclude app…") { model.add() }
            Spacer()
            Text("\(model.workers.count) reduced").foregroundStyle(.secondary)
          }
        }.padding(6)
      }
      HStack {
        Text("Game settings").font(.headline)
        Spacer()
        Button("Frame pacing…") { pacingOpen = true }
          .sheet(isPresented: $pacingOpen) { PacingPanel(model: model) }
      }
      ForEach(Title.allCases, id: \.self) { title in
        HStack {
          VStack(alignment: .leading) {
            Text(title.rawValue).bold()
            Text(model.readings[title] ?? "Checking…").foregroundStyle(.secondary)
          }
          Spacer()
          if title == .wow {
            Picker("Cap", selection: $cap) {
              ForEach(title.options, id: \.self) { Text("\($0) FPS").tag($0) }
            }.labelsHidden().frame(width: 105)
            Button("Apply") { model.edit(title, cap) }
          } else {
            Button("Disable V-Sync") { model.edit(title, 0) }
          }
          Button("Restore") { model.edit(title, nil) }.disabled(!Tuning(title).saved)
        }.disabled(Tuning(title).paced)
      }
      Text(
        "Edit with the game closed. Changes persist until restored. Higher caps can increase heat. Disabling V-Sync may cause tearing."
      ).foregroundStyle(.secondary).font(.callout).fixedSize(horizontal: false, vertical: true)
      Divider()
      Text("WoW benchmark · /igm a  and  /igm b").font(.headline)
      Text(
        "With iGameMeter enabled, run each 60-second sample on the same route. Change one setting between runs."
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        LoginToggle()
        Text(model.status).font(.caption).lineLimit(2)
        Spacer()
        Button("Quit") { NSApp.terminate(nil) }
      }
    }.padding(22).frame(width: 490)
  }
}

struct PacingPanel: View {
  @ObservedObject var model: Manager
  @Environment(\.dismiss) private var dismiss
  @State private var game: Title = .wow
  @State private var preset: Pace = .synced
  @State private var history = [MatchStats]()
  @State private var status = ""
  @State private var current = ""
  func refresh() {
    let tune = Tuning(game)
    current =
      (try? tune.snapshot().name) ?? (tune.paced ? "Backup unreadable" : "No preset applied")
    preset = Pace(rawValue: current) ?? .synced
    if game == .lol { history = MatchStats.recent() }
  }
  func apply(_ pace: Pace?) {
    guard NSRunningApplication.runningApplications(withBundleIdentifier: game.id).isEmpty else {
      status = "Quit the game first."
      return
    }
    do {
      try Tuning(game).pacing(pace)
      status =
        pace == nil
        ? "Previous settings restored." : "Saved. Check the game's video menu after launch."
      model.refresh()
      refresh()
    } catch { status = error.localizedDescription }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Frame pacing").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Picker("Game", selection: $game) {
        ForEach(Title.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented).labelsHidden()
      Text("Saved settings · " + current).font(.headline)
      Picker("Preset", selection: $preset) {
        ForEach(Pace.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }.pickerStyle(.segmented).labelsHidden()
      Text(preset.detail).fixedSize(horizontal: false, vertical: true)
      Text(
        "Uses the game's own limiter. Targets are not measured frame times. Restore before using individual controls."
      ).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      HStack {
        Button("Restore previous") { apply(nil) }.disabled(!Tuning(game).paced)
        Spacer()
        Button("Apply " + preset.rawValue) { apply(preset) }.buttonStyle(.borderedProminent)
      }
      if !status.isEmpty {
        Text(status).font(.callout).fixedSize(horizontal: false, vertical: true)
      }
      Divider()
      if game == .lol {
        Text("Recent League matches").font(.headline)
        if history.isEmpty {
          Text("No completed match logs found.")
        } else {
          Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 7) {
            GridRow {
              Text("Start")
              Text("FPS")
              Text("Mean")
              Text("Std dev")
              Text("GPU")
            }
            ForEach(history) { r in
              GridRow {
                Text(String(r.id.prefix(16)).replacingOccurrences(of: "T", with: " "))
                Text(r.fps, format: .number.precision(.fractionLength(1)))
                Text(String(format: "%.2f", r.mean))
                Text(String(format: "%.2f", r.deviation))
                Text(String(format: "%.2f", r.gpu))
              }
            }
          }.monospacedDigit().font(.callout)
        }
        Text(
          "Times in ms. Compare similar scenes at the same cap. Lower standard deviation means more consistent intervals. Match logs include outliers. Verify the FPS cap in League after each change."
        ).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      } else {
        Text("WoW · Compare two runs").font(.headline)
        Text(
          "Use /igm a and /igm b on the same route. /igm graph shows recent UI frame times. Compare p99 and 1% low at the same cap."
        ).fixedSize(horizontal: false, vertical: true)
      }
    }.frame(width: 445).padding(22).onAppear { refresh() }.onChange(of: game) {
      status = ""
      refresh()
    }
  }
}
