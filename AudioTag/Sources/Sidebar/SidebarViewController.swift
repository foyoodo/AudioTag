//
//  SidebarViewController.swift
//  AudioTag
//
//  Created by foyoodo on 21/10/2026.
//

import AppKit

/// The sources of the track list: the library as a whole, the files edited, and the folders the
/// user browses, with the audio and video files in them, which can be renamed, moved between
/// folders, and moved to the Trash, as can folders, and folders made.
final class SidebarViewController: NSViewController {
  private let library: Library
  private let sources: Sources
  private let fileOperations: FileOperations
  private let thumbnails: ArtworkThumbnails
  private let model: SidebarModel
  private let outlineView = SidebarOutlineView()
  /// Whether the selection is changing to follow the track list, rather than to change what it
  /// shows.
  private var isFollowingTrackList = false

  /// Told of the source selected, and of the file, where a file is: its folder is the source.
  var onSelect: ((TrackSource?, URL?) -> Void)?
  /// Told to remove a folder from the sidebar.
  var onRemoveFolder: ((URL) -> Void)?
  /// Told to clear all individually opened files.
  var onClearOpenedFiles: (() -> Void)?
  /// Told of folders or audio files dropped onto the sidebar from Finder.
  var onOpen: (([URL]) -> Void)?

  init(
    library: Library, sources: Sources, fileOperations: FileOperations,
    thumbnails: ArtworkThumbnails
  ) {
    self.library = library
    self.sources = sources
    self.fileOperations = fileOperations
    self.thumbnails = thumbnails
    model = SidebarModel(sources: sources)
    super.init(nibName: nil, bundle: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  private var selectedItem: Any? {
    outlineView.item(atRow: outlineView.selectedRow)
  }

  var selectedSource: TrackSource? {
    switch selectedItem {
    case let item as SidebarModel.SourceItem: item.source
    case let node as FileNode:
      .folder(node.isDirectory ? node.url : node.url.deletingLastPathComponent())
    default: nil
    }
  }

  /// The folder new folders are made in: the one selected, or the selected file's.
  var selectedFolder: URL? {
    guard let node = selectedItem as? FileNode, node.isAvailable else { return nil }
    return node.isDirectory ? node.url : node.url.deletingLastPathComponent()
  }

  override func loadView() {
    let column = NSTableColumn(identifier: .init("Source"))
    outlineView.addTableColumn(column)
    outlineView.outlineTableColumn = column
    outlineView.headerView = nil
    outlineView.style = .sourceList
    outlineView.floatsGroupRows = false
    outlineView.intercellSpacing = NSSize(width: 0, height: 1)
    outlineView.indentationPerLevel = 14
    outlineView.dataSource = self
    outlineView.delegate = self
    outlineView.autosaveName = "Sidebar"
    outlineView.autosaveExpandedItems = true
    outlineView.registerForDraggedTypes([.fileURL])
    outlineView.setDraggingSourceOperationMask(.move, forLocal: true)
    outlineView.setDraggingSourceOperationMask(.copy, forLocal: false)
    outlineView.onReturn = { [weak self] in self?.renameSelection() ?? false }
    outlineView.onDelete = { [weak self] in self?.deleteSelection() ?? false }

    let menu = NSMenu()
    menu.delegate = self
    outlineView.menu = menu

    let scrollView = NSScrollView()
    scrollView.documentView = outlineView
    scrollView.hasVerticalScroller = true
    scrollView.drawsBackground = false
    scrollView.autohidesScrollers = true
    scrollView.translatesAutoresizingMaskIntoConstraints = false

    let footerView = SidebarFooterView()
    footerView.translatesAutoresizingMaskIntoConstraints = false

    let container = NSView()
    container.addSubview(scrollView)
    container.addSubview(footerView)
    NSLayoutConstraint.activate([
      scrollView.topAnchor.constraint(equalTo: container.topAnchor),
      scrollView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      scrollView.bottomAnchor.constraint(equalTo: footerView.topAnchor),
      footerView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      footerView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      footerView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])
    view = container
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    let center = NotificationCenter.default
    center.addObserver(
      self, selector: #selector(sourcesDidChange), name: Sources.didChangeNotification,
      object: sources)
    center.addObserver(
      self, selector: #selector(tracksDidChange(_:)), name: Library.tracksDidChangeNotification,
      object: library)
    center.addObserver(
      self, selector: #selector(filesDidChange(_:)), name: FileOperations.didChangeNotification,
      object: fileOperations)
    center.addObserver(
      self, selector: #selector(thumbnailDidMake(_:)),
      name: ArtworkThumbnails.didMakeNotification, object: thumbnails)
    reloadRoots()
    switch model.savedSelection() {
    case .source(let source): select(source)
    case .file(let url): reveal(url)
    }
    if outlineView.selectedRow < 0 { select(.allFiles) }
  }

  // MARK: Selecting

  /// Selects the source, showing the folders a folder is in.
  @discardableResult
  func select(_ source: TrackSource) -> Bool {
    switch source {
    case .folder(let folder): reveal(folder)
    default: select(item: model.sourceItems.first { $0.source == source })
    }
  }

  /// Selects the node of a file or folder, showing the folders it's in.
  @discardableResult
  func reveal(_ url: URL) -> Bool {
    select(item: revealedNode(for: url))
  }

  /// Shows a file selected in the track list: the folders it's in expanded, and its row
  /// selected, without the track list being told, as what it shows stays as it is.
  func follow(_ file: URL) {
    guard sources.folder(containing: file) != nil,
      (selectedItem as? FileNode)?.url != file.standardizedFileURL,
      let node = revealedNode(for: file)
    else { return }
    isFollowingTrackList = true
    defer { isFollowingTrackList = false }
    select(item: node)
  }

  @discardableResult
  private func select(item: Any?) -> Bool {
    let row = outlineView.row(forItem: item)
    guard row >= 0 else { return false }
    outlineView.selectRowIndexes([row], byExtendingSelection: false)
    outlineView.scrollRowToVisible(row)
    return true
  }

  /// Lists the selected folder's contents afresh.
  func reloadSelection() {
    guard let node = selectedItem as? FileNode else { return }
    let folder = node.isDirectory ? node : node.parent
    folder?.reload()
    outlineView.reloadItem(folder, reloadChildren: true)
  }

  /// The node of `url`, with the folders it's in expanded.
  private func revealedNode(for url: URL) -> FileNode? {
    model.node(for: url) { [outlineView] in outlineView.expandItem($0) }
  }

  /// The node of `url`, where the folders it's in have been listed.
  private func listedNode(for url: URL) -> FileNode? {
    model.node(for: url, loadedOnly: true)
  }

  private func reloadRoots() {
    let selected = selectedItem
    model.syncRoots()
    outlineView.reloadData()
    for section in model.sections { outlineView.expandItem(section) }
    let reselected: Bool =
      switch selected {
      case let node as FileNode: reveal(node.url)
      case let item as SidebarModel.SourceItem: select(item.source)
      default: false
      }
    if !reselected || outlineView.selectedRow < 0 { select(.allFiles) }
  }

  @objc private func sourcesDidChange() {
    reloadRoots()
  }

  /// Lists afresh the folders whose contents changed, and selects what was selected where it
  /// is now.
  @objc private func filesDidChange(_ notification: Notification) {
    let folders = notification.userInfo?[FileOperations.foldersKey] as? Set<URL> ?? []
    let moves = notification.userInfo?[FileOperations.movesKey] as? [URL: URL] ?? [:]
    let selected = (selectedItem as? FileNode)?.url
    for folder in folders {
      guard let node = listedNode(for: folder) else { continue }
      node.reload()
      outlineView.reloadItem(node, reloadChildren: true)
    }
    guard let selected else { return }
    // Where the item selected, or a folder it's in, moved, it's selected where it is now.
    if let (from, to) = moves.first(where: {
      selected.path == $0.key.path || selected.path.hasPrefix($0.key.path + "/")
    }) {
      reveal(URL(filePath: to.path + selected.path.dropFirst(from.path.count)))
    } else if outlineView.row(forItem: listedNode(for: selected)) < 0 {
      // Gone, it's the folder it was in that's selected.
      reveal(selected.deletingLastPathComponent())
    }
  }

  // MARK: Thumbnails and counts

  @objc private func tracksDidChange(_ notification: Notification) {
    let row = outlineView.row(forItem: model.editedItem)
    if row >= 0,
      let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? SourceCell
    {
      cell.badge = library.modifiedTracks.count
    }
    // Their artwork or modified status may have changed.
    let changed = Set((notification.userInfo?[Library.tracksKey] as? [Track] ?? []).map(\.url))
    refreshVisibleFiles { changed.contains($0) }
  }

  @objc private func thumbnailDidMake(_ notification: Notification) {
    guard let track = notification.userInfo?[ArtworkThumbnails.trackKey] as? Track else { return }
    refreshVisibleFiles { $0 == track.url }
  }

  /// Shows the icons and edited indicators of the visible files matching `matches`.
  private func refreshVisibleFiles(where matches: (URL) -> Bool) {
    let rows = outlineView.rows(in: outlineView.visibleRect)
    for row in rows.lowerBound..<rows.upperBound {
      guard let node = outlineView.item(atRow: row) as? FileNode, !node.isDirectory,
        matches(node.url),
        let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileCell
      else { continue }
      configure(cell, for: node)
    }
  }

  private func configure(_ cell: FileCell, for node: FileNode) {
    if cell.textField?.currentEditor() == nil {
      cell.textField?.stringValue =
        node.isRoot
        ? FileManager.default.displayName(atPath: node.url.path) : node.url.lastPathComponent
    }
    cell.textField?.isEditable = !node.isRoot && node.isAvailable
    cell.textField?.delegate = self
    cell.isUnavailable = !node.isAvailable
    cell.toolTip =
      node.isAvailable
      ? node.url.path
      : "AudioTag can’t reach “\(node.url.path)”. Remove it, and add it again if it was moved."
    if node.isDirectory {
      cell.isEdited = false
      cell.setIcon(
        thumbnail: nil,
        symbol: node.isAvailable ? "folder" : "exclamationmark.triangle.fill")
    } else {
      let track = library.track(for: node.url)
      cell.isEdited = track.isModified
      cell.setIcon(
        thumbnail: thumbnails.image(for: track),
        symbol: node.isVideo ? "film" : "music.note")
    }
  }

  // MARK: Managing files

  /// The nodes a command acts on: the row clicked, or else the one selected.
  private var targetNode: FileNode? {
    let row = outlineView.clickedRow >= 0 ? outlineView.clickedRow : outlineView.selectedRow
    return outlineView.item(atRow: row) as? FileNode
  }

  /// Begins renaming the file or folder selected, as Return does; returns whether it could.
  @discardableResult
  private func renameSelection() -> Bool {
    guard let node = selectedItem as? FileNode, !node.isRoot, node.isAvailable else { return false }
    let row = outlineView.row(forItem: node)
    outlineView.editColumn(0, row: row, with: nil, select: true)
    return true
  }

  @objc func renameItem(_ sender: Any?) {
    if let node = targetNode, outlineView.selectedRow != outlineView.row(forItem: node) {
      select(item: node)
    }
    renameSelection()
  }

  @objc func newFolder(_ sender: Any?) {
    let node = targetNode
    guard
      let folder = node.map({ $0.isDirectory ? $0.url : $0.url.deletingLastPathComponent() })
        ?? selectedFolder
    else { return }
    fileOperations.perform(in: view.window) {
      let made = try fileOperations.makeFolder(in: folder, undoManager: view.window?.undoManager)
      reveal(made)
      renameSelection()
    }
  }

  @objc func moveToTrash(_ sender: Any?) {
    guard let node = targetNode, !node.isRoot else { return }
    let window = view.window
    Task { await fileOperations.trash([node.url], from: window) }
  }

  @objc private func showInFinder(_ sender: Any?) {
    guard let node = targetNode else { return }
    NSWorkspace.shared.activateFileViewerSelecting([node.url])
  }

  @objc private func removeFolder(_ sender: Any?) {
    guard let node = targetNode, node.isRoot else { return }
    onRemoveFolder?(node.url)
  }

  @objc private func clearOpenedFiles(_ sender: Any?) {
    onClearOpenedFiles?()
  }

  @objc func delete(_ sender: Any?) {
    _ = deleteSelection()
  }

  @discardableResult
  private func deleteSelection() -> Bool {
    switch selectedItem {
    case let item as SidebarModel.SourceItem where item.source == .openedFiles:
      onClearOpenedFiles?()
      return true
    case let node as FileNode where node.isRoot:
      onRemoveFolder?(node.url)
      return true
    default:
      return false
    }
  }
}

extension SidebarViewController: NSMenuItemValidation {
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    let node = targetNode
    switch menuItem.action {
    case #selector(renameItem(_:)), #selector(moveToTrash(_:)):
      return node.map { !$0.isRoot && $0.isAvailable } ?? false
    case #selector(newFolder(_:)):
      return node?.isAvailable ?? false
    case #selector(clearOpenedFiles(_:)):
      return !sources.files.isEmpty
    case #selector(NSText.delete(_:)):
      switch selectedItem {
      case let item as SidebarModel.SourceItem: return item.source == .openedFiles
      case let node as FileNode: return node.isRoot
      default: return false
      }
    default:
      return true
    }
  }
}

// MARK: Renaming

extension SidebarViewController: NSTextFieldDelegate {
  /// Selects a file's name but for its extension, as the Finder does.
  func controlTextDidBeginEditing(_ notification: Notification) {
    guard let textField = notification.object as? NSTextField,
      let editor = textField.currentEditor(),
      let node = outlineView.item(atRow: outlineView.row(for: textField)) as? FileNode,
      !node.isDirectory, !node.url.pathExtension.isEmpty
    else { return }
    let name = textField.stringValue as NSString
    editor.selectedRange = NSRange(location: 0, length: name.deletingPathExtension.utf16.count)
  }

  func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
    guard selector == #selector(NSResponder.cancelOperation(_:)),
      let textField = control as? NSTextField
    else { return false }
    let row = outlineView.row(for: textField)
    textField.abortEditing()
    if let node = outlineView.item(atRow: row) as? FileNode,
      let cell = outlineView.view(atColumn: 0, row: row, makeIfNecessary: false) as? FileCell
    {
      configure(cell, for: node)
    }
    view.window?.makeFirstResponder(outlineView)
    return true
  }

  func controlTextDidEndEditing(_ notification: Notification) {
    guard let textField = notification.object as? NSTextField,
      let node = outlineView.item(atRow: outlineView.row(for: textField)) as? FileNode,
      textField.stringValue != node.url.lastPathComponent
    else { return }
    let name = textField.stringValue
    // Shown as it was, until it's renamed, which lists the folder afresh.
    textField.stringValue = node.url.lastPathComponent
    fileOperations.perform(in: view.window) {
      try fileOperations.rename(node.url, to: name, undoManager: view.window?.undoManager)
    }
  }
}

// MARK: Data source

extension SidebarViewController: NSOutlineViewDataSource {
  func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
    model.numberOfChildren(of: item)
  }

  func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
    model.child(index, of: item)
  }

  func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
    model.isExpandable(item)
  }

  func outlineView(_ outlineView: NSOutlineView, persistentObjectForItem item: Any?) -> Any? {
    model.persistentObject(for: item)
  }

  func outlineView(_ outlineView: NSOutlineView, itemForPersistentObject object: Any) -> Any? {
    model.item(forPersistentObject: object)
  }

  func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> (
    any NSPasteboardWriting
  )? {
    (item as? FileNode)?.url as NSURL?
  }

  /// Files and folders dragged from the sidebar, or the track list, are moved into the folder
  /// they're dropped on, or the one the file they're dropped on is in; folders and audio files
  /// dragged from elsewhere, as from the Finder, are opened in the app.
  func outlineView(
    _ outlineView: NSOutlineView, validateDrop info: any NSDraggingInfo, proposedItem item: Any?,
    proposedChildIndex index: Int
  ) -> NSDragOperation {
    let urls = Self.fileURLs(on: info.draggingPasteboard)
    guard !urls.isEmpty else { return [] }
    if isFromThisWindow(info) {
      guard let folder = model.dropFolder(for: item), model.canMove(urls, into: folder) else {
        return []
      }
      outlineView.setDropItem(folder, dropChildIndex: NSOutlineViewDropOnItemIndex)
      return .move
    }
    guard SidebarModel.isSupportedExternalDrop(urls) else { return [] }
    outlineView.setDropItem(nil, dropChildIndex: NSOutlineViewDropOnItemIndex)
    return .copy
  }

  func outlineView(
    _ outlineView: NSOutlineView, acceptDrop info: any NSDraggingInfo, item: Any?,
    childIndex index: Int
  ) -> Bool {
    let urls = Self.fileURLs(on: info.draggingPasteboard)
    if isFromThisWindow(info) {
      guard let folder = model.dropFolder(for: item) else { return false }
      fileOperations.perform(in: view.window) {
        try fileOperations.move(urls, into: folder.url, undoManager: view.window?.undoManager)
      }
      return true
    }
    guard SidebarModel.isSupportedExternalDrop(urls) else { return false }
    onOpen?(urls)
    return true
  }

  private func isFromThisWindow(_ info: any NSDraggingInfo) -> Bool {
    (info.draggingSource as? NSView)?.window === view.window
  }

  private static func fileURLs(on pasteboard: NSPasteboard) -> [URL] {
    let urls = pasteboard.readObjects(
      forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
    return (urls as? [URL] ?? []).map(\.standardizedFileURL)
  }
}

// MARK: Delegate

extension SidebarViewController: NSOutlineViewDelegate {
  func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool {
    model.isGroupItem(item)
  }

  func outlineView(_ outlineView: NSOutlineView, shouldSelectItem item: Any) -> Bool {
    model.isSelectable(item)
  }

  func outlineView(_ outlineView: NSOutlineView, heightOfRowByItem item: Any) -> CGFloat {
    switch item {
    case is SidebarModel.SectionItem: 22
    case is SidebarModel.PlaceholderItem: 24
    default: 26
    }
  }

  func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any)
    -> NSView?
  {
    switch item {
    case let section as SidebarModel.SectionItem:
      let identifier = NSUserInterfaceItemIdentifier("Header")
      let cell =
        outlineView.makeView(withIdentifier: identifier, owner: nil) as? SectionHeaderCell
        ?? SectionHeaderCell(identifier: identifier)
      cell.textField?.stringValue = section.title
      return cell
    case let placeholder as SidebarModel.PlaceholderItem:
      let identifier = NSUserInterfaceItemIdentifier("Placeholder")
      let cell =
        outlineView.makeView(withIdentifier: identifier, owner: nil) as? PlaceholderCell
        ?? PlaceholderCell(identifier: identifier)
      cell.textField?.stringValue = placeholder.message
      return cell
    case let node as FileNode:
      let identifier = NSUserInterfaceItemIdentifier("File")
      let cell =
        outlineView.makeView(withIdentifier: identifier, owner: nil) as? FileCell
        ?? FileCell(identifier: identifier)
      configure(cell, for: node)
      return cell
    case let item as SidebarModel.SourceItem:
      let identifier = NSUserInterfaceItemIdentifier("Source")
      let cell =
        outlineView.makeView(withIdentifier: identifier, owner: nil) as? SourceCell
        ?? SourceCell(identifier: identifier)
      cell.textField?.stringValue = item.source.title
      cell.imageView?.image = NSImage(
        systemSymbolName: item.source.symbolName, accessibilityDescription: nil)
      switch item.source {
      case .allFiles, .folder:
        cell.clearAction()
        cell.badge = 0
      case .edited:
        cell.clearAction()
        cell.badge = library.modifiedTracks.count
      case .openedFiles:
        cell.badge = sources.files.count
        cell.setAction(symbol: "xmark.circle.fill", toolTip: "Clear Opened Files") { [weak self] in
          self?.onClearOpenedFiles?()
        }
      }
      return cell
    default:
      return nil
    }
  }

  func outlineViewSelectionDidChange(_ notification: Notification) {
    guard !isFollowingTrackList else { return }
    model.saveSelection(selectedItem)
    let node = selectedItem as? FileNode
    onSelect?(selectedSource, node.flatMap { $0.isDirectory ? nil : $0.url })
  }
}

// MARK: Contextual menu

extension SidebarViewController: NSMenuDelegate {
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    let clickedItem = outlineView.item(atRow: outlineView.clickedRow)
    if let item = clickedItem as? SidebarModel.SourceItem, item.source == .openedFiles {
      menu.addItem(
        withTitle: "Clear Opened Files", action: #selector(clearOpenedFiles(_:)),
        keyEquivalent: ""
      ).target = self
      return
    }
    guard let node = clickedItem as? FileNode else { return }
    func add(_ title: String, _ action: Selector) {
      menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
    }
    add("Show in Finder", #selector(showInFinder(_:)))
    guard node.isAvailable else {
      menu.addItem(.separator())
      add("Remove from Sidebar", #selector(removeFolder(_:)))
      return
    }
    if node.isDirectory { add("New Folder", #selector(newFolder(_:))) }
    if !node.isRoot { add("Rename", #selector(renameItem(_:))) }
    menu.addItem(.separator())
    if node.isRoot {
      add("Remove from Sidebar", #selector(removeFolder(_:)))
    } else {
      add("Move to Trash", #selector(moveToTrash(_:)))
    }
  }
}
