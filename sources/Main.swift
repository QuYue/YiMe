//
//  Main.swift
//  Squirrel
//
//  Created by Leo Liu on 5/10/24.
//

import Foundation
import InputMethodKit

@main
struct SquirrelApp {
  static let userDir: URL = {
    if let override = ProcessInfo.processInfo.environment["YIME_USER_DIR"], !override.isEmpty {
      return URL(fileURLWithPath: override, isDirectory: true)
    }
    if let pwuid = getpwuid(getuid()) {
      return URL(fileURLWithFileSystemRepresentation: pwuid.pointee.pw_dir, isDirectory: true, relativeTo: nil).appending(components: "Library", "Yime")
    }
    return try! FileManager.default.url(for: .libraryDirectory, in: .userDomainMask, appropriateFor: nil, create: false).appendingPathComponent("Yime", isDirectory: true)
  }()
  static var needsFirstRunData = false
  static let appDir = Bundle.main.bundleURL
  static let logDir = FileManager.default.temporaryDirectory.appending(component: "rime.yime", directoryHint: .isDirectory)

  // swiftlint:disable:next cyclomatic_complexity
  static func main() {
    let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee

    let handled = autoreleasepool {
      let installer = SquirrelInstaller()
      let args = CommandLine.arguments
      if args.count > 1 {
        switch args[1] {
        case "--quit":
          let bundleId = Bundle.main.bundleIdentifier!
          let runningSquirrels = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
          runningSquirrels.forEach { $0.terminate() }
          return true
        case "--reload":
          DistributedNotificationCenter.default().postNotificationName(.init("YiMeReloadNotification"), object: nil, userInfo: nil, deliverImmediately: true)
          return true
        case "--register-input-source", "--install":
          installer.register()
          return true
        case "--enable-input-source":
          if args.count > 2 {
            let modes = args[2...].map { SquirrelInstaller.InputMode(rawValue: $0) }.compactMap { $0 }
            if !modes.isEmpty {
              installer.enable(modes: modes)
              return true
            }
          }
          installer.enable()
          return true
        case "--disable-input-source":
          if args.count > 2 {
            let modes = args[2...].map { SquirrelInstaller.InputMode(rawValue: $0) }.compactMap { $0 }
            if !modes.isEmpty {
              installer.disable(modes: modes)
              return true
            }
          }
          installer.disable()
          return true
        case "--select-input-source":
          if args.count > 2, let mode = SquirrelInstaller.InputMode(rawValue: args[2]) {
            installer.select(mode: mode)
          } else {
            installer.select()
          }
          return true
        case "--build":
          // Notification
          SquirrelApplicationDelegate.showMessage(msgText: NSLocalizedString("deploy_update", comment: ""))
          // Build all schemas in current directory
          var builderTraits = RimeTraits.rimeStructInit()
          builderTraits.setCString("rime.yime-builder", to: \.app_name)
          rimeAPI.setup(&builderTraits)
          rimeAPI.deployer_initialize(nil)
          _ = rimeAPI.deploy()
          return true
        case "--sync":
          DistributedNotificationCenter.default().postNotificationName(.init("YiMeSyncNotification"), object: nil, userInfo: nil, deliverImmediately: true)
          return true
        case "--help":
          print(helpDoc)
          return true
        default:
          break
        }
      }
      return false
    }
    if handled {
      return
    }

    autoreleasepool {
      // find the bundle identifier and then initialize the input method server
      let main = Bundle.main
      let connectionName = main.object(forInfoDictionaryKey: "InputMethodConnectionName") as! String
      _ = IMKServer(name: connectionName, bundleIdentifier: main.bundleIdentifier!)
      // load the bundle explicitly because in this case the input method is a
      // background only application
      let app = NSApplication.shared
      let delegate = SquirrelApplicationDelegate()
      app.delegate = delegate
      app.setActivationPolicy(.accessory)

      // opencc will be configured with relative dictionary paths
      FileManager.default.changeCurrentDirectoryPath(main.sharedSupportPath!)

      if NSApp.squirrelAppDelegate.problematicLaunchDetected() {
        print("Problematic launch detected!")
        let args = ["Problematic launch detected! YiMe may be suffering a crash due to improper configuration. Revert previous modifications to see if the problem recurs."]
        let task = Process()
        task.executableURL = "/usr/bin/say".withCString { dir in
          URL(fileURLWithFileSystemRepresentation: dir, isDirectory: false, relativeTo: nil)
        }
        task.arguments = args
        try? task.run()
      } else {
        SquirrelApp.installSeedIfNeeded()
        NSApp.squirrelAppDelegate.setupRime()
        NSApp.squirrelAppDelegate.startRime(fullCheck: false)
        NSApp.squirrelAppDelegate.loadSettings()
        print("YiMe reporting!")
      }

      // finally run everything
      app.run()
      print("YiMe is quitting...")
      rimeAPI.finalize()
    }
    return
  }

  /// 首次启动时把安装包内置的配置（三套方案/自定义配置/Lua 等）复制到用户目录。
  /// 已有用户配置时直接跳过，避免覆盖用户设置与词库；
  /// 复制了配置但缺少大词库时，标记 needsFirstRunData 供 App 引导下载。
  static func installSeedIfNeeded() {
    let fm = FileManager.default
    guard let seedDir = Bundle.main.resourceURL?.appendingPathComponent("YimeSeed", isDirectory: true),
          fm.fileExists(atPath: seedDir.path) else { return }
    let dest = userDir
    let existing = (try? fm.contentsOfDirectory(atPath: dest.path)) ?? []
    let hasUserConfig = existing.contains { $0.hasSuffix(".custom.yaml") || $0.hasSuffix(".schema.yaml") }
    guard !hasUserConfig else { return }
    guard let enumerator = fm.enumerator(at: seedDir, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { return }
    var copied = false
    for case let src as URL in enumerator {
      let rel = String(src.path.dropFirst(seedDir.path.count + 1))
      guard !rel.isEmpty else { continue }
      let dst = dest.appendingPathComponent(rel)
      var isDir: ObjCBool = false
      guard fm.fileExists(atPath: src.path, isDirectory: &isDir) else { continue }
      if isDir.boolValue {
        try? fm.createDirectory(at: dst, withIntermediateDirectories: true)
      } else if !fm.fileExists(atPath: dst.path) {
        try? fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
        do {
          try fm.copyItem(at: src, to: dst)
          copied = true
        } catch {
          print("Failed to copy seed file \(rel): \(error)")
        }
      }
    }
    if copied {
      let required = [
        "build/flypy.table.bin",
        "flypy_shape.dict.yaml",
        "flypydz.dict.yaml",
        "flypy_sys.txt",
        "flypy_full全码字.txt",
        "cn_dicts/8105.dict.yaml",
        "rime_ice.dict.yaml",
      ]
      needsFirstRunData = required.contains { !fm.fileExists(atPath: dest.appendingPathComponent($0).path) }
      print("YiMe seed copied; needsFirstRunData=\(needsFirstRunData)")
    }
  }

  static let helpDoc = """
Supported arguments:
Perform actions:
  --quit                     quit all YiMe process
  --reload                   deploy
  --sync                     sync user data
  --build                    build all schemas in current directory
Install YiMe:
  --install, --register-input-source    register input source
  --enable-input-source [source id...]  input source list optional
  --disable-input-source [source id...] input source list optional
  --select-input-source [source id]     input source optional
"""
}
