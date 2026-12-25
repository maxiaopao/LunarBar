//
//  HeaderView.swift
//  LunarBarMac
//
//  Created by cyan on 12/21/23.
//

import AppKit
import AppKitControls
import LunarBarKit

@MainActor
protocol HeaderViewDelegate: AnyObject {
  func headerView(_ sender: HeaderView, moveTo date: Date)
  func headerView(_ sender: HeaderView, moveBy offset: Int)
  func headerView(_ sender: HeaderView, showActionsMenu sourceView: NSView)
  func headerViewDidTogglePin(_ sender: HeaderView)
}

final class HeaderView: NSView {
  weak var delegate: HeaderViewDelegate?

  private let dateLabel: TextLabel = {
    let label = TextLabel()
    label.textColor = Colors.primaryLabel
    label.maximumNumberOfLines = 1
    label.lineBreakMode = .byTruncatingTail
    label.font = .monospacedDigitSystemFont(ofSize: FontSizes.large, weight: .medium)

    return label
  }()

  private lazy var nextButton: ImageButton = {
    let button = createButton(
      symbolName: Icons.chevronForward,
      accessibilityLabel: Localized.UI.buttonTitleNextMonth
    )

    button.addAction { [weak self] in
      guard let self else {
        return
      }

      delegate?.headerView(self, moveBy: 1)
    }

    button.toolTip = Localized.UI.buttonTitleNextMonth + " ▶"
    return button
  }()

  private lazy var pinButton: ImageButton = {
    let button = createButton(symbolName: Icons.pin, accessibilityLabel: Localized.UI.menuTitlePinOnTop)
    button.addAction { [weak self] in
      guard let self else {
        return
      }
      delegate?.headerViewDidTogglePin(self)
    }
    return button
  }()

  func setPinned(_ pinned: Bool) {
    pinButton.state = pinned ? .on : .off
    pinButton.setAccessibilityValue(pinned)
  }

  private lazy var actionsButton: ImageButton = {
    let button = createButton(
      symbolName: Icons.ellipsis,
      accessibilityLabel: Localized.UI.buttonTitleShowActions
    )

    button.addAction { [weak self] in
      guard let self else {
        return
      }

      actionsButton.state = .on
      self.delegate?.headerView(self, showActionsMenu: actionsButton)

      // NSMenu.popUp tracks synchronously; this is called after the menu is closed
      actionsButton.state = .off
    }

    return button
  }()

  private lazy var previousButton: ImageButton = {
    let button = createButton(
      symbolName: Icons.chevronBackward,
      accessibilityLabel: Localized.UI.buttonTitlePreviousMonth
    )

    button.addAction { [weak self] in
      guard let self else {
        return
      }

      delegate?.headerView(self, moveBy: -1)
    }

    button.toolTip = "◀ " + Localized.UI.buttonTitlePreviousMonth
    return button
  }()

  private var previousDate: Date = .distantPast

  init() {
    super.init(frame: .zero)

    for control in [dateLabel, previousButton, nextButton, pinButton, actionsButton] {
      control.translatesAutoresizingMaskIntoConstraints = false
      addSubview(control)
      control.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
    }
    NSLayoutConstraint.activate([
      dateLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
      dateLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 100),
      previousButton.leadingAnchor.constraint(equalTo: dateLabel.trailingAnchor, constant: 6),
      nextButton.trailingAnchor.constraint(lessThanOrEqualTo: pinButton.leadingAnchor, constant: -6),
      nextButton.leadingAnchor.constraint(equalTo: previousButton.trailingAnchor, constant: 5),
      pinButton.trailingAnchor.constraint(equalTo: actionsButton.leadingAnchor, constant: -4),
      actionsButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func mouseUp(with event: NSEvent) {
    super.mouseUp(with: event)

    // Hidden way to goto today
    if dateLabel.frame.contains(convert(event.locationInWindow, from: nil)) {
      delegate?.headerView(self, moveTo: .now)
    }
  }
}

// MARK: - Updating

extension HeaderView {
  enum ButtonIdentifier {
    case previous
    case next
  }

  func updateCalendar(date: Date) {
    dateLabel.stringValue = Constants.dateFormatter.string(from: date)

    if !AppPreferences.Accessibility.reduceMotion, previousDate != .distantPast,
       !Calendar.solar.isDate(previousDate, inSameMonthAs: date) {
      let transition = CATransition()
      transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      transition.type = .push
      transition.subtype = previousDate < date ? .fromBottom : .fromTop
      transition.duration = 0.25

      dateLabel.wantsLayer = true
      dateLabel.layer?.add(transition, forKey: "pushEffect")
    }

    previousDate = date
  }

  func showClickEffect(for identifier: ButtonIdentifier) {
    guard !AppPreferences.Accessibility.reduceMotion else {
      return
    }

    let button = {
      switch identifier {
      case .previous: return previousButton
      case .next: return nextButton
      }
    }()

    button.setAlphaValue(0.6) {
      Task { @MainActor in
        button.setAlphaValue(1)
      }
    }
  }
}

// MARK: - Private

private extension HeaderView {
  enum Constants {
    static let dateFormatter: DateFormatter = .localizedMonth
  }

  func createButton(symbolName: String, accessibilityLabel: String) -> ImageButton {
    let button = ImageButton(
      symbolName: symbolName,
      sizeDelta: symbolName == Icons.pin || symbolName == Icons.ellipsis ? 1 : -2,
      cornerRadius: AppDesign.cellCornerRadius,
      highlightColorProvider: { NSColor.labelColor.withAlphaComponent(0.12) },
      tintColor: .secondaryLabelColor,
      accessibilityLabel: accessibilityLabel
    )
    NSLayoutConstraint.activate([
      button.widthAnchor.constraint(equalToConstant: 32),
      button.heightAnchor.constraint(equalToConstant: 32),
    ])
    return button
  }
}
