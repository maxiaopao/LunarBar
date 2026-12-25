//
//  AppMainVC.swift
//  LunarBarMac
//
//  Created by cyan on 12/21/23.
//

import AppKit
import AppKitControls
import LunarBarKit

/**
 The main view controller that manages all components.
 */
final class AppMainVC: NSViewController {
  // States
  var pinnedOnTop = false
  var monthDate = Date.now
  weak var popover: NSPopover?

  // Views
  private let scalableView = ScalableView()
  private let headerView = HeaderView()
  private let weekdayView = WeekdayView()
  private let dateGridView = DateGridView()
  private let footer = TextLabel()

  // Factory function
  static func createPopover() -> NSPopover {
    let popover = NSPopover()
    popover.behavior = .transient
    popover.contentSize = desiredContentSize
    popover.animates = !AppPreferences.Accessibility.reduceMotion

    let contentVC = Self()
    contentVC.popover = popover
    popover.contentViewController = contentVC

    return popover
  }
}

// MARK: - Internal

extension AppMainVC {
  override func loadView() {
    let contentView = PopoverContentView(frame: CGRect(origin: .zero, size: Self.desiredContentSize))
    contentView.onAppearanceChange = { [weak self] in
      self?.updateMaterialTint()
    }

    view = contentView
    view.addScalableView(scalableView, scale: AppPreferences.General.contentScale.rawValue)
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    setUp()
    observeKeyEvents()

    NSWorkspace.shared.notificationCenter.addObserver(
      self,
      selector: #selector(accessibilityDisplayOptionsDidChange(_:)),
      name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
      object: nil
    )
  }

  override func viewWillAppear() {
    super.viewWillAppear()

    updateAppearance()
    updateCalendar()
  }

  // MARK: - Updating

  func updateAppearance(_ appearance: Appearance = AppPreferences.General.appearance) {
    AppPreferences.General.appearance = appearance

    // Override both since in some contexts we don't have a window
    NSApp.appearance = appearance.resolved()
    view.window?.appearance = NSApp.appearance
    updateContrast()

    if view.window != nil {
      applyMaterial(AppPreferences.Accessibility.popoverMaterial)
    }
  }

  func updateCalendar(targetDate: Date = .now) {
    Logger.log(.info, "Updating calendar to target date: \(targetDate)")
    monthDate = targetDate

    let solarYear = Calendar.solar.year(from: targetDate)
    let lunarInfo = LunarCalendar.default.info(of: solarYear)

    headerView.updateCalendar(date: targetDate)
    updateToday()
    dateGridView.updateCalendar(date: targetDate, lunarInfo: lunarInfo)
  }

  func updateCalendar(moveBy offset: Int, unit: Calendar.Component) {
    guard let newDate = Calendar.solar.date(byAdding: unit, value: offset, to: monthDate) else {
      return Logger.assertFail("Failed to get date by adding \(offset) \(unit)")
    }

    Logger.log(.info, "Moving the calendar by \(offset) \(unit)")
    updateCalendar(targetDate: newDate)
  }

  func togglePinnedOnTop() {
    pinnedOnTop.toggle()
    headerView.setPinned(pinnedOnTop)
    popover?.behavior = pinnedOnTop ? .applicationDefined : .transient
  }
}

// MARK: - HeaderViewDelegate

extension AppMainVC: HeaderViewDelegate {
  // periphery:ignore:parameters sender
  func headerView(_ sender: HeaderView, moveTo date: Date) {
    updateCalendar(targetDate: date)
  }

  // periphery:ignore:parameters sender
  func headerView(_ sender: HeaderView, moveBy offset: Int) {
    updateCalendar(moveBy: offset, unit: .month)
  }

  func headerView(_ sender: HeaderView, showActionsMenu sourceView: NSView) {
    showActionsMenu(sourceView: sourceView)
  }

  func headerViewDidTogglePin(_ sender: HeaderView) {
    togglePinnedOnTop()
  }
}

// MARK: - Private

private extension AppMainVC {
  enum Constants {
    static let margin: Double = 12
    static let headerHeight: Double = 48
    static let weekdayHeight: Double = 33
    static let footerHeight: Double = 30
    static let topInset: Double = 6
  }

  @MainActor static var desiredContentSize: CGSize {
    let scale = AppPreferences.General.contentScale.rawValue
    let gridWidth = 47 * Double(Calendar.solar.numberOfDaysInWeek)
    let gridHeight = 55 * Double(Calendar.solar.numberOfRowsInMonth)
    let chromeHeight = Constants.topInset + Constants.headerHeight + Constants.weekdayHeight + Constants.footerHeight
    return CGSize(width: (gridWidth + 2 * Constants.margin) * scale, height: (gridHeight + chromeHeight) * scale)
  }

  func setUp() {
    let view = scalableView.container
    headerView.delegate = self
    footer.font = .systemFont(ofSize: FontSizes.regular)
    footer.textColor = .calendarSecondary
    footer.alignment = .center
    for section in [headerView, weekdayView, dateGridView, footer] {
      section.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(section)
      section.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Constants.margin).isActive = true
      section.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Constants.margin).isActive = true
    }
    NSLayoutConstraint.activate([
      headerView.topAnchor.constraint(equalTo: view.topAnchor, constant: Constants.topInset),
      headerView.heightAnchor.constraint(equalToConstant: Constants.headerHeight),
      weekdayView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
      weekdayView.heightAnchor.constraint(equalToConstant: Constants.weekdayHeight),
      dateGridView.topAnchor.constraint(equalTo: weekdayView.bottomAnchor),
      dateGridView.bottomAnchor.constraint(equalTo: footer.topAnchor),
      footer.heightAnchor.constraint(equalToConstant: Constants.footerHeight),
      footer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
  }

  func updateToday(_ date: Date = .now) {
    let solar = date.formatted(.dateTime.month(.abbreviated).day())
    let week = String(format: Localized.Calendar.weekFormat, Calendar.solar.component(.weekOfYear, from: date))
    let month = AppLocalizer.chineseMonth(of: Calendar.lunar.month(from: date) - 1, isLeap: Calendar.lunar.isLeapMonth(from: date))
    let day = AppLocalizer.chineseDay(of: Calendar.lunar.component(.day, from: date) - 1)
    footer.stringValue = [solar, week, month + day].joined(separator: "  ")
  }

  func observeKeyEvents() {
    NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard let self, self.view.window?.isKeyWindow == true else {
        return event
      }

      switch event.keyCode {
      case .kVK_Space:
        // Space key is occupied by keyboard navigation
        if NSApp.isFullKeyboardAccessEnabled {
          return event
        }

        self.updateCalendar()
        return nil
      case .kVK_Escape:
        if self.dateGridView.cancelHighlight() {
          return nil
        }

        return event
      case .kVK_LeftArrow:
        self.updateCalendar(moveBy: -1, unit: .month)
        self.headerView.showClickEffect(for: .previous)
        return nil
      case .kVK_RightArrow:
        self.updateCalendar(moveBy: 1, unit: .month)
        self.headerView.showClickEffect(for: .next)
        return nil
      case .kVK_UpArrow:
        self.updateCalendar(moveBy: -1, unit: .year)
        return nil
      case .kVK_DownArrow:
        self.updateCalendar(moveBy: 1, unit: .year)
        return nil
      case .kVK_ANSI_P:
        self.togglePinnedOnTop()
        return nil
      default:
        return event
      }
    }
  }

  @objc func accessibilityDisplayOptionsDidChange(_ notification: Notification) {
    updateContrast()
    updateMaterialTint()
  }

  func updateContrast() {
    weekdayView.updateAppearance()
    dateGridView.updateAppearance()
    view.enumerateDescendants { (view: NSView) in
      view.needsLayout = true
    }
  }
}
