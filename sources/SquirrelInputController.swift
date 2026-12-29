//
//  SquirrelInputController.swift
//  Squirrel
//
//  Created by Leo Liu on 5/7/24.
//

import InputMethodKit

final class SquirrelInputController: IMKInputController {
  private static let keyRollOver = 50
  private static var unknownAppCnt: UInt = 0

  private weak var client: IMKTextInput?
  private let rimeAPI: RimeApi_stdbool = rime_get_api_stdbool().pointee
  private var preedit: String = ""
  private var selRange: NSRange = .empty
  private var caretPos: Int = 0
  private var lastModifiers: NSEvent.ModifierFlags = .init()
  private var session: RimeSessionId = 0
  private var schemaId: String = ""
  private var inlinePreedit = false
  private var inlineCandidate = false
  private var inlineCode = false
  private var skipFirstCandidateActive = false
  private var skipFirstCandidateCount = 0
  // 展开候选框（仅 double_pinyin_flypy / rime_ice）
  private var menuAvailable = false
  private var currentPage = 0
  private var currentPageSize = 0
  private var currentHighlightedIndex = 0
  private var expanded = false
  private var expandedRows = 0
  private var expandedCols = 0
  private var expandedAnchorRow = 0
  private var expandedTopRow = 0
  private var expandedHighlightRow = 0
  private var expandedHighlightCol = 0
  private var expandedTotal = 0
  private var expandedOffset = 0
  // 单行候选栏（未展开）高亮/分页状态；用于左右键/行内光标切换
  private var singleRowHighlighted = 0
  private var singleRowCandidateCount = 0
  private var singleRowPage = 0
  private var singleRowPageSize = 0
  private var singleRowOffset = 0
  // 自绘的两行方案菜单（替代 Rime 内置 switcher）
  private var schemaMenuActive = false
  private var schemaMenuRow = 0
  private var schemaMenuSchemas: [SchemaMenuSchema] = []
  private var schemaMenuSwitches: [SchemaMenuSwitch] = []
  private var schemaMenuHighlightedSchema = 0
  private var schemaMenuHighlightedSetting = 0
  private var schemaMenuActiveSchemaID = ""
  private var schemaMenuSwitchCache: [String: [SchemaMenuSwitch]] = [:]
  private var lastAppliedSchemaOptionsFor = ""
  private var schemaMenuPlaceholderActive = false
  private var schemaMenuPlaceholderCache: [String: Bool] = [:]
  // for chord-typing
  private var chordKeyCodes: [UInt32] = .init(repeating: 0, count: SquirrelInputController.keyRollOver)
  private var chordModifiers: [UInt32] = .init(repeating: 0, count: SquirrelInputController.keyRollOver)
  private var chordKeyCount: Int = 0
  private var chordTimer: Timer?
  private var chordDuration: TimeInterval = 0
  private var currentApp: String = ""

  // swiftlint:disable:next cyclomatic_complexity
  override func handle(_ event: NSEvent!, client sender: Any!) -> Bool {
    guard let event = event else { return false }
    let modifiers = event.modifierFlags
    let changes = lastModifiers.symmetricDifference(modifiers)

    // Return true to indicate the the key input was received and dealt with.
    // Key processing will not continue in that case.  In other words the
    // system will not deliver a key down event to the application.
    // Returning false means the original key down will be passed on to the client.
    var handled = false

    if session == 0 || !rimeAPI.find_session(session) {
      createSession()
      if session == 0 {
        return false
      }
    }

    self.client ?= sender as? IMKTextInput
    if let app = client?.bundleIdentifier(), currentApp != app {
      currentApp = app
      updateAppOptions()
    }

    switch event.type {
    case .flagsChanged:
      if lastModifiers == modifiers {
        handled = true
        break
      }
      // print("[DEBUG] FLAGSCHANGED client: \(sender ?? "nil"), modifiers: \(modifiers)")
      var rimeModifiers: UInt32 = SquirrelKeycode.osxModifiersToRime(modifiers: modifiers)
      // For flags-changed event, keyCode is available since macOS 10.15
      // (#715)
      let rimeKeycode: UInt32 = SquirrelKeycode.osxKeycodeToRime(keycode: event.keyCode, keychar: nil, shift: false, caps: false)

      if changes.contains(.capsLock) {
        // NOTE: rime assumes XK_Caps_Lock to be sent before modifier changes,
        // while NSFlagsChanged event has the flag changed already.
        // so it is necessary to revert kLockMask.
        rimeModifiers ^= kLockMask.rawValue
        _ = processKey(rimeKeycode, modifiers: rimeModifiers)
      }

      // Need to process release before modifier down. Because
      // sometimes release event is delayed to next modifier keydown.
      var buffer = [(keycode: UInt32, modifier: UInt32)]()
      for flag in [NSEvent.ModifierFlags.shift, .control, .option, .command] where changes.contains(flag) {
        if modifiers.contains(flag) { // New modifier
          buffer.append((keycode: rimeKeycode, modifier: rimeModifiers))
        } else { // Release
          buffer.insert((keycode: rimeKeycode, modifier: rimeModifiers | kReleaseMask.rawValue), at: 0)
        }
      }
      for (keycode, modifier) in buffer {
        _ = processKey(keycode, modifiers: modifier)
      }

      lastModifiers = modifiers
      rimeUpdate()

    case .keyDown:
      // ignore Command+X hotkeys.
      if modifiers.contains(.command) {
        break
      }

      let keyCode = event.keyCode
      var keyChars = event.charactersIgnoringModifiers
      let capitalModifiers = modifiers.isSubset(of: [.shift, .capsLock])
      if let code = keyChars?.first,
         (capitalModifiers && !code.isLetter) || (!capitalModifiers && !code.isASCII) {
        keyChars = event.characters
      }
      // print("[DEBUG] KEYDOWN client: \(sender ?? "nil"), modifiers: \(modifiers), keyCode: \(keyCode), keyChars: [\(keyChars ?? "empty")]")

      if schemaMenuActive {
        return handleSchemaMenuKey(keyCode: keyCode, keyChars: keyChars, modifiers: modifiers)
      }
      if isSchemaMenuHotkey(keyCode: keyCode, modifiers: modifiers) {
        openSchemaMenu()
        return true
      }

      // 展开候选框：仅双拼/全拼开启时接管 ↑/↓
      let arrowModifiers = modifiers.isDisjoint(with: [.command, .option, .control])
      if arrowModifiers && (keyCode == 125 || keyCode == 126) {
        let isDown = keyCode == 125
        if expanded {
          moveExpandedSelection(down: isDown)
          rimeUpdate()
          return true
        } else if isDown && canExpandCandidates && beginExpanded() {
          rimeUpdate()
          return true
        }
      }
      // 单行候选栏：←/→ 移候选高亮；最左再左交给 Rime 进入行内（按音节移动光标）；
      // 最右再右展开，并移动到展开后的下一个候选
      if arrowModifiers && (keyCode == 123 || keyCode == 124) && !expanded {
        let isRight = keyCode == 124
        if menuAvailable && singleRowCandidateCount > 0 && caretIsAtEndOfInput() {
          if isRight {
            if singleRowHighlighted < singleRowCandidateCount - 1 {
              _ = highlightSingleRowCandidate(singleRowHighlighted + 1)
              return true
            } else if canExpandCandidates && beginExpanded() {
              // 展开后移动到下一个候选：通常是下一行第一个；
              // 若单行显示数小于网格列数（小鹤音形隐藏首项），则是同行的下一格。
              moveExpandedHorizontal(right: true)
              rimeUpdate()
              return true
            }
          } else if singleRowHighlighted > 0 {
            _ = highlightSingleRowCandidate(singleRowHighlighted - 1)
            return true
          } else {
            // 第 1 个候选再按左：不自己逐字移动光标，交给 Rime 原生左键按音节回退。
            // Rime 的 Selector 会把“非全局第一个候选”上的左键当作选上一个候选，
            // 所以翻页后或小鹤音形隐藏首项时，先把选中索引归零，左键才会落到 Navigator。
            let rawIndex = singleRowPage * singleRowPageSize + currentHighlightedIndex
            if rawIndex != 0 {
              _ = rimeAPI.highlight_candidate(session, 0)
            }
            // 不 return，继续走 processKey，由 Rime 原生处理左键
          }
        }
      }
      // 展开候选框：←/→ 按整张候选列表顺序前后移动；行末接到下一行首，行首接到上一行末
      if arrowModifiers && (keyCode == 123 || keyCode == 124) && expanded {
        moveExpandedHorizontal(right: keyCode == 124)
        rimeUpdate()
        return true
      }

      // 展开候选框：数字键 1..cols 选高亮行对应列
      if expanded, let char = keyChars?.first, let ascii = char.asciiValue, (49...57).contains(ascii) {
        let digit = Int(ascii) - 48
        if digit >= 1 && digit <= expandedCols {
          _ = selectExpandedColumn(digit)
          return true
        }
      }

      // translate osx keyevents to rime keyevents
      if let char = keyChars?.first {
        if skipFirstCandidateActive, let ascii = char.asciiValue, (49...57).contains(ascii) {
          // 隐藏首项后候选重新从 1 编号：数字键选中显示的第 n 项（原始索引 n）
          let digit = Int(ascii) - 48
          if digit >= 1 && digit <= skipFirstCandidateCount {
            handled = selectCandidate(digit)
          } else {
            handled = true
          }
          rimeUpdate()
        } else {
          let rimeKeycode = SquirrelKeycode.osxKeycodeToRime(keycode: keyCode, keychar: char,
                                                             shift: modifiers.contains(.shift),
                                                             caps: modifiers.contains(.capsLock))
          if rimeKeycode != 0 {
            let rimeModifiers = SquirrelKeycode.osxModifiersToRime(modifiers: modifiers)
            handled = processKey(rimeKeycode, modifiers: rimeModifiers)
            if expanded {
              resetExpanded()
            }
            rimeUpdate()
          }
        }
      }

    default:
      break
    }

    return handled
  }

  func selectCandidate(_ index: Int) -> Bool {
    let success: Bool
    if expanded {
      resetExpanded()
      success = rimeAPI.select_candidate(session, index)
    } else {
      success = rimeAPI.select_candidate_on_current_page(session, index)
    }
    if success {
      rimeUpdate()
    }
    return success
  }

  // DSH/Electron 等宿主会把方向键再翻译成 moveLeft:/moveRight: 等 AppKit responder command。
  // 菜单打开时这些命令也必须被吃掉，否则菜单高亮移动的同时宿主光标/选区也会移动。
  override func didCommand(by aSelector: Selector!, client sender: Any!) -> Bool {
    if schemaMenuActive {
      return true
    }
    return super.didCommand(by: aSelector, client: sender)
  }

  // swiftlint:disable:next identifier_name
  func page(up: Bool) -> Bool {
    if expanded {
      resetExpanded()
    }
    var handled = false
    handled = rimeAPI.change_page(session, up)
    if handled {
      rimeUpdate()
    }
    return handled
  }

  // 沿用上游对 forward 的命名：forward == true 时把输入串光标左移一格，false 右移一格。
  func moveCaret(forward: Bool) -> Bool {
    let currentCaretPos = rimeAPI.get_caret_pos(session)
    guard let input = rimeAPI.get_input(session) else { return false }
    if forward {
      if currentCaretPos <= 0 {
        return false
      }
      rimeAPI.set_caret_pos(session, currentCaretPos - 1)
    } else {
      let inputStr = String(cString: input)
      if currentCaretPos >= inputStr.utf8.count {
        return false
      }
      rimeAPI.set_caret_pos(session, currentCaretPos + 1)
    }
    rimeUpdate()
    return true
  }

  func schemaMenuClick(_ index: Int) {
    guard schemaMenuActive else { return }
    let row1Count = schemaMenuSchemas.count
    if index < row1Count {
      selectSchemaMenuSchema(index)
    } else if schemaMenuRow == 0 {
      if !schemaMenuSwitches.isEmpty {
        schemaMenuRow = 1
        schemaMenuHighlightedSetting = 0
        renderSchemaMenu()
      }
    } else {
      let settingIndex = index - row1Count
      if schemaMenuSwitches.indices.contains(settingIndex) {
        schemaMenuHighlightedSetting = settingIndex
        toggleSchemaMenuSetting()
      }
    }
  }

  override func recognizedEvents(_ sender: Any!) -> Int {
    // print("[DEBUG] recognizedEvents:")
    return Int(NSEvent.EventTypeMask.Element(arrayLiteral: .keyDown, .flagsChanged).rawValue)
  }

  override func activateServer(_ sender: Any!) {
    self.client ?= sender as? IMKTextInput
    // print("[DEBUG] activateServer:")
    var keyboardLayout = NSApp.squirrelAppDelegate.config?.getString("keyboard_layout") ?? ""
    if keyboardLayout == "last" || keyboardLayout == "" {
      keyboardLayout = ""
    } else if keyboardLayout == "default" {
      keyboardLayout = "com.apple.keylayout.ABC"
    } else if !keyboardLayout.hasPrefix("com.apple.keylayout.") {
      keyboardLayout = "com.apple.keylayout.\(keyboardLayout)"
    }
    if keyboardLayout != "" {
      client?.overrideKeyboard(withKeyboardNamed: keyboardLayout)
    }
    preedit = ""
  }

  override init!(server: IMKServer!, delegate: Any!, client: Any!) {
    self.client = client as? IMKTextInput
    // print("[DEBUG] initWithServer: \(server ?? .init()) delegate: \(delegate ?? "nil") client:\(client ?? "nil")")
    super.init(server: server, delegate: delegate, client: client)
    createSession()
  }

  override func deactivateServer(_ sender: Any!) {
    // print("[DEBUG] deactivateServer: \(sender ?? "nil")")
    hidePalettes()
    commitComposition(sender)
    client = nil
  }

  override func hidePalettes() {
    resetSchemaMenuState()
    skipFirstCandidateActive = false
    skipFirstCandidateCount = 0
    resetExpanded()
    menuAvailable = false
    NSApp.squirrelAppDelegate.panel?.hide()
    super.hidePalettes()
  }

  /*!
   @method
   @abstract   Called when a user action was taken that ends an input session.
   Typically triggered by the user selecting a new input method
   or keyboard layout.
   @discussion When this method is called your controller should send the
   current input buffer to the client via a call to
   insertText:replacementRange:.  Additionally, this is the time
   to clean up if that is necessary.
   */
  override func commitComposition(_ sender: Any!) {
    self.client ?= sender as? IMKTextInput
    // print("[DEBUG] commitComposition: \(sender ?? "nil")")
    //  commit raw input
    if session != 0 {
      if let input = rimeAPI.get_input(session) {
        commit(string: String(cString: input))
        rimeAPI.clear_composition(session)
      }
    }
  }

  override func menu() -> NSMenu! {
    let deploy = NSMenuItem(title: NSLocalizedString("Deploy", comment: "Menu item"), action: #selector(deploy), keyEquivalent: "`")
    deploy.target = self
    deploy.keyEquivalentModifierMask = [.control, .option]
    let updateLexicon = NSMenuItem(title: NSLocalizedString("Update Lexicon...", comment: "Menu item"), action: #selector(updateLexicon), keyEquivalent: "")
    updateLexicon.target = self
    let sync = NSMenuItem(title: NSLocalizedString("Sync user data", comment: "Menu item"), action: #selector(syncUserData), keyEquivalent: "")
    sync.target = self
    let logDir = NSMenuItem(title: NSLocalizedString("Logs...", comment: "Menu item"), action: #selector(openLogFolder), keyEquivalent: "")
    logDir.target = self
    let setting = NSMenuItem(title: NSLocalizedString("Settings...", comment: "Menu item"), action: #selector(openRimeFolder), keyEquivalent: "")
    setting.target = self
    let wiki = NSMenuItem(title: NSLocalizedString("Rime Wiki...", comment: "Menu item"), action: #selector(openWiki), keyEquivalent: "")
    wiki.target = self

    let menu = NSMenu()
    menu.addItem(deploy)
    menu.addItem(updateLexicon)
    menu.addItem(sync)
    menu.addItem(logDir)
    menu.addItem(setting)
    menu.addItem(wiki)

    return menu
  }

  @objc func deploy() {
    NSApp.squirrelAppDelegate.deploy()
  }

  @objc func updateLexicon() {
    NSApp.squirrelAppDelegate.updateLexicon()
  }

  @objc func syncUserData() {
    NSApp.squirrelAppDelegate.syncUserData()
  }

  @objc func openLogFolder() {
    NSApp.squirrelAppDelegate.openLogFolder()
  }

  @objc func openRimeFolder() {
    NSApp.squirrelAppDelegate.openRimeFolder()
  }

  @objc func openWiki() {
    NSApp.squirrelAppDelegate.openWiki()
  }

  deinit {
    destroySession()
  }
}

private extension SquirrelInputController {

  func resetExpanded() {
    expanded = false
    expandedRows = 0
    expandedCols = 0
    expandedAnchorRow = 0
    expandedTopRow = 0
    expandedHighlightRow = 0
    expandedHighlightCol = 0
    expandedTotal = 0
    expandedOffset = 0
    singleRowHighlighted = 0
    singleRowCandidateCount = 0
    singleRowPage = 0
    singleRowPageSize = 0
    singleRowOffset = 0
  }

  var canExpandCandidates: Bool {
    guard schemaId == "double_pinyin_flypy" || schemaId == "rime_ice" || schemaId == "flypy" else { return false }
    guard let panel = NSApp.squirrelAppDelegate.panel else { return false }
    return panel.expandCandidateRows > 0 && panel.linear && !panel.vertical && menuAvailable && currentPageSize > 0
  }

  func collectAllCandidates() -> [(text: String, comment: String)] {
    var result: [(text: String, comment: String)] = []
    var iterator = RimeCandidateListIterator()
    if rimeAPI.candidate_list_begin(session, &iterator) {
      while rimeAPI.candidate_list_next(&iterator) {
        let text = iterator.candidate.text.map { String(cString: $0) } ?? ""
        let comment = iterator.candidate.comment.map { String(cString: $0) } ?? ""
        result.append((text, comment))
      }
      rimeAPI.candidate_list_end(&iterator)
    }
    return result
  }

  func expandedTotalRows() -> Int {
    guard expandedCols > 0 else { return 0 }
    return (expandedTotal + expandedCols - 1) / expandedCols
  }

  func expandedVisibleRows() -> Int {
    guard expandedCols > 0 else { return 0 }
    return max(0, min(expandedRows, expandedTotalRows() - expandedTopRow))
  }

  func clampExpandedHighlight() {
    guard expandedCols > 0, expandedTotal > 0 else { return }
    let rows = expandedVisibleRows()
    guard rows > 0 else { return }
    expandedHighlightRow = min(max(0, expandedHighlightRow), rows - 1)
    let rowStart = (expandedTopRow + expandedHighlightRow) * expandedCols
    let remaining = expandedTotal - rowStart
    if remaining > 0 {
      expandedHighlightCol = min(max(0, expandedHighlightCol), min(expandedCols, remaining) - 1)
    }
  }

  func syncExpandedHighlight() {
    guard expanded else { return }
    let displayIndex = (expandedTopRow + expandedHighlightRow) * expandedCols + expandedHighlightCol
    let index = displayIndex + expandedOffset
    if displayIndex >= 0 && displayIndex < expandedTotal {
      _ = rimeAPI.highlight_candidate(session, index)
    }
  }

  func beginExpanded() -> Bool {
    guard canExpandCandidates, currentPageSize > 0 else { return false }
    let all = collectAllCandidates()
    guard !all.isEmpty else { return false }
    // flypy「字」模式在第一页隐藏首候选（inline 已显示首候选交给用户）
    let skipFirst = schemaId == "flypy"
      && (NSApp.squirrelAppDelegate.panel?.skipFirstCandidate ?? false)
      && !inlineCode
      && currentPage == 0
    let offset = skipFirst ? 1 : 0
    let displayTotal = all.count - offset
    guard displayTotal > 0 else { return false }
    expandedRows = max(1, NSApp.squirrelAppDelegate.panel?.expandCandidateRows ?? 0)
    expandedCols = currentPageSize
    expandedAnchorRow = currentPage
    expandedTopRow = currentPage
    expandedHighlightRow = 0
    expandedHighlightCol = max(0, currentHighlightedIndex - offset)
    expandedOffset = offset
    expanded = true
    // 预先读取总数用于滚动边界；候选列表来自 librime 全局候选表
    expandedTotal = displayTotal
    clampExpandedHighlight()
    return true
  }

  func moveExpandedSelection(down: Bool) {
    guard expanded else { return }
    let totalRows = expandedTotalRows()
    let visibleRows = expandedVisibleRows()
    if down {
      if expandedHighlightRow < visibleRows - 1 {
        expandedHighlightRow += 1
        clampExpandedHighlight()
        syncExpandedHighlight()
      } else if expandedTopRow + expandedRows < totalRows {
        expandedTopRow += 1
        expandedHighlightRow = expandedRows - 1
        clampExpandedHighlight()
        syncExpandedHighlight()
      }
    } else {
      if expandedHighlightRow > 0 {
        expandedHighlightRow -= 1
        clampExpandedHighlight()
        syncExpandedHighlight()
      } else if expandedTopRow > expandedAnchorRow {
        expandedTopRow -= 1
        expandedHighlightRow = 0
        clampExpandedHighlight()
        syncExpandedHighlight()
      } else {
        resetExpanded()
      }
    }
  }

  func expandedRowLastCol(_ absoluteRow: Int) -> Int {
    guard expandedCols > 0 else { return 0 }
    let remaining = expandedTotal - absoluteRow * expandedCols
    guard remaining > 0 else { return 0 }
    return min(expandedCols, remaining) - 1
  }

  func moveExpandedHorizontal(right: Bool) {
    guard expanded, expandedCols > 0, expandedTotal > 0 else { return }
    let absRow = expandedTopRow + expandedHighlightRow
    let colsInRow = expandedRowLastCol(absRow) + 1
    guard colsInRow > 0 else { return }
    if right {
      if expandedHighlightCol < colsInRow - 1 {
        expandedHighlightCol += 1
        syncExpandedHighlight()
        return
      }
      // 当前行最后一个候选：移到下一行第一个（若还有候选）
      guard expandedTotal > (absRow + 1) * expandedCols else { return }
      if expandedHighlightRow + 1 < expandedVisibleRows() {
        expandedHighlightRow += 1
      } else if expandedTopRow + expandedRows < expandedTotalRows() {
        expandedTopRow += 1
        expandedHighlightRow = expandedRows - 1
      } else {
        return
      }
      expandedHighlightCol = 0
      clampExpandedHighlight()
      syncExpandedHighlight()
    } else {
      if expandedHighlightCol > 0 {
        expandedHighlightCol -= 1
        syncExpandedHighlight()
        return
      }
      // 当前行第一个候选：移到上一行最后一个（上一行尚未显示时向上滚一行）
      if expandedHighlightRow > 0 {
        expandedHighlightRow -= 1
      } else if expandedTopRow > expandedAnchorRow {
        expandedTopRow -= 1
        expandedHighlightRow = 0
      } else {
        // 已经在第一行第一个候选：再按左折叠回单行（与顶行按 ↑ 一致）
        resetExpanded()
        return
      }
      expandedHighlightCol = expandedRowLastCol(expandedTopRow + expandedHighlightRow)
      clampExpandedHighlight()
      syncExpandedHighlight()
    }
  }

  func caretIsAtEndOfInput() -> Bool {
    let inputLen = rimeAPI.get_input(session).map { String(cString: $0).utf8.count } ?? 0
    return rimeAPI.get_caret_pos(session) >= inputLen
  }

  func highlightSingleRowCandidate(_ displayIndex: Int) -> Bool {
    guard singleRowCandidateCount > 0, singleRowPageSize > 0,
          displayIndex >= 0, displayIndex < singleRowCandidateCount else { return false }
    let globalIndex = singleRowPage * singleRowPageSize + displayIndex + singleRowOffset
    _ = rimeAPI.highlight_candidate(session, globalIndex)
    rimeUpdate()
    return true
  }

  func selectExpandedColumn(_ digit: Int) -> Bool {
    let displayIndex = (expandedTopRow + expandedHighlightRow) * expandedCols + (digit - 1)
    guard digit >= 1, digit <= expandedCols, displayIndex >= 0, displayIndex < expandedTotal else {
      return true
    }
    let index = displayIndex + expandedOffset
    resetExpanded()
    let success = rimeAPI.select_candidate(session, index)
    if success {
      rimeUpdate()
    }
    return true
  }

  func onChordTimer(_: Timer) {
    // chord release triggered by timer
    var processedKeys = false
    if chordKeyCount > 0 && session != 0 {
      // simulate key-ups
      for i in 0..<chordKeyCount {
        let handled = rimeAPI.process_key(session, Int32(chordKeyCodes[i]), Int32(chordModifiers[i] | kReleaseMask.rawValue))
        if handled {
          processedKeys = true
        }
      }
    }
    clearChord()
    if processedKeys {
      rimeUpdate()
    }
  }

  func updateChord(keycode: UInt32, modifiers: UInt32) {
    // print("[DEBUG] update chord: {\(chordKeyCodes)} << \(keycode)")
    for i in 0..<chordKeyCount where chordKeyCodes[i] == keycode {
      return
    }
    if chordKeyCount >= Self.keyRollOver {
      // you are cheating. only one human typist (fingers <= 10) is supported.
      return
    }
    chordKeyCodes[chordKeyCount] = keycode
    chordModifiers[chordKeyCount] = modifiers
    chordKeyCount += 1
    // reset timer
    if let timer = chordTimer, timer.isValid {
      timer.invalidate()
    }
    chordDuration = 0.1
    if let duration = NSApp.squirrelAppDelegate.config?.getDouble("chord_duration"), duration > 0 {
      chordDuration = duration
    }
    chordTimer = Timer.scheduledTimer(withTimeInterval: chordDuration, repeats: false, block: onChordTimer)
  }

  func clearChord() {
    chordKeyCount = 0
    if let timer = chordTimer {
      if timer.isValid {
        timer.invalidate()
      }
      chordTimer = nil
    }
  }

  func createSession() {
    let app = client?.bundleIdentifier() ?? {
      SquirrelInputController.unknownAppCnt &+= 1
      return "UnknownApp\(SquirrelInputController.unknownAppCnt)"
    }()
    print("createSession: \(app)")
    currentApp = app
    session = rimeAPI.create_session()
    schemaId = ""
    lastAppliedSchemaOptionsFor = ""
    resetSchemaMenuState()
    resetExpanded()
    menuAvailable = false

    if session != 0 {
      updateAppOptions()
    }
  }

  func updateAppOptions() {
    if currentApp == "" {
      return
    }
    if let appOptions = NSApp.squirrelAppDelegate.config?.getAppOptions(currentApp) {
      for (key, value) in appOptions {
        print("set app option: \(key) = \(value)")
        rimeAPI.set_option(session, key, value)
      }
    }
  }

  func destroySession() {
    // print("[DEBUG] destroySession:")
    if session != 0 {
      _ = rimeAPI.destroy_session(session)
      session = 0
    }
    clearChord()
  }

  func processKey(_ rimeKeycode: UInt32, modifiers rimeModifiers: UInt32) -> Bool {
    // TODO add special key event preprocessing here

    // with linear candidate list, arrow keys may behave differently.
    if let panel = NSApp.squirrelAppDelegate.panel {
      if panel.linear != rimeAPI.get_option(session, "_linear") {
        rimeAPI.set_option(session, "_linear", panel.linear)
      }
      // with vertical text, arrow keys may behave differently.
      if panel.vertical != rimeAPI.get_option(session, "_vertical") {
        rimeAPI.set_option(session, "_vertical", panel.vertical)
      }
    }

    let handled = rimeAPI.process_key(session, Int32(rimeKeycode), Int32(rimeModifiers))
    // print("[DEBUG] rime_keycode: \(rimeKeycode), rime_modifiers: \(rimeModifiers), handled = \(handled)")

    // TODO add special key event postprocessing here

    if !handled {
      let isVimBackInCommandMode = rimeKeycode == XK_Escape || ((rimeModifiers & kControlMask.rawValue != 0) && (rimeKeycode == XK_c || rimeKeycode == XK_C || rimeKeycode == XK_bracketleft))
      if isVimBackInCommandMode && rimeAPI.get_option(session, "vim_mode") &&
          !rimeAPI.get_option(session, "ascii_mode") {
        rimeAPI.set_option(session, "ascii_mode", true)
        // print("[DEBUG] turned Chinese mode off in vim-like editor's command mode")
      }
    } else {
      let isChordingKey = switch Int32(rimeKeycode) {
      case XK_space...XK_asciitilde, XK_Control_L, XK_Control_R, XK_Alt_L, XK_Alt_R, XK_Shift_L, XK_Shift_R:
        true
      default:
        false
      }
      if isChordingKey && rimeAPI.get_option(session, "_chord_typing") {
        updateChord(keycode: rimeKeycode, modifiers: rimeModifiers)
      } else if (rimeModifiers & kReleaseMask.rawValue) == 0 {
        // non-chording key pressed
        clearChord()
      }
    }

    return handled
  }

  func rimeConsumeCommittedText() {
    var commitText = RimeCommit.rimeStructInit()
    if rimeAPI.get_commit(session, &commitText) {
      if let text = commitText.text {
        commit(string: String(cString: text))
      }
      _ = rimeAPI.free_commit(&commitText)
    }
  }

  // swiftlint:disable:next cyclomatic_complexity
  func rimeUpdate() {
    // print("[DEBUG] rimeUpdate")
    if schemaMenuActive {
      renderSchemaMenu()
      return
    }
    rimeConsumeCommittedText()

    if NSApp.squirrelAppDelegate.styleNeedsReload {
      schemaId = ""
      NSApp.squirrelAppDelegate.styleNeedsReload = false
    }

    var status = RimeStatus_stdbool.rimeStructInit()
    if rimeAPI.get_status(session, &status) {
      // enable schema specific ui style
      // swiftlint:disable:next identifier_name
      if let schema_id = status.schema_id, schemaId == "" || schemaId != String(cString: schema_id) {
        if expanded {
          resetExpanded()
        }
        schemaId = String(cString: schema_id)
        if lastAppliedSchemaOptionsFor != schemaId {
          lastAppliedSchemaOptionsFor = schemaId
          applyStoredSchemaOptions(for: schemaId)
        }
        NSApp.squirrelAppDelegate.loadSettings(for: schemaId)
      }
      _ = rimeAPI.free_status(&status)
    }

    // 每次刷新都按当前选项计算：「字/码」是 Rime 方案菜单里的 switch（flypy 专有）
    // flypy 使用 ` 补全码/万能键时：即使处于「字」模式也临时按「码」模式处理
    // （编码行内、不隐藏首候选、候选窗正常）
    let rawInput = rimeAPI.get_input(session).map { String(cString: $0) } ?? ""
    let auxCodeMode = schemaId == "flypy" && rawInput.contains("`")
    inlineCode = schemaId == "flypy" && (rimeAPI.get_option(session, "inline_code") || auxCodeMode)
    if let panel = NSApp.squirrelAppDelegate.panel {
      inlinePreedit = ((panel.inlinePreedit || inlineCode) && !rimeAPI.get_option(session, "no_inline")) || rimeAPI.get_option(session, "inline")
      inlineCandidate = panel.inlineCandidate && !inlineCode && !rimeAPI.get_option(session, "no_inline")
      // if not inline, embed soft cursor in preedit string
      // 注意：librime 的 set_option 会重置当前候选高亮；值没变化时不要重复设置，
      // 否则每次 rimeUpdate（尤其是左右移高亮后的刷新）都会把高亮打回第一个候选。
      let wantSoftCursor = !inlinePreedit
      if rimeAPI.get_option(session, "soft_cursor") != wantSoftCursor {
        rimeAPI.set_option(session, "soft_cursor", wantSoftCursor)
      }
    }

    var ctx = RimeContext_stdbool.rimeStructInit()
    if rimeAPI.get_context(session, &ctx) {
      menuAvailable = ctx.menu.num_candidates > 0
      currentPage = Int(ctx.menu.page_no)
      currentPageSize = Int(ctx.menu.page_size)
      currentHighlightedIndex = Int(ctx.menu.highlighted_candidate_index)
      if !menuAvailable && expanded {
        resetExpanded()
      }
      // update preedit text
      let preedit = ctx.composition.preedit.map({ String(cString: $0) }) ?? ""

      let start = String.Index(preedit.utf8.index(preedit.utf8.startIndex, offsetBy: Int(ctx.composition.sel_start)), within: preedit) ?? preedit.startIndex
      let end = String.Index(preedit.utf8.index(preedit.utf8.startIndex, offsetBy: Int(ctx.composition.sel_end)), within: preedit) ?? preedit.startIndex
      let caretPos = String.Index(preedit.utf8.index(preedit.utf8.startIndex, offsetBy: Int(ctx.composition.cursor_pos)), within: preedit) ?? preedit.startIndex

      if inlineCandidate {
        var candidatePreview = ctx.commit_text_preview.map { String(cString: $0) } ?? ""
        let endOfCandidatePreview = candidatePreview.endIndex
        if inlinePreedit {
          // 左移光標後的情形：
          // preedit:             ^已選某些字[xiang zuo yi dong]|guangbiao$
          // commit_text_preview: ^已選某些字向左移動$
          // candidate_preview:   ^已選某些字[向左移動]|guangbiao$
          // 繼續翻頁至指定更短字詞的情形：
          // preedit:             ^已選某些字[xiang zuo]yidong|guangbiao$
          // commit_text_preview: ^已選某些字向左yidong$
          // candidate_preview:   ^已選某些字[向左]yidong|guangbiao$
          // 光標移至當前段落最左端的情形：
          // preedit:             ^已選某些字|[xiang zuo yi dong guang biao]$
          // commit_text_preview: ^已選某些字向左移動光標$
          // candidate_preview:   ^已選某些字|[向左移動光標]$
          // 討論：
          // preedit 與 commit_text_preview 中“已選某些字”部分一致
          // 因此，選中範圍即正在翻譯的碼段“向左移動”中，兩者的 start 值一致
          // 光標位置的範圍是 start ..= endOfCandidatePreview
          if caretPos >= end && caretPos < preedit.endIndex {
            // 從 preedit 截取光標後未翻譯的編碼“guangbiao”
            candidatePreview += preedit[caretPos...]
          }
        } else {
          // 翻頁至指定更短字詞的情形：
          // preedit:             ^已選某些字[xiang zuo]yidong|guangbiao$
          // commit_text_preview: ^已選某些字向左yidongguangbiao$
          // candidate_preview:   ^已選某些字[向左???]|$
          // 光標移至當前段落最左端，繼續翻頁至指定更短字詞的情形：
          // preedit:             ^已選某些字|[xiang zuo]yidongguangbiao$
          // commit_text_preview: ^已選某些字向左yidongguangbiao$
          // candidate_preview:   ^已選某些字|[向左]???$
          // FIXME: add librime APIs to support preview candidate without remaining code.
        }
        // preedit can contain additional prompt text before start:
        // ^(prompt)[selection]$
        let start = min(start, candidatePreview.endIndex)
        // caret can be either before or after the selected range.
        let caretPos = caretPos <= start ? caretPos : endOfCandidatePreview
        show(preedit: candidatePreview,
             selRange: NSRange(location: start.utf16Offset(in: candidatePreview),
                               length: candidatePreview.utf16.distance(from: start, to: candidatePreview.endIndex)),
             caretPos: caretPos.utf16Offset(in: candidatePreview))
      } else {
        if inlinePreedit {
          show(preedit: preedit, selRange: NSRange(location: start.utf16Offset(in: preedit), length: preedit.utf16.distance(from: start, to: end)), caretPos: caretPos.utf16Offset(in: preedit))
        } else {
          // TRICKY: display a non-empty string to prevent iTerm2 from echoing
          // each character in preedit. note this is a full-shape space U+3000;
          // using half shape characters like "..." will result in an unstable
          // baseline when composing Chinese characters.
          show(preedit: preedit.isEmpty ? "" : "　", selRange: NSRange(location: 0, length: 0), caretPos: 0)
        }
      }

      // update candidates
      let numCandidates = Int(ctx.menu.num_candidates)
      var candidates = [String]()
      var comments = [String]()
      for i in 0..<numCandidates {
        let candidate = ctx.menu.candidates[i]
        candidates.append(candidate.text.map { String(cString: $0) } ?? "")
        comments.append(candidate.comment.map { String(cString: $0) } ?? "")
      }
      var labels = [String]()
      // swiftlint:disable identifier_name
      if let select_keys = ctx.menu.select_keys {
        labels = String(cString: select_keys).map { String($0) }
      } else if let select_labels = ctx.select_labels {
        let pageSize = Int(ctx.menu.page_size)
        for i in 0..<pageSize {
          labels.append(select_labels[i].map { String(cString: $0) } ?? "")
        }
      }
      // swiftlint:enable identifier_name
      let page = Int(ctx.menu.page_no)
      let lastPage = ctx.menu.is_last_page

      var highlighted = Int(ctx.menu.highlighted_candidate_index)
      var candidateOffset = 0
      let skip = schemaId == "flypy"
        && (NSApp.squirrelAppDelegate.panel?.skipFirstCandidate ?? false)
        && !inlineCode
        && page == 0
        && !candidates.isEmpty
      if skip {
        candidates.removeFirst()
        comments.removeFirst()
        // 隐藏首项后重新从 1 编号
        labels = candidates.indices.map { "\($0 + 1)" }
        // 0 表示高亮了被隐藏的首项 → 显示第一项；-1 保持无高亮
        highlighted = highlighted > 0 ? highlighted - 1 : highlighted
        candidateOffset = 1
      }
      skipFirstCandidateActive = skip
      skipFirstCandidateCount = candidates.count
      singleRowCandidateCount = candidates.count
      singleRowHighlighted = candidates.isEmpty ? 0 : min(max(0, highlighted), candidates.count - 1)
      singleRowPage = page
      singleRowPageSize = currentPageSize
      singleRowOffset = candidateOffset

      let selRange = NSRange(location: start.utf16Offset(in: preedit), length: preedit.utf16.distance(from: start, to: end))
      var showedExpanded = false
      if expanded {
        let all = collectAllCandidates()
        if all.isEmpty || all.count <= expandedOffset {
          resetExpanded()
        } else {
          let displayAll = Array(all.dropFirst(expandedOffset))
          expandedTotal = displayAll.count
          let totalRows = expandedTotalRows()
          expandedAnchorRow = min(expandedAnchorRow, max(0, totalRows - 1))
          let maxTop = max(expandedAnchorRow, totalRows - expandedRows)
          expandedTopRow = min(max(expandedAnchorRow, expandedTopRow), maxTop)
          clampExpandedHighlight()
          let startIndex = expandedTopRow * expandedCols
          let available = max(0, expandedTotal - startIndex)
          let visibleCount = min(expandedRows * expandedCols, available)
          if visibleCount > 0 {
            var gridCandidates = [String]()
            var gridComments = [String]()
            var gridLabels = [String]()
            gridCandidates.reserveCapacity(visibleCount)
            gridComments.reserveCapacity(visibleCount)
            gridLabels.reserveCapacity(visibleCount)
            for i in 0..<visibleCount {
              let item = displayAll[startIndex + i]
              gridCandidates.append(item.text)
              gridComments.append(item.comment)
              let row = i / expandedCols
              let col = i % expandedCols
              gridLabels.append(row == expandedHighlightRow ? "\(col + 1)" : "  ")
            }
            let localIndex = expandedHighlightRow * expandedCols + expandedHighlightCol
            showPanel(preedit: inlinePreedit ? "" : preedit, selRange: selRange, caretPos: caretPos.utf16Offset(in: preedit),
                      candidates: gridCandidates, comments: gridComments, labels: gridLabels, highlighted: localIndex,
                      page: 0, lastPage: true, candidateOffset: startIndex + expandedOffset,
                      gridCols: expandedCols, gridHighlightRow: expandedHighlightRow)
            showedExpanded = true
          }
        }
      }
      if !showedExpanded {
        showPanel(preedit: inlinePreedit ? "" : preedit, selRange: selRange, caretPos: caretPos.utf16Offset(in: preedit),
                  candidates: candidates, comments: comments, labels: labels, highlighted: highlighted,
                  page: page, lastPage: lastPage, candidateOffset: candidateOffset)
      }
      _ = rimeAPI.free_context(&ctx)
    } else {
      menuAvailable = false
      resetExpanded()
      hidePalettes()
    }
  }

  func commit(string: String) {
    guard let client = client else { return }
    // print("[DEBUG] commitString: \(string)")
    client.insertText(string, replacementRange: .empty)
    preedit = ""
    hidePalettes()
  }

  func show(preedit: String, selRange: NSRange, caretPos: Int) {
    guard let client = client else { return }
    // print("[DEBUG] showPreeditString: '\(preedit)'")
    if self.preedit == preedit && self.caretPos == caretPos && self.selRange == selRange {
      return
    }

    self.preedit = preedit
    self.caretPos = caretPos
    self.selRange = selRange

    // print("[DEBUG] selRange.location = \(selRange.location), selRange.length = \(selRange.length); caretPos = \(caretPos)")
    let start = selRange.location
    let attrString = NSMutableAttributedString(string: preedit)
    if start > 0 {
      let attrs = mark(forStyle: kTSMHiliteConvertedText, at: NSRange(location: 0, length: start))! as! [NSAttributedString.Key: Any]
      attrString.setAttributes(attrs, range: NSRange(location: 0, length: start))
    }
    let remainingRange = NSRange(location: start, length: preedit.utf16.count - start)
    let attrs = mark(forStyle: kTSMHiliteSelectedRawText, at: remainingRange)! as! [NSAttributedString.Key: Any]
    attrString.setAttributes(attrs, range: remainingRange)
    client.setMarkedText(attrString, selectionRange: NSRange(location: caretPos, length: 0), replacementRange: .empty)
  }

  // swiftlint:disable:next function_parameter_count
  func showPanel(preedit: String, selRange: NSRange, caretPos: Int, candidates: [String], comments: [String], labels: [String], highlighted: Int, page: Int, lastPage: Bool, candidateOffset: Int, gridCols: Int = 0, gridHighlightRow: Int = 0) {
    // print("[DEBUG] showPanelWithPreedit:...:")
    guard let client = client else { return }
    var inputPos = NSRect()
    client.attributes(forCharacterIndex: 0, lineHeightRectangle: &inputPos)
    if let panel = NSApp.squirrelAppDelegate.panel {
      panel.position = inputPos
      panel.inputController = self
      panel.update(preedit: preedit, selRange: selRange, caretPos: caretPos, candidates: candidates, comments: comments, labels: labels,
                   highlighted: highlighted, page: page, lastPage: lastPage, update: true, candidateOffset: candidateOffset,
                   gridCols: gridCols, gridHighlightRow: gridHighlightRow)
    }
  }
}

private extension SquirrelInputController {
  // Ctrl+`（含 Ctrl+Shift+`）与 F4，保持 Rime switcher 原有的三组快捷键。
  func isSchemaMenuHotkey(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) -> Bool {
    if keyCode == 50, modifiers.contains(.control), modifiers.isDisjoint(with: [.command, .option]) {
      return true
    }
    return keyCode == 118 && modifiers.isDisjoint(with: [.command, .control, .option, .shift])
  }

  // swiftlint:disable:next cyclomatic_complexity
  func handleSchemaMenuKey(keyCode: UInt16, keyChars: String?, modifiers: NSEvent.ModifierFlags) -> Bool {
    if isSchemaMenuHotkey(keyCode: keyCode, modifiers: modifiers) {
      closeSchemaMenu()
      return true
    }
    switch keyCode {
    case 126: // ↑ 回到输入法行
      if schemaMenuRow == 1 {
        schemaMenuRow = 0
        renderSchemaMenu()
      }
      return true
    case 125: // ↓ 进入设置行并展开
      if schemaMenuRow == 0, !schemaMenuSwitches.isEmpty {
        schemaMenuRow = 1
        schemaMenuHighlightedSetting = 0
        renderSchemaMenu()
      }
      return true
    case 123: // ←
      moveSchemaMenuHorizontal(by: -1)
      return true
    case 124: // →
      moveSchemaMenuHorizontal(by: 1)
      return true
    case 53: // Esc
      closeSchemaMenu()
      return true
    case 36, 76: // Return / Enter
      activateSchemaMenuItem()
      return true
    case 49: // Space
      activateSchemaMenuItem()
      return true
    default:
      break
    }
    if let first = keyChars?.first, let ascii = first.asciiValue, (49...57).contains(ascii) {
      let item = Int(ascii) - 49
      if schemaMenuRow == 0 {
        if item < schemaMenuSchemas.count {
          selectSchemaMenuSchema(item)
        }
      } else if item < schemaMenuSwitches.count {
        schemaMenuHighlightedSetting = item
        toggleSchemaMenuSetting()
      }
    }
    return true
  }

  func openSchemaMenu() {
    guard session != 0, client != nil else { return }
    let hadInput = rimeAPI.get_input(session).map { !String(cString: $0).isEmpty } ?? false
    if hadInput {
      rimeAPI.clear_composition(session)
    }
    clearPreeditForSchemaMenu(hadInput: hadInput)
    resetExpanded()
    menuAvailable = false
    skipFirstCandidateActive = false
    skipFirstCandidateCount = 0

    let activeID = currentSchemaIdentifier()
    let schemas = SchemaMenuConfigReader.loadSchemas(activeSchemaID: activeID)
    guard !schemas.isEmpty else { return }

    schemaMenuSchemas = schemas
    schemaMenuActiveSchemaID = activeID.isEmpty ? schemas[0].id : activeID
    schemaMenuHighlightedSchema = 0
    schemaMenuHighlightedSetting = 0
    schemaMenuRow = 0
    schemaMenuSwitchCache = [:]
    applyStoredSchemaOptions(for: schemaMenuActiveSchemaID)
    // 保证首次打开菜单（尚未发生过普通 rimeUpdate）时也使用用户主题。
    if NSApp.squirrelAppDelegate.config == nil {
      NSApp.squirrelAppDelegate.loadSettings()
    }
    NSApp.squirrelAppDelegate.loadSettings(for: schemaMenuActiveSchemaID)
    schemaMenuActive = true
    if schemaMenuNeedsPlaceholder() {
      showSchemaMenuPlaceholder()
    }
    loadSchemaMenuSwitches()
    renderSchemaMenu()
  }

  func closeSchemaMenu() {
    guard schemaMenuActive else { return }
    schemaMenuActive = false
    resetSchemaMenuState()
    hidePalettes()
  }

  func clearPreeditForSchemaMenu(hadInput: Bool) {
    guard hadInput || !preedit.isEmpty else { return }
    preedit = ""
    caretPos = 0
    selRange = NSRange(location: 0, length: 0)
    client?.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: .empty)
  }

  // 仅对 Electron/Chromium 类宿主（DSH、Edge 等）使用标记文本占位；
  // 原生应用（Messages、Safari、TextEdit）不需要，放占位会触发一次无意义的输入事件。
  func schemaMenuNeedsPlaceholder() -> Bool {
    guard let bundleID = client?.bundleIdentifier() else { return false }
    if let cached = schemaMenuPlaceholderCache[bundleID] {
      return cached
    }
    var needs = false
    if let app = NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bundleID }),
       let frameworksURL = app.bundleURL?.appendingPathComponent("Contents/Frameworks"),
       let names = try? FileManager.default.contentsOfDirectory(atPath: frameworksURL.path) {
      needs = names.contains { name in
        name.contains("Electron") || name.contains("Chrome") || name.contains("Edge") || name.contains("Chromium")
      }
    }
    schemaMenuPlaceholderCache[bundleID] = needs
    return needs
  }

  // Electron/Chromium（如 DSH、Edge）只在真正处于 IME 组合状态时才完整拦截按键；
  // 菜单打开期间放一个零宽标记文本，避免方向键同时移动宿主光标，同时保持不可见。
  func showSchemaMenuPlaceholder() {
    guard let client = client else { return }
    let placeholder = "\u{200B}"
    let range = NSRange(location: 0, length: placeholder.utf16.count)
    let attributed = NSMutableAttributedString(string: placeholder)
    if let attrs = mark(forStyle: kTSMHiliteSelectedRawText, at: range) as? [NSAttributedString.Key: Any] {
      attributed.setAttributes(attrs, range: range)
    }
    client.setMarkedText(attributed, selectionRange: NSRange(location: range.length, length: 0), replacementRange: .empty)
    preedit = placeholder
    selRange = range
    caretPos = range.length
    schemaMenuPlaceholderActive = true
  }

  func clearSchemaMenuPlaceholder() {
    guard schemaMenuPlaceholderActive else { return }
    schemaMenuPlaceholderActive = false
    preedit = ""
    caretPos = 0
    selRange = NSRange(location: 0, length: 0)
    client?.setMarkedText("", selectionRange: NSRange(location: 0, length: 0), replacementRange: .empty)
  }

  func resetSchemaMenuState() {
    clearSchemaMenuPlaceholder()
    schemaMenuActive = false
    schemaMenuRow = 0
    schemaMenuSchemas = []
    schemaMenuSwitches = []
    schemaMenuHighlightedSchema = 0
    schemaMenuHighlightedSetting = 0
    schemaMenuActiveSchemaID = ""
    schemaMenuSwitchCache = [:]
  }

  func currentSchemaIdentifier() -> String {
    var status = RimeStatus_stdbool.rimeStructInit()
    if rimeAPI.get_status(session, &status) {
      defer { _ = rimeAPI.free_status(&status) }
      if let id = status.schema_id {
        return String(cString: id)
      }
    }
    return schemaId
  }

  func loadSchemaMenuSwitches() {
    guard schemaMenuSchemas.indices.contains(schemaMenuHighlightedSchema) else {
      schemaMenuSwitches = []
      return
    }
    let schemaID = schemaMenuSchemas[schemaMenuHighlightedSchema].id
    if let cached = schemaMenuSwitchCache[schemaID] {
      schemaMenuSwitches = cached
    } else {
      let switches = SchemaMenuConfigReader.loadSwitches(schemaID: schemaID)
      schemaMenuSwitchCache[schemaID] = switches
      schemaMenuSwitches = switches
    }
    schemaMenuHighlightedSetting = min(max(0, schemaMenuHighlightedSetting), max(0, schemaMenuSwitches.count - 1))
  }

  func currentState(of sw: SchemaMenuSwitch, schemaID: String) -> Int {
    if schemaID == schemaMenuActiveSchemaID {
      return rimeAPI.get_option(session, sw.name) ? 1 : 0
    }
    if let stored = SchemaSettingsStore.shared.overrideState(schemaID: schemaID, option: sw.name) {
      return stored == 0 ? 0 : 1
    }
    return sw.defaultState
  }

  func applyStoredSchemaOptions(for schemaID: String) {
    guard session != 0 else { return }
    let overrides = SchemaSettingsStore.shared.overrideStates(schemaID: schemaID)
    guard !overrides.isEmpty else { return }
    for (option, state) in overrides {
      let desired = state != 0
      if rimeAPI.get_option(session, option) != desired {
        rimeAPI.set_option(session, option, desired)
      }
    }
  }

  func moveSchemaMenuHorizontal(by delta: Int) {
    if schemaMenuRow == 0 {
      let next = schemaMenuHighlightedSchema + delta
      guard schemaMenuSchemas.indices.contains(next) else { return }
      schemaMenuHighlightedSchema = next
      schemaMenuHighlightedSetting = 0
      loadSchemaMenuSwitches()
      renderSchemaMenu()
    } else {
      let next = schemaMenuHighlightedSetting + delta
      guard schemaMenuSwitches.indices.contains(next) else { return }
      schemaMenuHighlightedSetting = next
      renderSchemaMenu()
    }
  }

  func activateSchemaMenuItem() {
    if schemaMenuRow == 0 {
      selectSchemaMenuSchema(schemaMenuHighlightedSchema)
    } else if schemaMenuSwitches.indices.contains(schemaMenuHighlightedSetting) {
      toggleSchemaMenuSetting()
    }
  }

  func toggleSchemaMenuSetting() {
    guard schemaMenuRow == 1,
          schemaMenuSchemas.indices.contains(schemaMenuHighlightedSchema),
          schemaMenuSwitches.indices.contains(schemaMenuHighlightedSetting) else { return }
    let schemaID = schemaMenuSchemas[schemaMenuHighlightedSchema].id
    let sw = schemaMenuSwitches[schemaMenuHighlightedSetting]
    let next = currentState(of: sw, schemaID: schemaID) == 0 ? 1 : 0
    if schemaID == schemaMenuActiveSchemaID {
      rimeAPI.set_option(session, sw.name, next != 0)
    }
    SchemaSettingsStore.shared.setOverride(schemaID: schemaID, option: sw.name, state: next)
    SchemaSettingsStore.shared.saveIfNeeded()
    renderSchemaMenu()
  }

  func selectSchemaMenuSchema(_ index: Int) {
    guard schemaMenuSchemas.indices.contains(index) else { return }
    let targetID = schemaMenuSchemas[index].id
    let activeID = schemaMenuActiveSchemaID
    schemaMenuActive = false
    resetSchemaMenuState()
    if targetID != activeID {
      _ = rimeAPI.select_schema(session, targetID)
    }
    SchemaSettingsStore.shared.saveIfNeeded()
    rimeUpdate()
  }

  func renderSchemaMenu() {
    guard schemaMenuActive, schemaMenuSchemas.indices.contains(schemaMenuHighlightedSchema) else { return }
    let schema = schemaMenuSchemas[schemaMenuHighlightedSchema]
    var candidates: [String] = []
    var comments: [String] = []
    var labels: [String] = []
    for (index, item) in schemaMenuSchemas.enumerated() {
      candidates.append(item.name)
      comments.append("")
      if schemaMenuRow == 0 {
        labels.append("\(index + 1)")
      } else {
        labels.append(index == schemaMenuHighlightedSchema ? "▾" : "  ")
      }
    }
    let row1Count = candidates.count
    if schemaMenuRow == 0 {
      let summary = schemaMenuSwitches.map { sw in
        sw.label(for: currentState(of: sw, schemaID: schema.id), abbreviated: true)
      }.joined(separator: " / ")
      candidates.append(summary.isEmpty ? "—" : summary)
      comments.append("")
      labels.append("  ")
    } else {
      for (index, sw) in schemaMenuSwitches.enumerated() {
        let state = currentState(of: sw, schemaID: schema.id)
        let next = state == 0 ? 1 : 0
        let nextLabel = sw.label(for: next, abbreviated: false)
        candidates.append(sw.label(for: state, abbreviated: false))
        comments.append(nextLabel.isEmpty ? "" : "→ \(nextLabel)")
        labels.append("\(index + 1)")
      }
    }
    let total = candidates.count
    let lineBreaks: Set<Int> = total > row1Count ? [row1Count - 1] : []
    let highlighted = schemaMenuRow == 0 ? schemaMenuHighlightedSchema : row1Count + schemaMenuHighlightedSetting
    showSchemaMenuPanel(candidates: candidates, comments: comments, labels: labels,
                        highlighted: min(max(0, highlighted), max(0, total - 1)),
                        lineBreaks: lineBreaks)
  }

  func showSchemaMenuPanel(candidates: [String], comments: [String], labels: [String], highlighted: Int, lineBreaks: Set<Int>) {
    guard let client = client else { return }
    var inputPos = NSRect()
    client.attributes(forCharacterIndex: 0, lineHeightRectangle: &inputPos)
    if let panel = NSApp.squirrelAppDelegate.panel {
      panel.position = inputPos
      panel.inputController = self
      panel.update(preedit: "", selRange: NSRange(location: 0, length: 0), caretPos: 0, candidates: candidates, comments: comments, labels: labels,
                   highlighted: highlighted, page: 0, lastPage: true, update: true, candidateOffset: 0,
                   lineBreaks: lineBreaks, schemaMenuMode: true)
    }
  }
}
