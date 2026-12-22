//
//  SquirrelSettingsModel.swift
//  Squirrel
//
//  Backing model for the General settings tab (SPEC §15). Reads effective
//  values from the compiled Rime config (SquirrelConfig), writes them back as
//  a managed patch block in ~/Library/Rime/{squirrel,default}.custom.yaml via
//  RimeCustomPatcher, then triggers a redeploy.
//

import AppKit
import Combine

@MainActor
final class SquirrelSettingsModel: ObservableObject {
  // squirrel.custom.yaml keys
  @Published var colorScheme: String = "native"
  @Published var fontFace: String = ""
  @Published var fontPoint: Int = 21
  @Published var candidateListLayout: String = "stacked"   // stacked | linear
  @Published var textOrientation: String = "horizontal"    // horizontal | vertical
  @Published var inlinePreedit: Bool = true
  @Published var showNotifications: String = "appropriate" // never | appropriate | always
  @Published var showStatusIcon: Bool = true
  @Published var commentFontPoint: Int = 13
  @Published var labelFontPoint: Int = 13
  @Published var showPaging: Bool = true
  @Published var inlineCandidate: Bool = false
  // English prefix hints (en_prefix_hint.lua reads en_hint/* from the schema patch)
  @Published var enHintEnabled: Bool = true
  @Published var enHintMinLength: Int = 3
  @Published var enHintMaxCandidates: Int = 3
  // Onion schema patch keys (bopomo_onionplus + _space, SPEC §15.7)
  @Published var defaultAsciiMode: Bool = false      // switches/@0/reset: false=中文 true=英文
  @Published var defaultFullShape: Bool = false      // switches/@1/reset: false=半形 true=全形
  @Published var onionPageSize: Int = 6              // 洋蔥系列 menu/page_size (effective in-schema)
  @Published var terraPageSize: Int = 5              // 地球拼音 menu/page_size (inherits Rime default 5)
  @Published var onionSelectLabels: Bool = true      // menu/alternative_select_labels keep/remove
  // 注音的數字鍵是聲母／韻母／聲調，所以只在翻頁或移動游標挑字時（when: paging）改當選字鍵。
  @Published var numberKeySelect: Bool = false
  // Default/active schema picker (SPEC §22): writes default.custom.yaml.
  @Published var defaultSchema: String = "bopomo_onion"

  /// A bundled schema option for the picker. A proper Identifiable type —
  /// SwiftUI ForEach over a tuple array silently fails to render.
  struct SchemaOption: Identifiable {
    let id: String
    let name: String
  }

  /// Schemas bundled by this distro (id → display name). Fixed list — avoids
  /// reading each schema.yaml at runtime just for its name.
  static let allKnownSchemas: [SchemaOption] = [
    SchemaOption(id: "bopomo_onion", name: "洋蔥注音"),
    SchemaOption(id: "terra_pinyin_onion", name: "地球拼音（洋蔥）"),
    SchemaOption(id: "bopomo_onionplus", name: "洋蔥注音 plus"),
    SchemaOption(id: "bopomo_onionplus_space", name: "洋蔥注音 plus（空格選字）"),
    SchemaOption(id: "bo_mixin1", name: "洋蔥注音 mix-in 1〔拉日 ˇ ˋ 韓〕"),
    SchemaOption(id: "bo_mixin2", name: "洋蔥注音 mix-in 2〔小大平片韓〕"),
    SchemaOption(id: "bo_mixin3", name: "洋蔥注音 mix-in 3〔' [ ] →拉日韓〕"),
    SchemaOption(id: "bo_mixin4", name: "洋蔥注音 mix-in 4〔全 ˊ ˇ ˋ ˙〕"),
    SchemaOption(id: "terra_pinyin", name: "地球拼音")
  ]

  /// Only schemas this build actually ships (a schema_list naming a missing
  /// schema leaves Rime with nothing to type with). Checked in the app bundle
  /// and the user dir.
  static func schemaExists(_ id: String) -> Bool {
    let name = "\(id).schema.yaml"
    let dirs = [Bundle.main.sharedSupportPath.map { URL(fileURLWithPath: $0) }, SquirrelApp.userDir]
    return dirs.contains { dir in
      dir.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent(name).path) } ?? false
    }
  }

  static let bundledSchemas: [SchemaOption] = {
    let present = allKnownSchemas.filter { schemaExists($0.id) }
    return present.isEmpty ? allKnownSchemas : present
  }()

  @Published var colorSchemes: [String] = []
  @Published var applying = false
  @Published var statusText = ""
  // iCloud sync via Rime's native sync_dir (SPEC §18)
  @Published var iCloudSyncEnabled = false
  @Published var syncStatusText = ""

  /// Schemas receiving the schema-level managed patch (default mode/shape,
  /// page_size, select labels). All six share element_bopomo:/menu and the
  /// same switch order, so the patch applies uniformly — including the mix-in
  /// schemas, so their select labels toggle off exactly like plus (SPEC §22.5).
  private let onionSchemas = ["bopomo_onion", "bopomo_onionplus", "bopomo_onionplus_space",
                              "bo_mixin1", "bo_mixin2", "bo_mixin3", "bo_mixin4"]
    .filter { SquirrelSettingsModel.schemaExists($0) }

  private var userDir: URL { SquirrelApp.userDir }
  private var squirrelCustomURL: URL { userDir.appendingPathComponent("squirrel.custom.yaml") }
  private var defaultCustomURL: URL { userDir.appendingPathComponent("default.custom.yaml") }
  private var installationYamlURL: URL { userDir.appendingPathComponent("installation.yaml") }
  private func schemaCustomURL(_ schemaID: String) -> URL {
    userDir.appendingPathComponent("\(schemaID).custom.yaml")
  }

  private static let cloudDocsURL = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
  static let iCloudSyncURL = cloudDocsURL.appendingPathComponent("RimeSync")

  init() {
    loadEffectiveValues()
    loadSyncState()
  }

  /// Read current effective values from the compiled config.
  func loadEffectiveValues() {
    let config = NSApp.squirrelAppDelegate.config
    colorSchemes = (config?.getMapKeys("preset_color_schemes") ?? []).sorted()
    if let v = config?.getString("style/color_scheme") { colorScheme = v }
    if let v = config?.getString("style/font_face") { fontFace = v }
    if let v = config?.getDouble("style/font_point") { fontPoint = Int(v) }
    if let v = config?.getString("style/candidate_list_layout") { candidateListLayout = v }
    if let v = config?.getString("style/text_orientation") { textOrientation = v }
    if let v = config?.getBool("style/inline_preedit") { inlinePreedit = v }
    if let v = config?.getString("show_notifications_when") { showNotifications = v }
    if let v = config?.getBool("status_icon/show") { showStatusIcon = v }
    if let v = config?.getDouble("style/comment_font_point") { commentFontPoint = Int(v) }
    if let v = config?.getDouble("style/label_font_point") { labelFontPoint = Int(v) }
    if let v = config?.getBool("style/show_paging") { showPaging = v }
    if let v = config?.getBool("style/inline_candidate") { inlineCandidate = v }
    // Schema-level values live in the compiled schema config, which isn't
    // reachable through the base config — read the managed block instead.
    if let first = onionSchemas.first,
       let content = try? String(contentsOf: schemaCustomURL(first), encoding: .utf8) {
      let managed = RimeCustomPatcher.managedSettings(in: content)
      if let v = managed["switches/@0/reset"] { defaultAsciiMode = v == "1" }
      if let v = managed["switches/@1/reset"] { defaultFullShape = v == "1" }
      if let v = managed["menu/page_size"], let n = Int(v) { onionPageSize = n }
      if managed["menu/alternative_select_labels"] != nil { onionSelectLabels = false }
      numberKeySelect = managed[Self.numberKeyPatchKey(0)] != nil
      if let v = managed["en_hint/enabled"] { enHintEnabled = v == "true" }
      if let v = managed["en_hint/min_length"], let n = Int(v) { enHintMinLength = n }
      if let v = managed["en_hint/max_candidates"], let n = Int(v) { enHintMaxCandidates = n }
    }
    // 地球拼音的 page_size 存在自己的 custom.yaml，獨立於洋蔥系列。
    if let content = try? String(contentsOf: schemaCustomURL("terra_pinyin"), encoding: .utf8) {
      let managed = RimeCustomPatcher.managedSettings(in: content)
      if let v = managed["menu/page_size"], let n = Int(v) { terraPageSize = n }
    }
    defaultSchema = readDefaultSchema() ?? Self.bundledSchemas[0].id
  }

  /// First `- schema: <id>` entry in the user's default.custom.yaml (the
  /// current default schema), or nil if the file/entry is absent.
  private func readDefaultSchema() -> String? {
    guard let content = try? String(contentsOf: defaultCustomURL, encoding: .utf8) else { return nil }
    for line in content.components(separatedBy: "\n") {
      let trimmed = line.trimmingCharacters(in: .whitespaces)
      if trimmed.hasPrefix("- schema:") {
        let id = trimmed.dropFirst("- schema:".count).trimmingCharacters(in: .whitespaces)
        return id.isEmpty ? nil : id
      }
    }
    return nil
  }

  private static func numberKeyPatchKey(_ index: Int) -> String {
    "key_binder/bindings/@before \(index)"
  }

  /// Write both custom files and redeploy. Single-shot (Apply button).
  func apply() {
    guard !applying else { return }
    applying = true
    statusText = NSLocalizedString("Applying… (redeploying Rime)", comment: "Settings")

    let squirrelSettings: [String: Any] = [
      "style/color_scheme": colorScheme,
      "style/font_face": fontFace,
      "style/font_point": fontPoint,
      "style/candidate_list_layout": candidateListLayout,
      "style/text_orientation": textOrientation,
      "style/inline_preedit": inlinePreedit,
      "show_notifications_when": showNotifications,
      "status_icon/show": showStatusIcon,
      "style/comment_font_point": commentFontPoint,
      "style/label_font_point": labelFontPoint,
      "style/show_paging": showPaging,
      "style/inline_candidate": inlineCandidate
    ]
    // Schema-level patch: switch defaults + candidate menu (SPEC §15.7).
    // page_size goes here (not default.custom.yaml) — the schema's own menu
    // (included from element_bopomo) would shadow a default.yaml value.
    var schemaSettings: [String: Any] = [
      "switches/@0/reset": defaultAsciiMode ? 1 : 0,
      "switches/@1/reset": defaultFullShape ? 1 : 0,
      "menu/page_size": onionPageSize,
      "en_hint/enabled": enHintEnabled,
      "en_hint/min_length": enHintMinLength,
      "en_hint/max_candidates": enHintMaxCandidates
    ]
    if !onionSelectLabels {
      // YAML null deletes the node → falls back to plain numeric labels.
      schemaSettings["menu/alternative_select_labels"] = NSNull()
    }
    if numberKeySelect {
      // 每個綁定用獨立的 key：使用者手寫區已有 "key_binder/bindings/+"，同名會互相覆蓋。
      // 只綁到每頁候選數，超出範圍的數字鍵照常輸入注音。
      for (index, digit) in "1234567890".prefix(onionPageSize).enumerated() {
        schemaSettings[Self.numberKeyPatchKey(index)] = RimeCustomPatcher.RawYAML(
          text: "{ when: paging, accept: \"\(digit)\", send: \"Control+\(digit)\" }")
      }
    }

    do {
      try writePatch(url: squirrelCustomURL, settings: squirrelSettings, template: nil)
      for schema in onionSchemas {
        try writePatch(url: schemaCustomURL(schema), settings: schemaSettings, template: nil)
      }
      // 地球拼音：獨立的 page_size，不套洋蔥專屬的 switches / select_labels。
      for terra in ["terra_pinyin", "terra_pinyin_onion"] where Self.schemaExists(terra) {
        try writePatch(url: schemaCustomURL(terra),
                       settings: ["menu/page_size": terraPageSize], template: nil)
      }
      try writeSchemaList()
    } catch {
      applying = false
      statusText = error.localizedDescription
      return
    }

    NSApp.squirrelAppDelegate.deploy()
    // Deploy runs synchronously enough for config reload; refresh shortly after.
    Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: 1_500_000_000)
      guard let self = self else { return }
      self.loadEffectiveValues()
      self.applying = false
      self.statusText = NSLocalizedString("Applied ✓", comment: "Settings")
    }
  }

  /// Put the selected schema first in default.custom.yaml's schema_list,
  /// keeping every other line (hand-written patches such as ascii_composer /
  /// save_options) intact. Only runs when the user's choice differs from the
  /// current default, so a plain Apply never touches this file.
  private func writeSchemaList() throws {
    guard Self.schemaExists(defaultSchema) else { return }
    let current = readDefaultSchema()
    if current == defaultSchema || (current == nil && defaultSchema == Self.bundledSchemas.first?.id) { return }
    let ids = [defaultSchema] + Self.bundledSchemas.map(\.id).filter { $0 != defaultSchema }
    let existing = (try? String(contentsOf: defaultCustomURL, encoding: .utf8)) ?? "patch:\n"
    var lines = existing.components(separatedBy: "\n")
    // Drop an old schema_list block (the key line plus its deeper-indented items).
    if let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("schema_list:") }) {
      var end = start + 1
      while end < lines.count, lines[end].hasPrefix("    ") || lines[end].trimmingCharacters(in: .whitespaces).isEmpty {
        end += 1
      }
      lines.removeSubrange(start..<end)
    }
    var block = ["  schema_list:"]
    block += ids.map { "    - schema: \($0)" }
    if let patch = lines.firstIndex(where: { $0.hasPrefix("patch:") }) {
      lines.insert(contentsOf: block, at: patch + 1)
    } else {
      lines += ["patch:"] + block
    }
    try (lines.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n")
      .write(to: defaultCustomURL, atomically: true, encoding: .utf8)
  }

  private func writePatch(url: URL, settings: [String: Any], template: String?) throws {
    let current = try? String(contentsOf: url, encoding: .utf8)
    let updated = RimeCustomPatcher.updating(content: current, settings: settings, template: template)
    try updated.write(to: url, atomically: true, encoding: .utf8)
  }

  /// Open the Rime folder (the classic way — kept available from the UI too).
  func openRimeFolder() {
    NSWorkspace.shared.open(userDir)
  }

  // MARK: - iCloud sync (SPEC §18)

  /// Reflect whether installation.yaml currently points sync_dir at iCloud.
  func loadSyncState() {
    let content = (try? String(contentsOf: installationYamlURL, encoding: .utf8)) ?? ""
    iCloudSyncEnabled = content
      .components(separatedBy: "\n")
      .contains { $0.hasPrefix("sync_dir:") }
  }

  /// Toggle handler. Rewrites installation.yaml; takes effect on the next
  /// sync (sync_user_data re-runs installation_update first) — no redeploy.
  func setICloudSync(_ on: Bool) {
    if on {
      guard FileManager.default.fileExists(atPath: Self.cloudDocsURL.path) else {
        iCloudSyncEnabled = false
        syncStatusText = NSLocalizedString("iCloud Drive is not available on this Mac", comment: "Settings")
        return
      }
      try? FileManager.default.createDirectory(at: Self.iCloudSyncURL, withIntermediateDirectories: true)
    }
    do {
      try writeSyncDir(on ? Self.iCloudSyncURL.path : nil)
      syncStatusText = on
        ? NSLocalizedString("iCloud sync enabled", comment: "Settings")
        : NSLocalizedString("iCloud sync disabled (local sync folder)", comment: "Settings")
    } catch {
      syncStatusText = error.localizedDescription
      loadSyncState()
    }
  }

  func syncNow() {
    NSApp.squirrelAppDelegate.syncUserData()
    syncStatusText = NSLocalizedString("Sync started — running in background", comment: "Settings")
  }

  /// Line-level edit of installation.yaml: drop any sync_dir line, append the
  /// new one (quoted — the iCloud path contains spaces). Other keys
  /// (installation_id…) are left untouched; librime preserves sync_dir when
  /// it rewrites the file (deployment_tasks.cc InstallationUpdate).
  private func writeSyncDir(_ path: String?) throws {
    var lines = ((try? String(contentsOf: installationYamlURL, encoding: .utf8)) ?? "")
      .components(separatedBy: "\n")
      .filter { !$0.hasPrefix("sync_dir:") }
    while lines.last?.isEmpty == true { lines.removeLast() }
    if let path = path {
      lines.append("sync_dir: \"\(path)\"")
    }
    try (lines.joined(separator: "\n") + "\n")
      .write(to: installationYamlURL, atomically: true, encoding: .utf8)
  }
}
