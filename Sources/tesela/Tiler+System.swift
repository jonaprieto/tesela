import AppKit
import IOKit.pwr_mgt
import Layout

/// The Mac's own switches, as commands: volume, Wi-Fi and caffeine,
/// and the person's Shortcuts, which the picker lists.
extension Tiler {
  /// Through AppleScript's `set volume`, which needs no permission.
  func setVolume(_ v: Volume) {
    let change =
      switch v {
      case .level(let n):
        "set volume output volume \(n) without output muted"
      case .step(let n):
        "set volume output volume ((output volume of (get volume settings)) + \(n)) without output muted"
      case .mute: "set volume with output muted"
      case .unmute: "set volume without output muted"
      }
    let report =
      "set s to get volume settings\nif output muted of s then return \"muted\"\nreturn (output volume of s) as text"
    var error: NSDictionary?
    let now = NSAppleScript(source: change + "\n" + report)?
      .executeAndReturnError(&error)
    guard error == nil else {
      return toast(L("volume did not change"))
    }
    let level = now?.stringValue
    toast(
      level == "muted"
        ? L("muted")
        : level.map { L("volume \($0)%") } ?? L("volume changed"))
  }

  /// Through `networksetup` on the Wi-Fi device; nil turns it the
  /// other way round.
  func setWifi(_ on: Bool?) {
    let tool = "/usr/sbin/networksetup"
    Proc.run(tool, ["-listallhardwareports"], timeout: 5) {
      [weak self] out in
      guard let self, let device = out.flatMap(Parse.wifiDevice)
      else { return self?.toast(L("no Wi-Fi here")) ?? () }
      @MainActor func set(_ on: Bool) {
        Proc.run(
          tool, ["-setairportpower", device, on ? "on" : "off"],
          timeout: 10, log: "networksetup"
        ) { [weak self] r in
          self?.toast(
            r == nil
              ? L("Wi-Fi did not change")
              : on ? L("Wi-Fi on") : L("Wi-Fi off"))
        }
      }
      if let on { return set(on) }
      Proc.run(tool, ["-getairportpower", device], timeout: 5) {
        out in
        set(!(out.flatMap(Parse.wifiPower) ?? false))
      }
    }
  }

  /// Two assertions, as `caffeinate -di`: the screen stays on, and
  /// the system stays awake when the screen is turned off; for
  /// `minutes` or until turned off; `caffeine` alone turns it off
  /// when it is on. A closed lid sleeps the Mac as macOS decides.
  /// Released when tesela quits.
  func setCaffeine(_ minutes: Int?) {
    let wasOn = caffeine != nil
    caffeine?.ids.forEach { IOPMAssertionRelease($0) }
    caffeine = nil
    caffeineTimer?.invalidate()
    caffeineTimer = nil
    defer { onChange() }
    if minutes == 0 || (minutes == nil && wasOn) {
      return toast(L("the Mac can sleep"))
    }
    let ids = [
      kIOPMAssertionTypePreventUserIdleSystemSleep,
      kIOPMAssertionTypePreventUserIdleDisplaySleep
    ].compactMap(Self.assertion)
    guard ids.count == 2 else {
      ids.forEach { IOPMAssertionRelease($0) }
      return toast(L("could not keep the Mac awake"))
    }
    let until = minutes.map {
      Date().addingTimeInterval(Double($0) * 60)
    }
    caffeine = (ids, until)
    if let until {
      caffeineTimer = Timer.scheduledTimer(
        withTimeInterval: until.timeIntervalSinceNow, repeats: false
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.setCaffeine(0) }
      }
    }
    toast(
      minutes.map { L("awake for \($0) min") }
        ?? L("keeping the Mac awake"))
  }

  nonisolated static func assertion(_ type: String)
    -> IOPMAssertionID?
  {
    var id: IOPMAssertionID = 0
    return IOPMAssertionCreateWithName(
      type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
      "tesela caffeine" as CFString, &id) == kIOReturnSuccess
      ? id : nil
  }

  /// Clears the root domain's clamshell switch, which older versions
  /// set for caffeine and a kill could leave set, so the lid would
  /// not sleep the Mac. The switch is powerd's, which rewrites it.
  nonisolated static func clearLidSwitch() {
    let root = IOServiceGetMatchingService(
      kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    defer { IOObjectRelease(root) }
    var c: io_connect_t = 0
    guard IOServiceOpen(root, mach_task_self_, 0, &c) == KERN_SUCCESS
    else { return }
    defer { IOServiceClose(c) }
    var enable: UInt64 = 0
    _ = IOConnectCallScalarMethod(
      c, UInt32(kPMSetClamshellSleepState), &enable, 1, nil, nil)
  }

  /// macOS's own speed test, about 20 seconds of upload and download
  /// at once; the result stays on screen a while, since it is read
  /// rather than glanced at.
  func runSpeedtest() {
    guard speedtest?.isRunning != true else {
      return toast(L("speed test already running"))
    }
    toast(L("speed test, about 20 s"), seconds: 3)
    speedtest = Proc.run(
      "/usr/bin/networkQuality", ["-c"], timeout: 90,
      log: "networkQuality"
    ) { [weak self] out in
      self?.speedtest = nil
      self?.toast(
        out.flatMap(Parse.speedtest) ?? L("speed test failed"),
        seconds: 10)
    }
  }

  /// `shortcuts list`, in the background; the old list stays if it
  /// fails.
  func refreshShortcuts() {
    Proc.run("/usr/bin/shortcuts", ["list"], timeout: 10) {
      [weak self] out in
      guard let self, let out else { return }
      self.shortcuts = out.split(separator: "\n").map(String.init)
        .filter { !$0.isEmpty }
    }
  }

  /// Runs one as Shortcuts would; its own dialogs show if it has any.
  func runShortcut(_ name: String) {
    Proc.run(
      "/usr/bin/shortcuts", ["run", name], timeout: 3600,
      log: "shortcuts"
    ) { [weak self] out in
      if out == nil { self?.toast(L("\(name) did not run")) }
    }
  }
}
