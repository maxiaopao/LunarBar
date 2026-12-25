//
//  PanelHotKey.swift
//  LunarBarMac
//

import AppKit
import Carbon.HIToolbox

struct PanelShortcut: Codable, Equatable {
  let keyCode: UInt16
  let modifiers: UInt32
  let displayName: String

  init?(event: NSEvent) {
    let flags = event.modifierFlags.intersection([.control, .option, .shift, .command])
    guard !flags.isDisjoint(with: [.control, .option, .command]),
          !(flags == .command && [.kVK_ANSI_Q, .kVK_ANSI_W].contains(event.keyCode)),
          let key = Self.keyName(for: event) else {
      return nil
    }

    var mask: UInt32 = 0
    var name = ""
    for (flag, bit, symbol) in Self.modifierKeys where flags.contains(flag) {
      mask |= UInt32(bit)
      name += symbol
    }

    keyCode = event.keyCode
    modifiers = mask
    displayName = name + key
  }

  private static let modifierKeys: [(NSEvent.ModifierFlags, Int, String)] = [
    (.control, controlKey, "⌃"),
    (.option, optionKey, "⌥"),
    (.shift, shiftKey, "⇧"),
    (.command, cmdKey, "⌘"),
  ]

  private static func keyName(for event: NSEvent) -> String? {
    switch event.keyCode {
    case .kVK_Space: return "␣"
    case .kVK_LeftArrow: return "←"
    case .kVK_RightArrow: return "→"
    case .kVK_UpArrow: return "↑"
    case .kVK_DownArrow: return "↓"
    default:
      guard let key = event.characters(byApplyingModifiers: []) ?? event.charactersIgnoringModifiers,
            let scalar = key.unicodeScalars.first else {
        return nil
      }
      if NSF1FunctionKey...NSF20FunctionKey ~= Int(scalar.value) {
        return "F\(Int(scalar.value) - NSF1FunctionKey + 1)"
      }
      guard !CharacterSet.controlCharacters.contains(scalar), scalar.properties.generalCategory != .privateUse else {
        return nil
      }
      return key.uppercased()
    }
  }
}

/// Owns the one global shortcut for the calendar. No global keyboard monitor is needed.
@MainActor
final class PanelHotKey {
  private static let signature: OSType = 0x4C426172 // LBar
  private var handler: EventHandlerRef?
  private var hotKey: EventHotKeyRef?
  private var identifier: UInt32 = 0
  private var isPressed = false
  private let action: () -> Void
  private(set) var shortcut: PanelShortcut?

  init(action: @escaping () -> Void) {
    self.action = action
  }

  isolated deinit {
    if let hotKey {
      UnregisterEventHotKey(hotKey)
    }
    if let handler {
      RemoveEventHandler(handler)
    }
  }

  func register(_ shortcut: PanelShortcut?) -> Bool {
    guard shortcut != self.shortcut else {
      return true
    }

    // Keep the old registration until the replacement has been accepted.
    var replacement: EventHotKeyRef?
    let nextID = identifier &+ 1
    if let shortcut {
      guard installHandlerIfNeeded() else {
        return false
      }
      let status = RegisterEventHotKey(
        UInt32(shortcut.keyCode), shortcut.modifiers,
        EventHotKeyID(signature: Self.signature, id: nextID),
        GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &replacement
      )
      guard status == noErr else {
        return false
      }
    }

    if let hotKey {
      UnregisterEventHotKey(hotKey)
    }
    hotKey = replacement
    identifier = nextID
    isPressed = false
    self.shortcut = shortcut
    return true
  }

  private func installHandlerIfNeeded() -> Bool {
    guard handler == nil else {
      return true
    }
    let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
    }
    return InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
      guard let event, let context else {
        return OSStatus(eventNotHandledErr)
      }
      var key = EventHotKeyID()
      let status = GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
        nil, MemoryLayout<EventHotKeyID>.size, nil, &key
      )
      guard status == noErr else {
        return status
      }
      let owner = Unmanaged<PanelHotKey>.fromOpaque(context).takeUnretainedValue()
      let pressed = GetEventKind(event) == kEventHotKeyPressed
      return MainActor.assumeIsolated {
        guard key.signature == PanelHotKey.signature, key.id == owner.identifier else {
          return OSStatus(eventNotHandledErr)
        }
        let shouldFire = pressed && !owner.isPressed
        owner.isPressed = pressed
        if shouldFire {
          owner.action()
        }
        return noErr
      }
    }, events.count, events, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
  }
}
