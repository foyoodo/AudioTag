//
//  SidebarCells.swift
//  AudioTag
//
//  Created by foyoodo on 21/10/2026.
//

import AppKit

/// The sidebar's outline, where Return renames the file or folder selected, as in the Finder,
/// and Delete removes a folder from the sidebar or clears Opened Files.
final class SidebarOutlineView: NSOutlineView {
  /// Told that Return was pressed.
  var onReturn: (() -> Bool)?
  /// Told that Delete was pressed.
  var onDelete: (() -> Bool)?

  override func keyDown(with event: NSEvent) {
    // Return, and Enter.
    if [36, 76].contains(event.keyCode),
      event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
      onReturn?() == true
    {
      return
    }
    // Delete (Backspace), and Forward Delete.
    if [51, 117].contains(event.keyCode),
      event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
      onDelete?() == true
    {
      return
    }
    super.keyDown(with: event)
  }
}

/// A section header row in the sidebar.
final class SectionHeaderCell: NSTableCellView {
  init(identifier: NSUserInterfaceItemIdentifier) {
    super.init(frame: .zero)
    self.identifier = identifier
    let textField = NSTextField(labelWithString: "")
    textField.font = .systemFont(ofSize: 11, weight: .semibold)
    textField.textColor = .secondaryLabelColor
    textField.translatesAutoresizingMaskIntoConstraints = false
    addSubview(textField)
    self.textField = textField
    NSLayoutConstraint.activate([
      textField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
      textField.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
      textField.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}

/// A muted hint row shown when the Folders section is empty.
final class PlaceholderCell: NSTableCellView {
  init(identifier: NSUserInterfaceItemIdentifier) {
    super.init(frame: .zero)
    self.identifier = identifier
    let textField = NSTextField(labelWithString: "")
    textField.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    textField.textColor = .tertiaryLabelColor
    textField.lineBreakMode = .byTruncatingTail
    textField.translatesAutoresizingMaskIntoConstraints = false
    addSubview(textField)
    self.textField = textField
    NSLayoutConstraint.activate([
      textField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4),
      textField.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
      textField.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}

/// A file's or folder's row: its icon, which for a file is its artwork, where it has some,
/// its name, which can be edited to rename it, and an edited indicator dot.
final class FileCell: NSTableCellView {
  static let iconSize: CGFloat = 18

  private let icon = NSImageView()
  private let editedDot = NSView()
  private var textTrailingWithoutDot: NSLayoutConstraint!
  private var textTrailingWithDot: NSLayoutConstraint!
  private var hasThumbnail = false

  var isEdited = false {
    didSet {
      guard isEdited != oldValue else { return }
      editedDot.isHidden = !isEdited
      textTrailingWithoutDot.isActive = !isEdited
      textTrailingWithDot.isActive = isEdited
    }
  }

  var isUnavailable = false {
    didSet {
      guard isUnavailable != oldValue else { return }
      updateAppearance()
    }
  }

  override var backgroundStyle: NSView.BackgroundStyle {
    didSet { updateAppearance() }
  }

  init(identifier: NSUserInterfaceItemIdentifier) {
    super.init(frame: .zero)
    self.identifier = identifier
    icon.wantsLayer = true
    icon.layer?.masksToBounds = true
    icon.imageScaling = .scaleProportionallyUpOrDown

    let textField = NSTextField(labelWithString: "")
    textField.lineBreakMode = .byTruncatingMiddle
    textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    textField.makeEditableInPlace()

    editedDot.wantsLayer = true
    editedDot.isHidden = true
    editedDot.layer?.cornerRadius = 3

    for view in [icon, textField, editedDot] {
      view.translatesAutoresizingMaskIntoConstraints = false
      addSubview(view)
    }

    textTrailingWithoutDot = textField.trailingAnchor.constraint(
      equalTo: trailingAnchor, constant: -4)
    textTrailingWithDot = textField.trailingAnchor.constraint(
      equalTo: editedDot.leadingAnchor, constant: -6)

    NSLayoutConstraint.activate([
      icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
      icon.centerYAnchor.constraint(equalTo: centerYAnchor),
      icon.widthAnchor.constraint(equalToConstant: Self.iconSize),
      icon.heightAnchor.constraint(equalToConstant: Self.iconSize),
      textField.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
      textField.centerYAnchor.constraint(equalTo: centerYAnchor),
      textTrailingWithoutDot,
      editedDot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      editedDot.centerYAnchor.constraint(equalTo: centerYAnchor),
      editedDot.widthAnchor.constraint(equalToConstant: 6),
      editedDot.heightAnchor.constraint(equalToConstant: 6),
    ])

    imageView = icon
    self.textField = textField
    updateAppearance()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    isEdited = false
    isUnavailable = false
    hasThumbnail = false
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    updateAppearance()
  }

  /// Shows a thumbnail, rounded, in place of a symbol; nil shows `symbol` instead.
  func setIcon(thumbnail: NSImage?, symbol: String) {
    let image = thumbnail ?? NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
    let isThumbnail = thumbnail != nil
    if image !== icon.image || hasThumbnail != isThumbnail {
      if isThumbnail, icon.image?.isTemplate == true { Motion.crossfade(icon) }
      hasThumbnail = isThumbnail
      icon.image = image
      icon.symbolConfiguration = isThumbnail ? nil : .init(pointSize: 13, weight: .medium)
      icon.layer?.cornerRadius = isThumbnail ? 3.5 : 0
      icon.layer?.borderWidth = isThumbnail ? 0.5 : 0
      icon.imageScaling = isThumbnail ? .scaleProportionallyUpOrDown : .scaleProportionallyDown
    }
    updateAppearance()
  }

  private func updateAppearance() {
    let isEmphasized = backgroundStyle == .emphasized
    editedDot.layer?.backgroundColor =
      isEmphasized
      ? NSColor.white.withAlphaComponent(0.9).cgColor
      : NSColor.controlAccentColor.cgColor
    if hasThumbnail {
      icon.layer?.borderColor =
        isEmphasized
        ? NSColor.white.withAlphaComponent(0.25).cgColor
        : NSColor.labelColor.withAlphaComponent(0.1).cgColor
      icon.contentTintColor = nil
    } else {
      icon.layer?.borderColor = nil
      if isEmphasized {
        icon.contentTintColor = .white
      } else if isUnavailable {
        icon.contentTintColor = .systemYellow
      } else {
        icon.contentTintColor = nil
      }
    }
    textField?.textColor =
      if isEmphasized {
        .labelColor
      } else if isUnavailable {
        .secondaryLabelColor
      } else {
        .labelColor
      }
  }
}

/// A source's row: its icon, name, count badge, and optional hover action button.
final class SourceCell: NSTableCellView {
  private let badgeSlot = NSView()
  private let badgeView = BadgeView()
  private let actionButton = NSButton()
  private let trailingContainer = NSView()
  private var actionHandler: (() -> Void)?
  private var isHovered = false
  private var hoverTrackingArea: NSTrackingArea?

  var badge: Int {
    get { badgeView.count }
    set {
      badgeView.count = newValue
      updateTrailingVisibility(animated: false)
    }
  }

  override var backgroundStyle: NSView.BackgroundStyle {
    didSet { updateAppearance() }
  }

  init(identifier: NSUserInterfaceItemIdentifier) {
    super.init(frame: .zero)
    self.identifier = identifier

    let imageView = NSImageView()
    imageView.imageScaling = .scaleProportionallyDown
    imageView.symbolConfiguration = .init(pointSize: 13, weight: .medium)

    let textField = NSTextField(labelWithString: "")
    textField.lineBreakMode = .byTruncatingMiddle
    textField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

    badgeSlot.translatesAutoresizingMaskIntoConstraints = false
    badgeView.translatesAutoresizingMaskIntoConstraints = false
    badgeSlot.addSubview(badgeView)

    actionButton.isBordered = false
    actionButton.imagePosition = .imageOnly
    actionButton.imageScaling = .scaleProportionallyDown
    actionButton.symbolConfiguration = .init(pointSize: 13, weight: .medium)
    actionButton.target = self
    actionButton.action = #selector(performAction(_:))
    actionButton.isHidden = true
    actionButton.alphaValue = 0
    actionButton.translatesAutoresizingMaskIntoConstraints = false

    trailingContainer.translatesAutoresizingMaskIntoConstraints = false
    trailingContainer.isHidden = true
    trailingContainer.addSubview(badgeSlot)
    trailingContainer.addSubview(actionButton)
    trailingContainer.setContentHuggingPriority(.required, for: .horizontal)
    trailingContainer.setContentCompressionResistancePriority(.required, for: .horizontal)

    let stack = NSStackView(views: [imageView, textField, trailingContainer])
    stack.spacing = 6
    stack.setCustomSpacing(4, after: textField)
    stack.translatesAutoresizingMaskIntoConstraints = false
    addSubview(stack)

    NSLayoutConstraint.activate([
      imageView.widthAnchor.constraint(equalToConstant: FileCell.iconSize),
      imageView.heightAnchor.constraint(equalToConstant: FileCell.iconSize),

      badgeView.leadingAnchor.constraint(equalTo: badgeSlot.leadingAnchor),
      badgeView.trailingAnchor.constraint(equalTo: badgeSlot.trailingAnchor),
      badgeView.topAnchor.constraint(equalTo: badgeSlot.topAnchor),
      badgeView.bottomAnchor.constraint(equalTo: badgeSlot.bottomAnchor),

      badgeSlot.leadingAnchor.constraint(greaterThanOrEqualTo: trailingContainer.leadingAnchor),
      badgeSlot.trailingAnchor.constraint(equalTo: trailingContainer.trailingAnchor),
      badgeSlot.centerYAnchor.constraint(equalTo: trailingContainer.centerYAnchor),
      badgeSlot.topAnchor.constraint(greaterThanOrEqualTo: trailingContainer.topAnchor),
      badgeSlot.bottomAnchor.constraint(lessThanOrEqualTo: trailingContainer.bottomAnchor),

      actionButton.leadingAnchor.constraint(greaterThanOrEqualTo: trailingContainer.leadingAnchor),
      actionButton.trailingAnchor.constraint(equalTo: trailingContainer.trailingAnchor),
      actionButton.centerYAnchor.constraint(equalTo: trailingContainer.centerYAnchor),
      actionButton.widthAnchor.constraint(equalToConstant: 18),
      actionButton.heightAnchor.constraint(equalToConstant: 18),

      trailingContainer.heightAnchor.constraint(equalToConstant: 18),

      stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
      stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
      stack.centerYAnchor.constraint(equalTo: centerYAnchor),
    ])
    textField.setContentHuggingPriority(.init(1), for: .horizontal)
    self.imageView = imageView
    self.textField = textField
    updateAppearance()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func prepareForReuse() {
    super.prepareForReuse()
    isHovered = false
    clearAction()
    badge = 0
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
    let area = NSTrackingArea(
      rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
      owner: self)
    addTrackingArea(area)
    hoverTrackingArea = area
  }

  override func mouseEntered(with event: NSEvent) {
    super.mouseEntered(with: event)
    guard actionHandler != nil, !isHovered else { return }
    isHovered = true
    updateTrailingVisibility(animated: true)
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    guard isHovered else { return }
    isHovered = false
    updateTrailingVisibility(animated: true)
  }

  func setAction(symbol: String, toolTip: String, handler: @escaping () -> Void) {
    actionButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: toolTip)
    actionButton.toolTip = toolTip
    actionHandler = handler
    updateTrailingVisibility(animated: false)
  }

  func clearAction() {
    actionHandler = nil
    isHovered = false
    updateTrailingVisibility(animated: false)
  }

  @objc private func performAction(_ sender: Any?) {
    actionHandler?()
  }

  private func updateTrailingVisibility(animated: Bool) {
    let hasAction = actionHandler != nil
    trailingContainer.isHidden = badge == 0 && !hasAction
    let showAction = hasAction && isHovered
    if animated {
      if showAction {
        Motion.show(actionButton, hiding: badgeSlot)
      } else {
        Motion.show(badgeSlot, hiding: actionButton)
      }
    } else {
      actionButton.alphaValue = showAction ? 1 : 0
      actionButton.isHidden = !showAction
      badgeSlot.alphaValue = showAction ? 0 : 1
      badgeSlot.isHidden = showAction
    }
  }

  private func updateAppearance() {
    let isEmphasized = backgroundStyle == .emphasized
    badgeView.isEmphasized = isEmphasized
    imageView?.contentTintColor = isEmphasized ? .white : nil
    actionButton.contentTintColor =
      isEmphasized ? NSColor.white.withAlphaComponent(0.85) : .secondaryLabelColor
  }
}

/// A count in a capsule, as Mail shows unread messages, which fades in and out as it becomes
/// nonzero and zero, and crossfades as it changes.
private final class BadgeView: NSView {
  private let label = NSTextField(labelWithString: "")

  var isEmphasized = false {
    didSet {
      guard isEmphasized != oldValue else { return }
      label.textColor = isEmphasized ? .white : .secondaryLabelColor
      needsDisplay = true
    }
  }

  var count = 0 {
    didSet {
      guard count != oldValue else { return }
      if count > 0 {
        if oldValue > 0 { Motion.crossfade(label) }
        label.stringValue = count.formatted()
      }
      guard (count > 0) != (oldValue > 0) else { return }
      let isShown = count > 0
      if isShown {
        alphaValue = window == nil ? 1 : 0
        isHidden = false
      }
      Motion.animate(duration: 0.2) {
        animator().alphaValue = isShown ? 1 : 0
      } completion: { [weak self] in
        guard let self, count == 0 else { return }
        isHidden = true
      }
    }
  }

  init() {
    super.init(frame: .zero)
    wantsLayer = true
    isHidden = true
    label.wantsLayer = true
    label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
    label.textColor = .secondaryLabelColor
    label.translatesAutoresizingMaskIntoConstraints = false
    addSubview(label)
    NSLayoutConstraint.activate([
      label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
      label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
      label.topAnchor.constraint(equalTo: topAnchor, constant: 1),
      label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -1),
      widthAnchor.constraint(greaterThanOrEqualTo: heightAnchor),
    ])
    setContentHuggingPriority(.required, for: .horizontal)
    setContentCompressionResistancePriority(.required, for: .horizontal)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var wantsUpdateLayer: Bool { true }

  override func updateLayer() {
    layer?.backgroundColor =
      isEmphasized
      ? NSColor.white.withAlphaComponent(0.24).cgColor
      : NSColor.quaternaryLabelColor.cgColor
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    needsDisplay = true
  }

  override func layout() {
    super.layout()
    layer?.cornerRadius = bounds.height / 2
  }
}

/// The bottom bar of the sidebar with a hairline separator and a borderless Add Folder button.
final class SidebarFooterView: NSView {
  private let button = FooterButton()

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    let separator = NSBox()
    separator.boxType = .separator
    separator.translatesAutoresizingMaskIntoConstraints = false

    let font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize + 1)
    button.isBordered = false
    button.imagePosition = .imageLeading
    button.image = NSImage(
      systemSymbolName: "folder.badge.plus", accessibilityDescription: "Add Folder")
    button.symbolConfiguration = .init(pointSize: 13, weight: .medium)
    button.font = font
    button.title = "Add Folder…"
    button.target = nil
    button.action = #selector(AppDelegate.openDocument(_:))
    button.toolTip = "Add a folder or audio files"
    button.translatesAutoresizingMaskIntoConstraints = false

    addSubview(separator)
    addSubview(button)
    NSLayoutConstraint.activate([
      separator.topAnchor.constraint(equalTo: topAnchor),
      separator.leadingAnchor.constraint(equalTo: leadingAnchor),
      separator.trailingAnchor.constraint(equalTo: trailingAnchor),
      button.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 7),
      button.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -9),
      button.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
      button.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -12),
    ])
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }
}

private final class FooterButton: NSButton {
  private var trackingArea: NSTrackingArea?
  private var isHovered = false {
    didSet {
      guard isHovered != oldValue else { return }
      updateAppearance()
    }
  }

  override init(frame frameRect: NSRect) {
    super.init(frame: frameRect)
    updateAppearance()
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override var title: String {
    didSet { updateAppearance() }
  }

  override var font: NSFont? {
    didSet { updateAppearance() }
  }

  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    if let trackingArea { removeTrackingArea(trackingArea) }
    let area = NSTrackingArea(
      rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
      owner: self)
    addTrackingArea(area)
    trackingArea = area
  }

  override func mouseEntered(with event: NSEvent) {
    super.mouseEntered(with: event)
    isHovered = true
  }

  override func mouseExited(with event: NSEvent) {
    super.mouseExited(with: event)
    isHovered = false
  }

  private func updateAppearance() {
    let color: NSColor = isHovered ? .labelColor : .secondaryLabelColor
    contentTintColor = color
    let font = self.font ?? .systemFont(ofSize: NSFont.smallSystemFontSize + 1)
    attributedTitle = NSAttributedString(
      string: title, attributes: [.foregroundColor: color, .font: font])
  }
}

extension NSTextField {
  /// Has a label that's edited in place, as a table's cell is, stay where it is as its editing
  /// begins: a single line, which scrolls rather than wraps, as the field editor lays it out.
  func makeEditableInPlace() {
    usesSingleLineMode = true
    cell?.wraps = false
    cell?.isScrollable = true
  }
}
