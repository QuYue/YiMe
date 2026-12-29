//
//  SquirrelConfig.swift
//  Squirrel
//
//  Created by Leo Liu on 5/9/24.
//

import AppKit

final class SquirrelConfig {
  private let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee
  private(set) var isOpen = false

  private var cache: [String: Any] = [:]
  private var config: RimeConfig = .init()
  private var baseConfig: SquirrelConfig?

  func openBaseConfig() -> Bool {
    close()
    isOpen = rimeAPI.config_open("squirrel", &config)
    return isOpen
  }

  func open(schemaID: String, baseConfig: SquirrelConfig?) -> Bool {
    close()
    isOpen = rimeAPI.schema_open(schemaID, &config)
    if isOpen {
      self.baseConfig = baseConfig
    }
    return isOpen
  }

  func close() {
    if isOpen {
      _ = rimeAPI.config_close(&config)
      baseConfig = nil
      isOpen = false
    }
  }

  deinit {
    close()
  }

  func has(section: String) -> Bool {
    if isOpen {
      var iterator: RimeConfigIterator = .init()
      if rimeAPI.config_begin_map(&iterator, &config, section) {
        rimeAPI.config_end(&iterator)
        return true
      }
    }
    return false
  }

  func getBool(_ option: String) -> Bool? {
    if let cachedValue = cachedValue(of: Bool.self, forKey: option) {
      return cachedValue
    }
    var value = false
    if isOpen && rimeAPI.config_get_bool(&config, option, &value) {
      cache[option] = value
      return value
    }
    return baseConfig?.getBool(option)
  }

  func getDouble(_ option: String) -> CGFloat? {
    if let cachedValue = cachedValue(of: Double.self, forKey: option) {
      return cachedValue
    }
    var value: Double = 0
    if isOpen && rimeAPI.config_get_double(&config, option, &value) {
      cache[option] = value
      return value
    }
    return baseConfig?.getDouble(option)
  }

  func getString(_ option: String) -> String? {
    if let cachedValue = cachedValue(of: String.self, forKey: option) {
      return cachedValue
    }
    if isOpen, let value = rimeAPI.config_get_cstring(&config, option) {
      cache[option] = String(cString: value)
      return String(cString: value)
    }
    return baseConfig?.getString(option)
  }

  func getColor(_ option: String, inSpace colorSpace: SquirrelTheme.RimeColorSpace) -> NSColor? {
    if let cachedValue = cachedValue(of: NSColor.self, forKey: option) {
      return cachedValue
    }
    if let colorStr = getString(option), let color = color(from: colorStr, inSpace: colorSpace) {
      cache[option] = color
      return color
    }
    return baseConfig?.getColor(option, inSpace: colorSpace)
  }

  func getAppOptions(_ appName: String) -> [String: Bool] {
    let rootKey = "app_options/\(appName)"
    var appOptions = [String: Bool]()
    var iterator = RimeConfigIterator()
    _ = rimeAPI.config_begin_map(&iterator, &config, rootKey)
    while rimeAPI.config_next(&iterator) {
      // print("[DEBUG] option[\(iterator.index)]: \(String(cString: iterator.key)), path: (\(String(cString: iterator.path))")
      if let key = iterator.key, let path = iterator.path, let value = getBool(String(cString: path)) {
        appOptions[String(cString: key)] = value
      }
    }
    rimeAPI.config_end(&iterator)
    return appOptions
  }
}

private extension SquirrelConfig {
  func cachedValue<T>(of: T.Type, forKey key: String) -> T? {
    return cache[key] as? T
  }

  func color(from colorStr: String, inSpace colorSpace: SquirrelTheme.RimeColorSpace) -> NSColor? {
    if let matched = try? /0x([A-Fa-f0-9]{2})([A-Fa-f0-9]{2})([A-Fa-f0-9]{2})([A-Fa-f0-9]{2})/.wholeMatch(in: colorStr) {
      let (_, alpha, blue, green, red) = matched.output
      return color(alpha: Int(alpha, radix: 16)!, red: Int(red, radix: 16)!, green: Int(green, radix: 16)!, blue: Int(blue, radix: 16)!, colorSpace: colorSpace)
    } else if let matched = try? /0x([A-Fa-f0-9]{2})([A-Fa-f0-9]{2})([A-Fa-f0-9]{2})/.wholeMatch(in: colorStr) {
      let (_, blue, green, red) = matched.output
      return color(alpha: 255, red: Int(red, radix: 16)!, green: Int(green, radix: 16)!, blue: Int(blue, radix: 16)!, colorSpace: colorSpace)
    } else {
      return nil
    }
  }

  func color(alpha: Int, red: Int, green: Int, blue: Int, colorSpace: SquirrelTheme.RimeColorSpace) -> NSColor {
    switch colorSpace {
    case .displayP3:
      return NSColor(displayP3Red: CGFloat(red) / 255,
                     green: CGFloat(green) / 255,
                     blue: CGFloat(blue) / 255,
                     alpha: CGFloat(alpha) / 255)
    case .sRGB:
      return NSColor(srgbRed: CGFloat(red) / 255,
                     green: CGFloat(green) / 255,
                     blue: CGFloat(blue) / 255,
                     alpha: CGFloat(alpha) / 255)
    }
  }
}

// MARK: - 方案菜单数据

struct SchemaMenuSchema {
  let id: String
  let name: String
}

struct SchemaMenuSwitch {
  let name: String
  let states: [String]
  let abbrev: [String]
  let defaultState: Int

  func label(for state: Int, abbreviated: Bool) -> String {
    guard state >= 0, state < states.count else { return "" }
    let fullLabel = states[state]
    if abbreviated {
      if state < abbrev.count, !abbrev[state].isEmpty {
        return abbrev[state]
      }
      return String(displayLabel(fullLabel).prefix(1))
    }
    return displayLabel(fullLabel)
  }

  // 旧配置里把两态叫作“正常/单字”；菜单统一显示为单字“词/单”。
  private func displayLabel(_ label: String) -> String {
    if name == "search_single_char" {
      if label == "正常" || label == "词组" {
        return "词"
      }
      if label == "单字" {
        return "单"
      }
    }
    return label
  }
}

enum SchemaMenuConfigReader {
  // 方案顺序与 Rime switcher 一致：当前方案置顶，其余按最近使用时间倒序。
  static func loadSchemas(activeSchemaID: String) -> [SchemaMenuSchema] {
    let api = rime_get_api_stdbool().pointee
    var ids: [String] = []
    var defaultConfig = RimeConfig()
    if api.config_open("default", &defaultConfig) {
      var iterator = RimeConfigIterator()
      if api.config_begin_list(&iterator, &defaultConfig, "schema_list") {
        while api.config_next(&iterator) {
          guard let path = iterator.path else { continue }
          let key = String(cString: path) + "/schema"
          if let value = api.config_get_cstring(&defaultConfig, key) {
            ids.append(String(cString: value))
          }
        }
        api.config_end(&iterator)
      }
      _ = api.config_close(&defaultConfig)
    }

    // 去重
    var seen = Set<String>()
    ids = ids.filter { seen.insert($0).inserted }
    if !activeSchemaID.isEmpty, !seen.contains(activeSchemaID) {
      ids.insert(activeSchemaID, at: 0)
      seen.insert(activeSchemaID)
    }

    var accessTimes: [String: Int] = [:]
    var userConfig = RimeConfig()
    if api.user_config_open("user", &userConfig) {
      for id in ids {
        var timestamp: Int32 = 0
        if api.config_get_int(&userConfig, "var/schema_access_time/\(id)", &timestamp) {
          accessTimes[id] = Int(timestamp)
        }
      }
      _ = api.config_close(&userConfig)
    }

    var entries: [(id: String, name: String, order: Int)] = []
    for (order, id) in ids.enumerated() {
      var schemaConfig = RimeConfig()
      guard api.schema_open(id, &schemaConfig) else { continue }
      var name = id
      if let value = api.config_get_cstring(&schemaConfig, "schema/name") {
        name = String(cString: value)
      }
      _ = api.config_close(&schemaConfig)
      entries.append((id, name, order))
    }

    guard let current = entries.first(where: { $0.id == activeSchemaID }) else {
      return entries.map { SchemaMenuSchema(id: $0.id, name: $0.name) }
    }
    let others = entries.filter { $0.id != activeSchemaID }.sorted { lhs, rhs in
      let leftTime = accessTimes[lhs.id] ?? 0
      let rightTime = accessTimes[rhs.id] ?? 0
      if leftTime != rightTime {
        return leftTime > rightTime
      }
      return lhs.order < rhs.order
    }
    var result = [SchemaMenuSchema(id: current.id, name: current.name)]
    result.append(contentsOf: others.map { SchemaMenuSchema(id: $0.id, name: $0.name) })
    return result
  }

  // 只读取开关型（name + 两个 states）的开关；当前三套方案都使用这种形式。
  static func loadSwitches(schemaID: String) -> [SchemaMenuSwitch] {
    let api = rime_get_api_stdbool().pointee
    var config = RimeConfig()
    guard api.schema_open(schemaID, &config) else { return [] }
    defer { _ = api.config_close(&config) }

    var result: [SchemaMenuSwitch] = []
    var iterator = RimeConfigIterator()
    if api.config_begin_list(&iterator, &config, "switches") {
      while api.config_next(&iterator) {
        guard let pathPtr = iterator.path else { continue }
        let path = String(cString: pathPtr)
        guard let namePtr = api.config_get_cstring(&config, "\(path)/name") else { continue }
        let name = String(cString: namePtr)
        let states = stringList(api: api, config: &config, path: "\(path)/states")
        let abbrev = stringList(api: api, config: &config, path: "\(path)/abbrev")
        guard states.count == 2, !states[0].isEmpty, !states[1].isEmpty else { continue }
        var reset: Int32 = -1
        _ = api.config_get_int(&config, "\(path)/reset", &reset)
        let defaultState = (reset >= 0 && Int(reset) < states.count) ? Int(reset) : 0
        result.append(SchemaMenuSwitch(name: name, states: states, abbrev: abbrev, defaultState: defaultState))
      }
      api.config_end(&iterator)
    }
    return result
  }

  private static func stringList(api: RimeApi_stdbool, config: inout RimeConfig, path: String) -> [String] {
    var values: [String] = []
    var iterator = RimeConfigIterator()
    if api.config_begin_list(&iterator, &config, path) {
      while api.config_next(&iterator) {
        guard let itemPath = iterator.path else { continue }
        if let value = api.config_get_cstring(&config, String(cString: itemPath)) {
          values.append(String(cString: value))
        }
      }
      api.config_end(&iterator)
    }
    return values
  }
}

// 每套方案分别保存设置。Rime 的选项是全局布尔值，不能直接满足
// “只修改未激活方案的设置”；这里按方案存状态，方案激活时再应用。
final class SchemaSettingsStore {
  static let shared = SchemaSettingsStore()

  private var values: [String: [String: Int]] = [:]
  private var loaded = false
  private var dirty = false

  private init() {}

  private var settingsURL: URL {
    SquirrelApp.userDir.appendingPathComponent("schema_settings.json")
  }

  func overrideState(schemaID: String, option: String) -> Int? {
    loadIfNeeded()
    return values[schemaID]?[option]
  }

  func overrideStates(schemaID: String) -> [String: Int] {
    loadIfNeeded()
    return values[schemaID] ?? [:]
  }

  func setOverride(schemaID: String, option: String, state: Int) {
    loadIfNeeded()
    let normalized = state == 0 ? 0 : 1
    var options = values[schemaID] ?? [:]
    if options[option] != normalized {
      options[option] = normalized
      values[schemaID] = options
      dirty = true
    }
  }

  func saveIfNeeded() {
    loadIfNeeded()
    guard dirty else { return }
    var schemas: [String: Any] = [:]
    for (schemaID, options) in values {
      schemas[schemaID] = options.mapValues { $0 == 0 ? 0 : 1 }
    }
    let root: [String: Any] = ["version": 1, "schemas": schemas]
    guard JSONSerialization.isValidJSONObject(root),
          let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) else {
      return
    }
    do {
      try FileManager.default.createDirectory(at: SquirrelApp.userDir, withIntermediateDirectories: true)
      try data.write(to: settingsURL, options: .atomic)
      dirty = false
    } catch {
      NSLog("YiMe: failed to save schema settings: %@", error.localizedDescription)
    }
  }

  private func loadIfNeeded() {
    guard !loaded else { return }
    loaded = true
    guard let data = try? Data(contentsOf: settingsURL),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let schemas = root["schemas"] as? [String: Any] else {
      return
    }
    for (schemaID, optionsAny) in schemas {
      guard let options = optionsAny as? [String: Any] else { continue }
      var states: [String: Int] = [:]
      for (option, value) in options {
        if let number = value as? NSNumber {
          states[option] = number.intValue == 0 ? 0 : 1
        }
      }
      if !states.isEmpty {
        values[schemaID] = states
      }
    }
  }
}
