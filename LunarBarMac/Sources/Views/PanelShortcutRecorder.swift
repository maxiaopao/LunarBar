//
//  PanelShortcutRecorder.swift
//  LunarBarMac
//

import AppKit
import Carbon.HIToolbox

@MainActor
final class PanelShortcutRecorder {
  private let alert = NSAlert()
  private let label = NSTextField(labelWithString: "")
  private var candidate: PanelShortcut?

  func runModal(for hotKey: PanelHotKey) {
    let saved = AppPreferences.General.panelShortcut
    alert.messageText = Localized.UI.alertMessagePanelShortcut
    alert.addButton(withTitle: Localized.UI.alertButtonTitleApplyChanges)
    alert.addButton(withTitle: Localized.General.cancel).keyEquivalent = "\u{1b}"
    alert.addButton(withTitle: Localized.UI.clearShortcut).isEnabled = saved != nil

    label.frame = CGRect(x: 0, y: 0, width: 256, height: 28)
    label.font = .systemFont(ofSize: 18, weight: .medium)
    label.alignment = .center
    alert.accessoryView = label
    record(saved)
    if saved != hotKey.shortcut {
      alert.informativeText = Localized.UI.shortcutUnavailable
    }

    while true {
      alert.layout()
      switch alert.runModal() {
      case .alertFirstButtonReturn:
        guard let candidate else {
          return
        }
        if hotKey.register(candidate) {
          AppPreferences.General.panelShortcut = candidate
          return
        }
        alert.informativeText = Localized.UI.shortcutUnavailable
      case .alertThirdButtonReturn:
        if hotKey.register(nil) {
          AppPreferences.General.panelShortcut = nil
        }
        return
      default:
        return
      }
    }
  }

  func handle(_ event: NSEvent) -> NSEvent? {
    guard event.window == alert.window else {
      return event
    }
    let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
    if flags.isEmpty {
      switch Int(event.keyCode) {
      case kVK_Return, kVK_ANSI_KeypadEnter:
        alert.buttons.first?.performClick(nil)
        return nil
      case kVK_Escape:
        alert.buttons[1].performClick(nil)
        return nil
      case kVK_Space:
        return event
      default:
        break
      }
    }
    if event.keyCode == kVK_Tab && flags.isSubset(of: .shift) {
      return event
    }
    if !event.isARepeat {
      record(PanelShortcut(event: event))
      if candidate == nil {
        NSSound.beep()
      }
    }
    return nil
  }

  func record(_ shortcut: PanelShortcut?) {
    candidate = shortcut
    label.stringValue = shortcut?.displayName ?? Localized.UI.pressShortcut
    label.textColor = shortcut == nil ? .secondaryLabelColor : .labelColor
    alert.buttons.first?.isEnabled = shortcut != nil
    alert.informativeText = Localized.UI.alertExplanationPanelShortcut
  }
}
