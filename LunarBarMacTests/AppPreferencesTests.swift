//
//  AppPreferencesTests.swift
//  LunarBarMacTests
//
//  Created by cyan on 12/31/23.
//

import AppKit
import XCTest
@testable import LunarBar

@MainActor
final class AppPreferencesTests: XCTestCase {
  func testPanelShortcutStorage() throws {
    defer { UserDefaults.standard.removeObject(forKey: "mocked.panel-shortcut") }
    let shortcut = try XCTUnwrap(makeShortcut(flags: [.option, .control, .capsLock]))
    XCTAssertEqual(shortcut.displayName, "⌃⌥␣")
    XCTAssertEqual(shortcut, try makeShortcut(flags: [.control, .option]))
    XCTAssertNotEqual(shortcut, try makeShortcut(flags: [.control, .shift, .option]))

    AppPreferences.Mocked.panelShortcut = shortcut
    XCTAssertEqual(AppPreferences.Mocked.panelShortcut, shortcut)
    AppPreferences.Mocked.panelShortcut = nil
    XCTAssertNil(AppPreferences.Mocked.panelShortcut)
  }

  func testPanelShortcutRejectsTypingAndAppCommands() throws {
    XCTAssertNil(try makeShortcut(flags: []))
    XCTAssertNil(try makeShortcut(flags: [.shift, .capsLock]))
    XCTAssertNil(try makeShortcut(flags: .command, keyCode: .kVK_ANSI_Q))
    XCTAssertNil(try makeShortcut(flags: .command, keyCode: .kVK_ANSI_W))
  }

  private func makeShortcut(flags: NSEvent.ModifierFlags, keyCode: UInt16 = .kVK_Space) throws -> PanelShortcut? {
    let event = try XCTUnwrap(NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
      windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ",
      isARepeat: false, keyCode: keyCode
    ))
    return PanelShortcut(event: event)
  }

  func testSetEncodingDecoding() {
    AppPreferences.Mocked.setObjects.removeAll()
    XCTAssertEqual(AppPreferences.Mocked.setObjects, Set())

    AppPreferences.Mocked.setObjects.insert("Foo")
    AppPreferences.Mocked.setObjects.insert("Bar")
    XCTAssertEqual(AppPreferences.Mocked.setObjects, Set(["Foo", "Bar"]))

    AppPreferences.Mocked.setObjects.toggle("Foo")
    XCTAssertEqual(AppPreferences.Mocked.setObjects, Set(["Bar"]))
  }
}

// MARK: - Private

private extension AppPreferences {
  enum Mocked {
    @Storage(key: "mocked.panel-shortcut", defaultValue: nil)
    static var panelShortcut: PanelShortcut?

    @Storage(key: "mocked.set-objects", defaultValue: Set())
    static var setObjects: Set<String>
  }
}
