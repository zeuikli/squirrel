//
//  GeneralSettingsView.swift
//  Squirrel
//
//  General (appearance / behavior) tab of the Preferences window (SPEC §15).
//  Edits accumulate locally and are written + deployed on Apply — deploy is a
//  full Rime redeploy, so it is deliberately single-shot (SPEC §15.6).
//

import SwiftUI

struct GeneralSettingsView: View {
  @ObservedObject var model: SquirrelSettingsModel

  var body: some View {
    Form {
      Section(NSLocalizedString("Appearance", comment: "Settings")) {
        Picker(NSLocalizedString("Color scheme", comment: "Settings"), selection: $model.colorScheme) {
          ForEach(model.colorSchemes, id: \.self) { Text($0).tag($0) }
        }
        TextField(NSLocalizedString("Font", comment: "Settings"), text: $model.fontFace,
                  prompt: Text(NSLocalizedString("System default", comment: "Settings")))
        Stepper(value: $model.fontPoint, in: 10...48) {
          Text(String(format: NSLocalizedString("Font size: %d", comment: "Settings"), model.fontPoint))
        }
        Picker(NSLocalizedString("Candidate layout", comment: "Settings"), selection: $model.candidateListLayout) {
          Text(NSLocalizedString("Stacked", comment: "Settings")).tag("stacked")
          Text(NSLocalizedString("Linear", comment: "Settings")).tag("linear")
        }
        Picker(NSLocalizedString("Text orientation", comment: "Settings"), selection: $model.textOrientation) {
          Text(NSLocalizedString("Horizontal", comment: "Settings")).tag("horizontal")
          Text(NSLocalizedString("Vertical", comment: "Settings")).tag("vertical")
        }
        Stepper(value: $model.labelFontPoint, in: 8...32) {
          Text(String(format: NSLocalizedString("Label font size: %d", comment: "Settings"), model.labelFontPoint))
        }
        Stepper(value: $model.commentFontPoint, in: 8...32) {
          Text(String(format: NSLocalizedString("Comment font size: %d", comment: "Settings"), model.commentFontPoint))
        }
        Toggle(NSLocalizedString("Show paging arrows", comment: "Settings"), isOn: $model.showPaging)
        Toggle(NSLocalizedString("Inline candidate (show first candidate in the text field)", comment: "Settings"),
               isOn: $model.inlineCandidate)
      }

      Section(NSLocalizedString("English hints", comment: "Settings")) {
        Toggle(NSLocalizedString("Suggest English words while typing", comment: "Settings"), isOn: $model.enHintEnabled)
        Stepper(value: $model.enHintMinLength, in: 2...6) {
          Text(String(format: NSLocalizedString("Start hinting after %d letters", comment: "Settings"), model.enHintMinLength))
        }
        .disabled(!model.enHintEnabled)
        Stepper(value: $model.enHintMaxCandidates, in: 1...5) {
          Text(String(format: NSLocalizedString("Show up to %d hints", comment: "Settings"), model.enHintMaxCandidates))
        }
        .disabled(!model.enHintEnabled)
        Text(NSLocalizedString("2-letter abbreviations such as PR or UI are only left alone when the threshold is 3 or more.", comment: "Settings"))
          .font(.footnote)
          .foregroundColor(.secondary)
      }

      Section(NSLocalizedString("Input schema (洋蔥注音)", comment: "Settings")) {
        Picker(NSLocalizedString("Schema", comment: "Settings"), selection: $model.defaultSchema) {
          ForEach(SquirrelSettingsModel.bundledSchemas) { Text($0.name).tag($0.id) }
        }
        Picker(NSLocalizedString("Default mode", comment: "Settings"), selection: $model.defaultAsciiMode) {
          Text(NSLocalizedString("中文", comment: "Settings")).tag(false)
          Text(NSLocalizedString("英文", comment: "Settings")).tag(true)
        }
        Picker(NSLocalizedString("Default shape", comment: "Settings"), selection: $model.defaultFullShape) {
          Text(NSLocalizedString("半形", comment: "Settings")).tag(false)
          Text(NSLocalizedString("全形", comment: "Settings")).tag(true)
        }
        Stepper(value: $model.onionPageSize, in: 1...10) {
          Text(String(format: NSLocalizedString("Onion candidates per page: %d", comment: "Settings"), model.onionPageSize))
        }
        Stepper(value: $model.terraPageSize, in: 1...10) {
          Text(String(format: NSLocalizedString("地球拼音 candidates per page: %d", comment: "Settings"), model.terraPageSize))
        }
        Toggle(NSLocalizedString("Number keys pick candidates while browsing", comment: "Settings"), isOn: $model.numberKeySelect)
        Text(NSLocalizedString("Press ↓ or turn the page first, then a number key picks that candidate on the page. While typing, number keys remain Zhuyin symbols and tones.", comment: "Settings"))
          .font(.footnote)
          .foregroundColor(.secondary)
        Toggle(NSLocalizedString("Onion select labels (⒈𝚀𝚈 ⒉𝙰𝙷 …)", comment: "Settings"), isOn: $model.onionSelectLabels)
        if model.onionSelectLabels && model.onionPageSize != 8 {
          Text(NSLocalizedString("⚠︎ Onion labels define 8 entries — set candidates per page to 8 to avoid display bugs.", comment: "Settings"))
            .font(.footnote)
            .foregroundColor(.orange)
        }
        Text(NSLocalizedString("Changing the schema takes effect on Apply (redeploy). You can also switch on the fly from Rime's schema menu (Ctrl+`).", comment: "Settings"))
          .font(.footnote)
          .foregroundColor(.secondary)
      }

      Section(NSLocalizedString("Behavior", comment: "Settings")) {
        Toggle(NSLocalizedString("Inline preedit", comment: "Settings"), isOn: $model.inlinePreedit)
        Picker(NSLocalizedString("Show notifications", comment: "Settings"), selection: $model.showNotifications) {
          Text(NSLocalizedString("Never", comment: "Settings")).tag("never")
          Text(NSLocalizedString("When appropriate", comment: "Settings")).tag("appropriate")
          Text(NSLocalizedString("Always", comment: "Settings")).tag("always")
        }
        Toggle(NSLocalizedString("Show menu bar icon", comment: "Settings"), isOn: $model.showStatusIcon)
      }

      Section(NSLocalizedString("Sync", comment: "Settings")) {
        Toggle(NSLocalizedString("iCloud sync (user dictionary & settings backup)", comment: "Settings"),
               isOn: $model.iCloudSyncEnabled)
          .onChange(of: model.iCloudSyncEnabled) { on in model.setICloudSync(on) }
        HStack {
          Button(NSLocalizedString("Sync now", comment: "Settings")) { model.syncNow() }
          Text(model.syncStatusText).foregroundColor(.secondary)
        }
        Text(NSLocalizedString("Syncs Rime user data via iCloud Drive (RimeSync folder). Enable this on every Mac that should share the dictionary.", comment: "Settings"))
          .font(.footnote)
          .foregroundColor(.secondary)
      }

      Section {
        HStack {
          Button(NSLocalizedString("Apply (redeploy)", comment: "Settings")) { model.apply() }
            .disabled(model.applying)
          Button(NSLocalizedString("Reload current values", comment: "Settings")) { model.loadEffectiveValues() }
          Button(NSLocalizedString("Open Rime folder…", comment: "Settings")) { model.openRimeFolder() }
          Text(model.statusText).foregroundColor(.secondary)
        }
        Text(NSLocalizedString("Settings are saved as a managed block in ~/Library/Rime/squirrel.custom.yaml — hand-written patches outside the block are preserved.", comment: "Settings"))
          .font(.footnote)
          .foregroundColor(.secondary)
      }
    }
    .formStyle(.grouped)
    .frame(minWidth: 480, minHeight: 420)
  }
}
