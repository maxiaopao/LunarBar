//
//  DateGridCell.swift
//  LunarBarMac
//
//  Created by cyan on 12/22/23.
//

import AppKit
import AppKitControls
import EventKit
import LunarBarKit

/**
 Grid cell that draws a day, including its solar date and lunar date and decorating views.

 Example: 22 初十
 */
final class DateGridCell: NSCollectionViewItem {
  static let reuseIdentifier = NSUserInterfaceItemIdentifier("DateGridCell")

  private var increaseContrast = AppDesign.increaseContrast
  private var cellDate: Date?
  private var cellEvents = [EKCalendarItem]()
  private var mainInfo = ""
  private var holidayType: HolidayType?
  private var isFestival = false
  private var isSolarTerm = false

  private var detailsTask: Task<Void, Never>?
  private weak var detailsPopover: NSPopover?

  private let containerView: CustomButton = {
    let button = CustomButton()
    button.setAccessibilityElement(true)
    button.setAccessibilityRole(.button)
    button.setAccessibilityHelp(Localized.UI.accessibilityClickToRevealDate)

    return button
  }()

  private let highlightView: NSView = {
    let view = NSView()
    view.wantsLayer = true
    view.alphaValue = 0

    view.layer?.cornerRadius = AppDesign.cellCornerRadius
    view.layer?.cornerCurve = .continuous

    return view
  }()

  private let solarLabel: TextLabel = {
    let label = TextLabel()
    label.font = .systemFont(ofSize: FontSizes.large, weight: .semibold)
    label.setAccessibilityHidden(true)

    return label
  }()

  private let lunarLabel: TextLabel = {
    let label = TextLabel()
    label.textColor = Colors.primaryLabel
    label.font = .systemFont(ofSize: FontSizes.small)
    label.setAccessibilityHidden(true)

    return label
  }()

  private let eventView: EventView = {
    let view = EventView()
    view.setAccessibilityHidden(true)

    return view
  }()

  private let todayCircle: NSView = {
    let circle = NSView()
    circle.wantsLayer = true
    circle.layer?.cornerRadius = Constants.todayDiameter / 2
    circle.setAccessibilityHidden(true)
    return circle
  }()

  private let holidayLabel: TextLabel = {
    let label = TextLabel()
    label.font = .systemFont(ofSize: 9, weight: .medium)
    label.setAccessibilityHidden(true)
    return label
  }()
}

// MARK: - Life Cycle

extension DateGridCell {
  override func loadView() {
    view = NSView(frame: .zero)
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    setUp()
  }

  override func viewDidLayout() {
    super.viewDidLayout()
    containerView.frame = view.bounds
    updateBorders()
  }
}

// MARK: - NSGestureRecognizerDelegate

extension DateGridCell: NSGestureRecognizerDelegate {
  func gestureRecognizer(
    _ gestureRecognizer: NSGestureRecognizer,
    shouldBeRequiredToFailBy otherGestureRecognizer: NSGestureRecognizer
  ) -> Bool {
    // A long press counts days instead of opening Calendar on release
    otherGestureRecognizer.view === containerView
  }
}

// MARK: - Updating

extension DateGridCell {
  func updateViews(
    cellDate: Date,
    cellEvents: [EKCalendarItem],
    monthDate: Date?,
    lunarInfo: LunarInfo?
  ) {
    self.cellDate = cellDate
    self.cellEvents = cellEvents

    let currentDate = Date.now
    let solarComponents = Calendar.solar.dateComponents([.year, .month, .day], from: cellDate)
    let lunarComponents = Calendar.lunar.dateComponents([.year, .month, .day], from: cellDate)
    let isLastDayOfYear = Calendar.lunar.isLastDayOfYear(from: cellDate)
    let isLeapLunarMonth = Calendar.lunar.isLeapMonth(from: cellDate)

    let solarMonthDay = solarComponents.fourDigitsMonthDay
    let lunarMonthDay = lunarComponents.fourDigitsMonthDay

    holidayType = HolidayManager.default.typeOf(
      year: solarComponents.year ?? 0, // It's too broken to have year as nil
      monthDay: solarMonthDay
    )

    // Solar day label
    if let day = solarComponents.day {
      solarLabel.stringValue = String(day)
    } else {
      Logger.assertFail("Failed to get solar day from date: \(cellDate)")
    }

    // Lunar day label
    if let day = lunarComponents.day {
      if day == 1, let month = lunarComponents.month {
        // The Chinese character "月" will shift the layout slightly to the left,
        // add a "thin space" to make it optically centered.
        lunarLabel.stringValue = "\u{2009}" + AppLocalizer.chineseMonth(of: month - 1, isLeap: isLeapLunarMonth)
      } else {
        lunarLabel.stringValue = AppLocalizer.chineseDay(of: day - 1)
      }
    } else {
      Logger.assertFail("Failed to get lunar day from date: \(cellDate)")
    }

    let solarTerm = lunarInfo?.solarTerms[solarMonthDay]
    let festival = isLastDayOfYear ? Localized.Calendar.chineseNewYearsEve
      : AppLocalizer.lunarFestival(of: lunarMonthDay) ?? Constants.solarFestivals[solarMonthDay]
    isFestival = festival != nil
    isSolarTerm = solarTerm != nil
    if let festival {
      lunarLabel.stringValue = festival
    } else if let solarTerm {
      lunarLabel.stringValue = AppLocalizer.solarTerm(of: solarTerm)
    }

    eventView.updateEvents(cellEvents)
    holidayLabel.isHidden = holidayType == nil
    switch holidayType {
    case .holiday: holidayLabel.stringValue = "休"
    case .workday: holidayLabel.stringValue = "班"
    case nil: holidayLabel.stringValue = ""
    }

    self.mainInfo = {
      var components: [String] = []
      // E.g. [Holiday]
      if let holidayLabel = AppLocalizer.holidayLabel(of: holidayType) {
        components.append(holidayLabel)
      }

      // Formatted lunar date, e.g., 癸卯年冬月十五 (leading numbers are removed to be concise)
      let lunarDate = Constants.lunarDateFormatter.string(from: cellDate)
      components.append(lunarDate.removingLeadingDigits)

      // Date ruler, e.g., "(10 days ago)" when hovering over a cell
      if let daysBetween = Calendar.solar.daysBetween(from: currentDate, to: cellDate) {
        if daysBetween == 0 {
          components.append(Localized.Calendar.todayLabel)
        } else {
          let format = daysBetween > 0 ? Localized.Calendar.daysLaterFormat : Localized.Calendar.daysAgoFormat
          components.append(String.localizedStringWithFormat(format, abs(daysBetween)))
        }
      }

      return components.joined()
    }()

    let accessibleDetails = {
      let eventTitles = cellEvents.compactMap { $0.title }

      // Only the main info
      if eventTitles.isEmpty {
        return mainInfo
      }

      // Full version, each trailing line is an event title
      return [mainInfo, eventTitles.joined(separator: "\n")].joined(separator: "\n\n")
    }()

    // Combine all visually available information to get the accessibility label
    containerView.setAccessibilityLabel([
      solarLabel.stringValue,
      lunarLabel.stringValue,
      accessibleDetails,
    ].compactMap { $0 }.joined(separator: " "))

    updateAppearance(monthDate: monthDate)
  }

  func updateAppearance(
    monthDate: Date?,
    increaseContrast: Bool = AppDesign.increaseContrast
  ) {
    self.increaseContrast = increaseContrast
    guard let cellDate else {
      return
    }
    let today = Calendar.solar.isDateInToday(cellDate)
    let inMonth = monthDate.map { Calendar.solar.isDate(cellDate, inSameMonthAs: $0) } ?? false
    let faded = !inMonth && !today
    let alpha = faded && !increaseContrast ? AlphaLevels.tertiary : AlphaLevels.primary
    for item in [solarLabel, lunarLabel, eventView] {
      item.alphaValue = alpha
    }

    let primary: NSColor = faded && increaseContrast ? .secondaryDateLabel : .labelColor
    solarLabel.textColor = today ? .white : primary
    if today {
      lunarLabel.textColor = .white
    } else if increaseContrast {
      lunarLabel.textColor = primary
    } else if isFestival {
      lunarLabel.textColor = .festival
    } else {
      lunarLabel.textColor = isSolarTerm ? .solarTerm : .calendarSecondary
    }

    holidayLabel.textColor = holidayType == .workday ? .festival : .solarTerm
    todayCircle.isHidden = !today
    todayCircle.layerBackgroundColor = increaseContrast ? NSColor(srgbRed: 0.68, green: 0.08, blue: 0.32, alpha: 1) : Constants.todayColor
    updateBorders()
  }

  @discardableResult
  func cancelHighlight() -> Bool {
    highlightView.alphaValue = 0
    return dismissDetails()
  }
}

// MARK: - Private

private extension DateGridCell {
  enum Constants {
    static let todayDiameter: CGFloat = 42
    static let todayColor = NSColor(srgbRed: 0.95, green: 0.28, blue: 0.57, alpha: 1)
    static let solarFestivals = [
      "0308": Localized.Calendar.womensDay,
      "0312": Localized.Calendar.arborDay,
      "0401": Localized.Calendar.aprilFoolsDay,
      "0903": Localized.Calendar.victoryDay,
      "0910": Localized.Calendar.teachersDay,
      "1001": Localized.Calendar.nationalDay,
    ]
    static let lunarDateFormatter: DateFormatter = .lunarDate
  }

  func setUp() {
    view.addSubview(containerView)
    containerView.addAction { [weak self] in
      self?.revealDateInCalendar()
    }

    containerView.onMouseHover = { [weak self] isHovered in
      self?.onMouseHover(isHovered)
    }

    for item in [highlightView, todayCircle, solarLabel, lunarLabel, eventView, holidayLabel] {
      item.translatesAutoresizingMaskIntoConstraints = false
      containerView.addSubview(item)
    }

    let inset = AppDesign.cellRectInset
    NSLayoutConstraint.activate([
      highlightView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor, constant: inset),
      highlightView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: -inset),
      highlightView.topAnchor.constraint(equalTo: containerView.topAnchor, constant: inset),
      highlightView.bottomAnchor.constraint(equalTo: containerView.bottomAnchor, constant: -inset),
      solarLabel.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
      solarLabel.centerYAnchor.constraint(equalTo: containerView.topAnchor, constant: 20),
      todayCircle.centerXAnchor.constraint(equalTo: solarLabel.centerXAnchor),
      todayCircle.centerYAnchor.constraint(equalTo: solarLabel.centerYAnchor, constant: 7),
      todayCircle.widthAnchor.constraint(equalToConstant: Constants.todayDiameter),
      todayCircle.heightAnchor.constraint(equalTo: todayCircle.widthAnchor),
      lunarLabel.centerXAnchor.constraint(equalTo: solarLabel.centerXAnchor),
      lunarLabel.centerYAnchor.constraint(equalTo: solarLabel.centerYAnchor, constant: 15),
      lunarLabel.widthAnchor.constraint(lessThanOrEqualTo: containerView.widthAnchor),
      eventView.centerXAnchor.constraint(equalTo: solarLabel.centerXAnchor),
      eventView.centerYAnchor.constraint(equalTo: lunarLabel.centerYAnchor, constant: 14),
      holidayLabel.topAnchor.constraint(equalTo: containerView.topAnchor, constant: 1),
      holidayLabel.trailingAnchor.constraint(equalTo: containerView.trailingAnchor, constant: 1),
    ])

    let longPressRecognizer = NSPressGestureRecognizer(target: self, action: #selector(onLongPress(_:)))
    longPressRecognizer.minimumPressDuration = 0.5
    longPressRecognizer.delegate = self
    view.addGestureRecognizer(longPressRecognizer)
  }

  func updateBorders() {
    let outlineColor = Colors.primaryLabel.resolvedColor(with: view.effectiveAppearance).cgColor
    highlightView.layerBackgroundColor = .highlightedBackground
    highlightView.layer?.borderWidth = increaseContrast ? 1 : 0
    highlightView.layer?.borderColor = outlineColor
    todayCircle.layer?.borderWidth = increaseContrast ? 2 : 0
    todayCircle.layer?.borderColor = outlineColor
  }

  func revealDateInCalendar() {
    guard let cellDate else {
      return Logger.assertFail("Missing cellDate to continue")
    }

    dismissDetails()
    (NSApp.delegate as? AppDelegate)?.openCalendar(targetDate: cellDate)
  }

  @objc func onLongPress(_ recognizer: NSPressGestureRecognizer) {
    guard recognizer.state == .began, let cellDate else {
      return
    }

    NSHapticFeedbackManager.defaultPerformer.perform(
      .generic,
      performanceTime: .now
    )

    dismissDetails()
    (NSApp.delegate as? AppDelegate)?.countDaysBetween(targetDate: cellDate)
  }

  func onMouseHover(_ isHovered: Bool) {
    highlightView.setAlphaValue(isHovered ? 1 : 0)
    dismissDetails()

    guard isHovered else {
      return
    }

    let showDetails = {
      try await Task.sleep(for: .seconds(0.5))
      let popover = DateDetailsView.createPopover(
        title: self.mainInfo,
        events: self.cellEvents,
        lineWidth: self.view.hairlineWidth
      )

      popover.show(
        relativeTo: self.containerView.bounds,
        of: self.containerView,
        preferredEdge: .maxY
      )

      if !AppPreferences.Accessibility.reduceMotion {
        popover.window?.fadeIn()
      }

      self.detailsPopover = popover
    }

    detailsTask = Task {
      try? await showDetails()
    }
  }

  @discardableResult
  func dismissDetails() -> Bool {
    let wasOpen = detailsPopover?.isShown == true
    detailsTask?.cancel()

    let closeDetails: @Sendable () -> Void = {
      Task { @MainActor in
        self.detailsPopover?.close()
        self.detailsPopover = nil
      }
    }

    if !AppPreferences.Accessibility.reduceMotion, let window = detailsPopover?.window {
      window.fadeOut(completion: closeDetails)
    } else {
      closeDetails()
    }

    return wasOpen
  }
}
