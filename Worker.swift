import AppKit

// The private child process owns the policy until the UI closes its pipe.
@main struct Worker {
  static func main() {
    let args = CommandLine.arguments
    guard args.count == 3, let pid = Int32(args[1]), pid > 1,
      let target = NSRunningApplication(processIdentifier: pid), target.bundleIdentifier == args[2],
      target.activationPolicy == .regular, !target.isActive, !target.isTerminated
    else { exit(1) }
    let key = UInt32(pid)
    guard setpriority(PRIO_DARWIN_PROCESS, key, PRIO_DARWIN_BG) == 0 else { exit(2) }
    defer {
      if NSRunningApplication(processIdentifier: pid)?.launchDate == target.launchDate,
        !target.isTerminated && setpriority(PRIO_DARWIN_PROCESS, key, 0) != 0
      {
        exit(3)
      }
    }
    signal(SIGPIPE, SIG_IGN)
    var byte: UInt8 = 1
    if write(STDOUT_FILENO, &byte, 1) == 1 {
      var fd = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
      while poll(&fd, 1, 8000) > 0 && read(STDIN_FILENO, &byte, 1) == 1 {}
    }
  }
}
