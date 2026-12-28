//
//  SquirrelApplicationDelegate.swift
//  Squirrel
//
//  Created by Leo Liu on 5/6/24.
//

import UserNotifications
import AppKit

final class SquirrelApplicationDelegate: NSObject, NSApplicationDelegate {
  static let rimeWikiURL = URL(string: "https://github.com/rime/home/wiki")!
  static let notificationIdentifier = "YiMeNotification"

  let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee
  var config: SquirrelConfig?
  var panel: SquirrelPanel?
  var enableNotifications = false
  var styleNeedsReload = false
  private var lexiconUpdateProcess: Process?
  private var lexiconUpdateWindow: NSWindow?
  private var lexiconUpdateStatusLabel: NSTextField?
  private var lexiconUpdatePercentLabel: NSTextField?
  private var lexiconUpdateProgressBar: NSProgressIndicator?
  private var lexiconUpdateTimer: Timer?
  private var lexiconUpdateAutoCloseTimer: Timer?
  private var lexiconUpdateProgressURL: URL?
  private var lexiconUpdateLastStage = ""

  func applicationWillFinishLaunching(_ notification: Notification) {
    panel = SquirrelPanel(position: .zero)
    addObservers()
  }

  func applicationWillTerminate(_ notification: Notification) {
    // swiftlint:disable:next notification_center_detachment
    NotificationCenter.default.removeObserver(self)
    DistributedNotificationCenter.default().removeObserver(self)
    panel?.hide()
  }

  func deploy() {
    print("Start maintenance...")
    self.shutdownRime()
    self.startRime(fullCheck: true)
    self.loadSettings()
    self.styleNeedsReload = true
  }

  func syncUserData() {
    print("Sync user data")
    _ = rimeAPI.sync_user_data()
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    if SquirrelApp.needsFirstRunData {
      DispatchQueue.main.async { [weak self] in
        self?.beginFirstRunSetup()
      }
    }
  }

  func beginFirstRunSetup() {
    SquirrelApp.needsFirstRunData = false
    if let process = lexiconUpdateProcess, process.isRunning {
      lexiconUpdateWindow?.makeKeyAndOrderFront(nil)
      return
    }
    startLexiconUpdate(firstRun: true)
  }

  func updateLexicon() {
    if let process = lexiconUpdateProcess, process.isRunning {
      lexiconUpdateWindow?.makeKeyAndOrderFront(nil)
      Self.showMessage(msgText: NSLocalizedString("Lexicon update is already running.", comment: "Lexicon update"))
      return
    }
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = NSLocalizedString("Update Lexicon", comment: "Lexicon update alert")
    alert.informativeText = NSLocalizedString("Download the latest rime_ice dictionaries from the NJU mirror and update the dictionaries shared by Xiaohe double pinyin and Rime Ice? Existing dictionaries are backed up first. Custom configs, flypy schemas and other files are not changed.", comment: "Lexicon update alert")
    alert.addButton(withTitle: NSLocalizedString("Update", comment: "Lexicon update button"))
    alert.addButton(withTitle: NSLocalizedString("Cancel", comment: "Lexicon update button"))
    guard alert.runModal() == .alertFirstButtonReturn else { return }
    startLexiconUpdate(firstRun: false)
  }

  private func startLexiconUpdate(firstRun: Bool) {
    if let process = lexiconUpdateProcess, process.isRunning {
      lexiconUpdateWindow?.makeKeyAndOrderFront(nil)
      Self.showMessage(msgText: NSLocalizedString("Lexicon update is already running.", comment: "Lexicon update"))
      return
    }
    let scriptURL = SquirrelApp.userDir.appendingPathComponent("scripts/update-rime-ice.sh")
    guard FileManager.default.fileExists(atPath: scriptURL.path) else {
      let alert = NSAlert()
      alert.messageText = NSLocalizedString("Update Lexicon", comment: "Lexicon update alert")
      alert.informativeText = String(format: NSLocalizedString("Update script not found: %@", comment: "Lexicon update"), scriptURL.path)
      alert.runModal()
      return
    }
    let logURL = SquirrelApp.logDir.appendingPathComponent("update-rime-ice.log")
    let progressURL = SquirrelApp.logDir.appendingPathComponent("update-progress.txt")
    do {
      try FileManager.default.createDirectory(at: SquirrelApp.logDir, withIntermediateDirectories: true)
      if !FileManager.default.fileExists(atPath: logURL.path) {
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
      }
      try? FileManager.default.removeItem(at: progressURL)
      lexiconUpdateProgressURL = progressURL
      lexiconUpdateLastStage = ""
      showLexiconUpdateWindow(title: firstRun ? NSLocalizedString("First-Run Setup", comment: "First-run setup") : NSLocalizedString("Update Lexicon", comment: "Lexicon update alert"))
      if firstRun {
        setLexiconUpdateStatus(NSLocalizedString("Preparing first-run data...", comment: "First-run setup"), indeterminate: true)
      } else {
        setLexiconUpdateStatus(NSLocalizedString("Preparing to update dictionaries...", comment: "Lexicon update"), indeterminate: true)
      }
      let logHandle = try FileHandle(forWritingTo: logURL)
      try logHandle.truncate(atOffset: 0)
      try logHandle.write(contentsOf: Data("[\(Date())] \(firstRun ? "first-run" : "manual") data update started\n".utf8))
      let process = Process()
      process.executableURL = URL(fileURLWithPath: "/bin/bash")
      process.arguments = [scriptURL.path, "--apply"]
      var environment = ProcessInfo.processInfo.environment
      environment["RIME_DIR"] = SquirrelApp.userDir.path
      environment["YIME_UPDATE_PROGRESS"] = progressURL.path
      process.environment = environment
      process.standardOutput = logHandle
      process.standardError = logHandle
      process.terminationHandler = { [weak self] proc in
        try? logHandle.close()
        DispatchQueue.main.async {
          self?.lexiconUpdateProcess = nil
          self?.stopLexiconPolling()
          if proc.terminationStatus == 0 {
            self?.setLexiconUpdateStatus(NSLocalizedString("Lexicon updated. Redeploying...", comment: "Lexicon update"), indeterminate: true)
            self?.lexiconUpdateWindow?.displayIfNeeded()
            Self.showMessage(msgText: NSLocalizedString("Lexicon updated. Redeploying...", comment: "Lexicon update"))
            self?.deploy()
            self?.finishLexiconUpdate(success: true)
          } else {
            self?.finishLexiconUpdate(success: false)
            Self.showMessage(msgText: NSLocalizedString("Lexicon update failed. Check Logs... (update-rime-ice.log).", comment: "Lexicon update"))
          }
        }
      }
      lexiconUpdateProcess = process
      Self.showMessage(msgText: NSLocalizedString("Updating dictionaries...", comment: "Lexicon update"))
      try process.run()
      startLexiconPolling()
    } catch {
      lexiconUpdateProcess = nil
      stopLexiconPolling()
      finishLexiconUpdate(success: false)
      Self.showMessage(msgText: "\(NSLocalizedString("Lexicon update failed. Check Logs... (update-rime-ice.log).", comment: "Lexicon update")) \(error.localizedDescription)")
    }
  }

  private func showLexiconUpdateWindow(title: String) {
    stopLexiconPolling()
    lexiconUpdateAutoCloseTimer?.invalidate()
    lexiconUpdateAutoCloseTimer = nil
    lexiconUpdateWindow?.orderOut(nil)

    let contentRect = NSRect(x: 0, y: 0, width: 460, height: 100)
    let window = NSWindow(contentRect: contentRect, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.title = title
    window.isReleasedWhenClosed = false
    window.level = .floating
    window.center()
    window.standardWindowButton(.closeButton)?.isEnabled = false

    let content = NSView(frame: contentRect)
    let status = NSTextField(labelWithString: "")
    status.frame = NSRect(x: 24, y: 64, width: 330, height: 20)
    status.autoresizingMask = [.width]
    status.lineBreakMode = .byTruncatingTail
    status.font = NSFont.systemFont(ofSize: 13)
    let percent = NSTextField(labelWithString: "")
    percent.frame = NSRect(x: 356, y: 64, width: 80, height: 20)
    percent.alignment = .right
    percent.autoresizingMask = [.minXMargin]
    percent.font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
    let bar = NSProgressIndicator(frame: NSRect(x: 24, y: 32, width: 412, height: 18))
    bar.style = .bar
    bar.isIndeterminate = true
    bar.minValue = 0
    bar.maxValue = 100
    bar.startAnimation(nil)
    content.addSubview(status)
    content.addSubview(percent)
    content.addSubview(bar)
    window.contentView = content

    lexiconUpdateWindow = window
    lexiconUpdateStatusLabel = status
    lexiconUpdatePercentLabel = percent
    lexiconUpdateProgressBar = bar
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  private func setLexiconUpdateStatus(_ text: String, percent: Int? = nil, indeterminate: Bool) {
    lexiconUpdateStatusLabel?.stringValue = text
    guard let bar = lexiconUpdateProgressBar, let percentLabel = lexiconUpdatePercentLabel else { return }
    if indeterminate {
      percentLabel.stringValue = ""
      if !bar.isIndeterminate {
        bar.isIndeterminate = true
      }
      bar.startAnimation(nil)
    } else {
      bar.stopAnimation(nil)
      bar.isIndeterminate = false
      bar.doubleValue = Double(percent ?? 0)
      percentLabel.stringValue = percent.map { "\($0)%" } ?? ""
    }
  }

  private func startLexiconPolling() {
    stopLexiconPolling()
    let timer = Timer(timeInterval: 0.15, repeats: true) { [weak self] _ in
      self?.refreshLexiconProgress()
    }
    RunLoop.main.add(timer, forMode: .common)
    lexiconUpdateTimer = timer
  }

  private func stopLexiconPolling() {
    lexiconUpdateTimer?.invalidate()
    lexiconUpdateTimer = nil
  }

  private func refreshLexiconProgress() {
    guard let url = lexiconUpdateProgressURL,
          let raw = try? String(contentsOf: url, encoding: .utf8) else { return }
    let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !line.isEmpty else { return }
    let parts = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    let stage = parts.first ?? ""
    let percent = parts.count > 1 ? Int(parts[1]) : nil
    func downloadStatus(_ key: String) {
      if let percent = percent {
        setLexiconUpdateStatus(NSLocalizedString(key, comment: "Lexicon update"), percent: percent, indeterminate: false)
      } else {
        setLexiconUpdateStatus(NSLocalizedString(key, comment: "Lexicon update"), indeterminate: true)
      }
    }
    switch stage {
    case "prepare":
      setLexiconUpdateStatus(NSLocalizedString("Preparing to update dictionaries...", comment: "Lexicon update"), indeterminate: true)
    case "flypy-download":
      downloadStatus("Downloading Xiaohe shape data...")
    case "flypy-verify":
      setLexiconUpdateStatus(NSLocalizedString("Verifying Xiaohe shape data...", comment: "Lexicon update"), indeterminate: true)
    case "flypy-sync":
      setLexiconUpdateStatus(NSLocalizedString("Syncing Xiaohe shape data...", comment: "Lexicon update"), indeterminate: true)
    case "download":
      downloadStatus("Downloading rime-ice dictionaries...")
    case "verify":
      setLexiconUpdateStatus(NSLocalizedString("Verifying dictionary package...", comment: "Lexicon update"), indeterminate: true)
    case "backup":
      setLexiconUpdateStatus(NSLocalizedString("Backing up current dictionaries...", comment: "Lexicon update"), indeterminate: true)
    case "sync":
      setLexiconUpdateStatus(NSLocalizedString("Syncing dictionary files...", comment: "Lexicon update"), indeterminate: true)
    case "done":
      setLexiconUpdateStatus(NSLocalizedString("Lexicon updated. Redeploying...", comment: "Lexicon update"), indeterminate: true)
    case "error":
      setLexiconUpdateStatus(NSLocalizedString("Dictionary update failed.", comment: "Lexicon update"), indeterminate: false)
    default:
      break
    }
  }

  private func finishLexiconUpdate(success: Bool) {
    lexiconUpdateWindow?.standardWindowButton(.closeButton)?.isEnabled = true
    if success {
      setLexiconUpdateStatus(NSLocalizedString("Dictionary update complete.", comment: "Lexicon update"), percent: 100, indeterminate: false)
      lexiconUpdateWindow?.makeKeyAndOrderFront(nil)
      lexiconUpdateWindow?.displayIfNeeded()
      lexiconUpdateAutoCloseTimer?.invalidate()
      lexiconUpdateAutoCloseTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in
        self?.lexiconUpdateWindow?.orderOut(nil)
      }
    } else {
      setLexiconUpdateStatus(NSLocalizedString("Lexicon update failed. Check Logs... (update-rime-ice.log).", comment: "Lexicon update"), indeterminate: false)
      lexiconUpdateWindow?.makeKeyAndOrderFront(nil)
    }
  }

  func openLogFolder() {
    NSWorkspace.shared.open(SquirrelApp.logDir)
  }

  func openRimeFolder() {
    NSWorkspace.shared.open(SquirrelApp.userDir)
  }

  func openWiki() {
    NSWorkspace.shared.open(Self.rimeWikiURL)
  }

  static func showMessage(msgText: String?) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .provisional]) { _, error in
      if let error = error {
        print("User notification authorization error: \(error.localizedDescription)")
      }
    }
    center.getNotificationSettings { settings in
      if (settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional) && settings.alertSetting == .enabled {
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("YiMe", comment: "Notification title")
        if let msgText = msgText {
          content.subtitle = msgText
        }
        content.interruptionLevel = .active
        let request = UNNotificationRequest(identifier: Self.notificationIdentifier, content: content, trigger: nil)
        center.add(request) { error in
          if let error = error {
            print("User notification request error: \(error.localizedDescription)")
          }
        }
      }
    }
  }

  func setupRime() {
    createDirIfNotExist(path: SquirrelApp.userDir)
    createDirIfNotExist(path: SquirrelApp.logDir)
    // swiftlint:disable identifier_name
    let notification_handler: @convention(c) (UnsafeMutableRawPointer?, RimeSessionId, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void = notificationHandler
    let context_object = Unmanaged.passUnretained(self).toOpaque()
    // swiftlint:enable identifier_name
    rimeAPI.set_notification_handler(notification_handler, context_object)

    var squirrelTraits = RimeTraits.rimeStructInit()
    squirrelTraits.setCString(Bundle.main.sharedSupportPath!, to: \.shared_data_dir)
    squirrelTraits.setCString(SquirrelApp.userDir.path(), to: \.user_data_dir)
    squirrelTraits.setCString(SquirrelApp.logDir.path(), to: \.log_dir)
    squirrelTraits.setCString("YiMe", to: \.distribution_code_name)
    squirrelTraits.setCString("YiMe", to: \.distribution_name)
    squirrelTraits.setCString(Bundle.main.object(forInfoDictionaryKey: kCFBundleVersionKey as String) as! String, to: \.distribution_version)
    squirrelTraits.setCString("rime.yime", to: \.app_name)
    rimeAPI.setup(&squirrelTraits)
  }

  func startRime(fullCheck: Bool) {
    print("Initializing la rime...")
    rimeAPI.initialize(nil)
    // check for configuration updates
    if rimeAPI.start_maintenance(fullCheck) {
      // update squirrel config
      // print("[DEBUG] maintenance suceeds")
      _ = rimeAPI.deploy_config_file("squirrel.yaml", "config_version")
    } else {
      // print("[DEBUG] maintenance fails")
    }
  }

  func loadSettings() {
    config = SquirrelConfig()
    if !config!.openBaseConfig() {
      return
    }

    enableNotifications = config!.getString("show_notifications_when") != "never"
    if let panel = panel, let config = self.config {
      panel.load(config: config, forDarkMode: false)
      panel.load(config: config, forDarkMode: true)
    }
  }

  func loadSettings(for schemaID: String) {
    if schemaID.count == 0 || schemaID.first == "." {
      return
    }
    let schema = SquirrelConfig()
    if let panel = panel, let config = self.config {
      if schema.open(schemaID: schemaID, baseConfig: config) && schema.has(section: "style") {
        panel.load(config: schema, forDarkMode: false)
        panel.load(config: schema, forDarkMode: true)
      } else {
        panel.load(config: config, forDarkMode: false)
        panel.load(config: config, forDarkMode: true)
      }
    }
    schema.close()
  }

  // prevent freezing the system
  func problematicLaunchDetected() -> Bool {
    var detected = false
    let logFile = FileManager.default.temporaryDirectory.appendingPathComponent("yime_launch.json", conformingTo: .json)
    // print("[DEBUG] archive: \(logFile)")
    do {
      let archive = try Data(contentsOf: logFile, options: [.uncached])
      let decoder = JSONDecoder()
      decoder.dateDecodingStrategy = .millisecondsSince1970
      let previousLaunch = try decoder.decode(Date.self, from: archive)
      if previousLaunch.timeIntervalSinceNow >= -2 {
        detected = true
      }
    } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {

    } catch {
      print("Error occurred during processing launch time archive: \(error.localizedDescription)")
      return detected
    }
    do {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .millisecondsSince1970
      let record = try encoder.encode(Date.now)
      try record.write(to: logFile)
    } catch {
      print("Error occurred during saving launch time to archive: \(error.localizedDescription)")
    }
    return detected
  }

  // add an awakeFromNib item so that we can set the action method.  Note that
  // any menuItems without an action will be disabled when displayed in the Text
  // Input Menu.
  func addObservers() {
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(forName: NSWorkspace.willPowerOffNotification, object: nil, queue: nil, using: workspaceWillPowerOff)

    let notifCenter = DistributedNotificationCenter.default()
    notifCenter.addObserver(forName: .init("YiMeReloadNotification"), object: nil, queue: nil, using: rimeNeedsReload)
    notifCenter.addObserver(forName: .init("YiMeSyncNotification"), object: nil, queue: nil, using: rimeNeedsSync)
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    print("YiMe is quitting.")
    rimeAPI.cleanup_all_sessions()
    return .terminateNow
  }

}

private func notificationHandler(contextObject: UnsafeMutableRawPointer?, sessionId: RimeSessionId, messageTypeC: UnsafePointer<CChar>?, messageValueC: UnsafePointer<CChar>?) {
  let delegate: SquirrelApplicationDelegate = Unmanaged<SquirrelApplicationDelegate>.fromOpaque(contextObject!).takeUnretainedValue()

  let messageType = messageTypeC.map { String(cString: $0) }
  let messageValue = messageValueC.map { String(cString: $0) }
  if messageType == "deploy" {
    switch messageValue {
    case "start":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_start", comment: ""))
    case "success":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_success", comment: ""))
    case "failure":
      SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_failure", comment: ""))
    default:
      break
    }
    return
  }
  // off
  if !delegate.enableNotifications {
    return
  }

  if messageType == "schema", let messageValue = messageValue, let schemaName = try? /^[^\/]*\/(.*)$/.firstMatch(in: messageValue)?.output.1 {
    delegate.showStatusMessage(msgTextLong: String(schemaName), msgTextShort: String(schemaName))
    return
  } else if messageType == "option" {
    let state = messageValue?.first != "!"
    let optionName = if state {
      messageValue
    } else {
      String(messageValue![messageValue!.index(after: messageValue!.startIndex)...])
    }
    if let optionName = optionName {
      optionName.withCString { name in
        let stateLabelLong = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, false)
        let stateLabelShort = delegate.rimeAPI.get_state_label_abbreviated(sessionId, name, state, true)
        let longLabel = stateLabelLong.str.map { String(cString: $0) }
        let shortLabel = stateLabelShort.str.map { String(cString: $0) }
        delegate.showStatusMessage(msgTextLong: longLabel, msgTextShort: shortLabel)
      }
    }
  }
}

private extension SquirrelApplicationDelegate {
  func showStatusMessage(msgTextLong: String?, msgTextShort: String?) {
    if !(msgTextLong ?? "").isEmpty || !(msgTextShort ?? "").isEmpty {
      panel?.updateStatus(long: msgTextLong ?? "", short: msgTextShort ?? "")
    }
  }

  func shutdownRime() {
    config?.close()
    rimeAPI.finalize()
  }

  func workspaceWillPowerOff(_: Notification) {
    print("Finalizing before logging out.")
    self.shutdownRime()
  }

  func rimeNeedsReload(_: Notification) {
    print("Reloading rime on demand.")
    self.deploy()
  }

  func rimeNeedsSync(_: Notification) {
    print("Sync rime on demand.")
    self.syncUserData()
  }

  func createDirIfNotExist(path: URL) {
    let fileManager = FileManager.default
    if !fileManager.fileExists(atPath: path.path()) {
      do {
        try fileManager.createDirectory(at: path, withIntermediateDirectories: true)
      } catch {
        print("Error creating user data directory: \(path.path())")
      }
    }
  }
}

extension NSApplication {
  var squirrelAppDelegate: SquirrelApplicationDelegate {
    self.delegate as! SquirrelApplicationDelegate
  }
}
