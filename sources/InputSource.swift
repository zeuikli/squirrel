//
//  InputSource.swift
//  Squirrel
//
//  Created by Leo Liu on 5/10/24.
//

import Foundation
import InputMethodKit

final class SquirrelInstaller {
  enum InputMode: String, CaseIterable {
    // This distribution ships Taiwan-Traditional schemas (洋蔥注音) — the
    // Hant variant is the one users actually enable (SPEC §21).
    static let primary = Self.hant
    case hans = "im.rime.inputmethod.Squirrel.Hans"
    case hant = "im.rime.inputmethod.Squirrel.Hant"
  }
  // Every TIS record, INCLUDING duplicates that share an input source ID.
  // Repeated installs (a still-mounted DMG volume, Trash backups, stale app
  // bundles) register multiple bundles that each expose the same source ID;
  // the collapsed `inputSources` dict below keeps only one per ID, so
  // disable() iterates this full list instead — otherwise the menu keeps
  // showing residual 鼠鬚管 entries (a subset never gets disabled).
  private lazy var allInputSources: [TISInputSource] = {
    TISCreateInputSourceList(nil, true).takeRetainedValue() as! [TISInputSource]
  }()
  // One representative record per source ID (last wins). Used by
  // enable()/select()/enabledModes(): those must act on a single clean
  // record — enabling every duplicate would re-surface the residue disable()
  // just cleared.
  private lazy var inputSources: [String: TISInputSource] = {
    var inputSources = [String: TISInputSource]()
    for inputSource in allInputSources {
      guard let sourceID = sourceID(of: inputSource) else { continue }
      inputSources[sourceID] = inputSource
    }
    return inputSources
  }()

  private func sourceID(of inputSource: TISInputSource) -> String? {
    let sourceIDRef = TISGetInputSourceProperty(inputSource, kTISPropertyInputSourceID)
    return unsafeBitCast(sourceIDRef, to: CFString?.self) as String?
  }

  func enabledModes() -> [InputMode] {
    var enabledModes = Set<InputMode>()
    for (mode, inputSource) in getInputSource(modes: InputMode.allCases) {
      if let enabled = getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled), enabled {
        enabledModes.insert(mode)
      }
      if enabledModes.count == InputMode.allCases.count {
        break
      }
    }
    return Array(enabledModes)
  }

  func register() {
    let enabledInputModes = enabledModes()
    if !enabledInputModes.isEmpty {
      print("User already registered Squirrel method(s): \(enabledInputModes.map { $0.rawValue })")
      return
    }
    TISRegisterInputSource(SquirrelApp.appDir as CFURL)
    print("Registered input source from \(SquirrelApp.appDir)")
  }

  func enable(modes: [InputMode] = []) {
    let enabledInputModes = enabledModes()
    if !enabledInputModes.isEmpty && modes.isEmpty {
      print("User already enabled Squirrel method(s): \(enabledInputModes.map { $0.rawValue })")
      // Preserve manually enabled input modes.
      return
    }
    let modesToEnable = modes.isEmpty ? [.primary] : modes
    // 第三方輸入法要啟用「父項」，系統才會把它寫進啟用清單（Hant 預設啟用、隨父項加入）；
    // 只要求啟用模式時，使用者按了「允許」也可能沒有寫入（靈犀注音 0c 的實測紀錄）。
    if let bundleID = Bundle.main.bundleIdentifier, let parent = inputSources[bundleID] {
      let error = TISEnableInputSource(parent)
      print("Enable \(error == noErr ? "succeeds" : "fails") for input source: \(bundleID)")
    }
    for (mode, inputSource) in getInputSource(modes: modesToEnable) {
      // Enable unconditionally. We must NOT gate on the current isEnabled flag:
      // when install.sh runs `--disable-input-source` then `--enable-input-source`
      // as two separate short-lived processes, this process's TIS snapshot can
      // still report the source as enabled (the disable hasn't propagated), so a
      // `!enabled` guard would skip the enable and leave the IME disabled —
      // forcing a manual re-add in System Settings. TISEnableInputSource is a
      // no-op when already enabled, so calling it always is safe.
      let error = TISEnableInputSource(inputSource)
      print("Enable \(error == noErr ? "succeeds" : "fails") for input source: \(mode.rawValue)")
    }
  }

  func select(mode: InputMode? = nil) {
    let enabledInputModes = enabledModes()
    var modeToSelect = mode ?? .primary
    if !enabledInputModes.contains(modeToSelect) {
      if mode != nil {
        enable(modes: [modeToSelect])
      } else if let fallback = enabledInputModes.first {
        // No explicit mode requested and the primary isn't enabled — select
        // whichever variant the user has enabled instead of bailing out.
        modeToSelect = fallback
      } else {
        print("Default method not enabled yet: \(modeToSelect.rawValue)")
        return
      }
    }
    for (mode, inputSource) in getInputSource(modes: [modeToSelect]) {
      if let selected = getBool(for: inputSource, key: kTISPropertyInputSourceIsSelected), selected {
        print("Already selected: \(mode.rawValue)")
      } else if let enabled = getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled),
         let selectable = getBool(for: inputSource, key: kTISPropertyInputSourceIsSelectCapable),
         enabled && selectable {
        let error = TISSelectInputSource(inputSource)
        print("Selection \(error == noErr ? "succeeds" : "fails") for input source: \(mode.rawValue)")
      } else {
        print("Failed to select \(mode.rawValue)")
      }
    }
  }

  static func currentInputSourceID() -> String? {
    let source = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
    let idRef = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
    return unsafeBitCast(idRef, to: CFString?.self) as String?
  }

  func disable(modes: [InputMode] = []) {
    let modesToDisable = modes.isEmpty ? InputMode.allCases : modes
    let targetIDs = Set(modesToDisable.map { $0.rawValue })
    // Walk the full list (not the collapsed dict) so every duplicate record
    // sharing a target source ID gets disabled, clearing menu residue.
    for inputSource in allInputSources {
      guard let sourceID = sourceID(of: inputSource), targetIDs.contains(sourceID) else { continue }
      if let enabled = getBool(for: inputSource, key: kTISPropertyInputSourceIsEnabled), enabled {
        let error = TISDisableInputSource(inputSource)
        print("Disable \(error == noErr ? "succeeds" : "fails") for input source: \(sourceID)")
      }
    }
  }

  private func getInputSource(modes: [InputMode]) -> [InputMode: TISInputSource] {
    var matchingSources = [InputMode: TISInputSource]()
    for mode in modes {
      if let inputSource = inputSources[mode.rawValue] {
        matchingSources[mode] = inputSource
      }
    }
    return matchingSources
  }

  private func getBool(for inputSource: TISInputSource, key: CFString!) -> Bool? {
    let enabledRef = TISGetInputSourceProperty(inputSource, key)
    guard let enabled = unsafeBitCast(enabledRef, to: CFBoolean?.self) else { return nil }
    return CFBooleanGetValue(enabled)
  }
}
