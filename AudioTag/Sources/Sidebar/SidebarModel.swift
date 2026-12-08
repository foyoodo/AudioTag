//
//  SidebarModel.swift
//  AudioTag
//
//  Created by foyoodo on 21/10/2026.
//

import Foundation

/// Owns the sidebar's outline items, root folder nodes, persistence, and drag-and-drop rules.
@MainActor
final class SidebarModel {
  enum Section: String, CaseIterable {
    case library = "Library"
    case folders = "Folders"
  }

  @MainActor
  final class SectionItem {
    let section: Section

    var title: String { section.rawValue }

    init(_ section: Section) {
      self.section = section
    }
  }

  @MainActor
  final class SourceItem {
    let source: TrackSource

    init(_ source: TrackSource) {
      self.source = source
    }
  }

  @MainActor
  final class PlaceholderItem {
    let message: String

    init(_ message: String) {
      self.message = message
    }
  }

  enum SavedSelection: Equatable {
    case source(TrackSource)
    case file(URL)
  }

  private static let selectionKey = "SelectedSource"

  private let sources: Sources
  private let defaults: UserDefaults

  let librarySection = SectionItem(.library)
  let foldersSection = SectionItem(.folders)
  var sections: [SectionItem] { [librarySection, foldersSection] }

  let allFilesItem = SourceItem(.allFiles)
  let editedItem = SourceItem(.edited)
  let openedFilesItem = SourceItem(.openedFiles)
  let emptyFoldersItem = PlaceholderItem("Drop folders here")

  private(set) var roots: [FileNode] = []

  /// The library's sources: Opened Files only where there are some.
  var sourceItems: [SourceItem] {
    sources.files.isEmpty
      ? [allFilesItem, editedItem] : [allFilesItem, editedItem, openedFilesItem]
  }

  init(sources: Sources, defaults: UserDefaults = .standard) {
    self.sources = sources
    self.defaults = defaults
  }

  // MARK: Outline data

  func numberOfChildren(of item: Any?) -> Int {
    switch item {
    case nil: sections.count
    case let section as SectionItem:
      section.section == .library ? sourceItems.count : max(roots.count, 1)
    case let node as FileNode: node.children.count
    default: 0
    }
  }

  func child(_ index: Int, of item: Any?) -> Any {
    switch item {
    case nil: return sections[index]
    case let section as SectionItem:
      if section.section == .library { return sourceItems[index] }
      return roots.isEmpty ? emptyFoldersItem : roots[index]
    case let node as FileNode: return node.children[index]
    default: fatalError("No children of \(String(describing: item))")
    }
  }

  func isExpandable(_ item: Any) -> Bool {
    switch item {
    case is SectionItem: true
    case let node as FileNode: node.isDirectory && !node.children.isEmpty
    default: false
    }
  }

  func isGroupItem(_ item: Any) -> Bool {
    item is SectionItem
  }

  func isSelectable(_ item: Any) -> Bool {
    !(item is SectionItem) && !(item is PlaceholderItem)
  }

  // MARK: Roots and lookup

  /// Rebuilds `roots` from `sources.folders`, reusing existing available `FileNode` instances.
  func syncRoots() {
    let existing = Dictionary(
      roots.filter(\.isAvailable).map { ($0.url, $0) }, uniquingKeysWith: { first, _ in first })
    roots = sources.folders.map { entry in
      entry.isAvailable
        ? existing[entry.url] ?? FileNode(url: entry.url, isDirectory: true)
        : FileNode(url: entry.url, isDirectory: true, isAvailable: false)
    }
  }

  /// Finds the `FileNode` for `url`, expanding intermediate directories unless `loadedOnly` is true.
  func node(for url: URL, loadedOnly: Bool = false, onExpand: ((FileNode) -> Void)? = nil)
    -> FileNode?
  {
    let url = url.standardizedFileURL
    let root: FileNode? =
      if loadedOnly {
        roots.first { url == $0.url || url.path.hasPrefix($0.url.path + "/") }
      } else {
        sources.folder(containing: url).flatMap { folderURL in
          roots.first { $0.url == folderURL }
        }
      }
    return root?.descendant(for: url, loadedOnly: loadedOnly, onExpand: onExpand)
  }

  // MARK: Persistence

  func persistentObject(for item: Any?) -> Any? {
    switch item {
    case let section as SectionItem: section.title
    case let node as FileNode: node.url.path
    default: nil
    }
  }

  func item(forPersistentObject object: Any) -> Any? {
    guard let value = object as? String else { return nil }
    if let section = Section(rawValue: value) {
      return section == .library ? librarySection : foldersSection
    }
    let url = URL(filePath: value).standardizedFileURL
    return node(for: url)
  }

  func saveSelection(_ item: Any?) {
    let value: String? =
      switch item {
      case let item as SourceItem:
        switch item.source {
        case .allFiles: "allFiles"
        case .edited: "edited"
        case .openedFiles: "openedFiles"
        case .folder(let url): url.path
        }
      case let node as FileNode: node.url.path
      default: nil
      }
    defaults.set(value, forKey: Self.selectionKey)
  }

  func savedSelection() -> SavedSelection {
    switch defaults.string(forKey: Self.selectionKey) {
    case "allFiles", nil: .source(.allFiles)
    case "edited": .source(.edited)
    case "openedFiles": .source(.openedFiles)
    case let path?: .file(URL(filePath: path))
    }
  }

  // MARK: Drag and drop

  /// The folder what's dropped on `item` goes in: the folder, or the one the file is in.
  func dropFolder(for item: Any?) -> FileNode? {
    guard let node = item as? FileNode, node.isAvailable else { return nil }
    return node.isDirectory ? node : node.parent
  }

  /// Whether the files and folders can be moved into `folder`: none is a folder of the
  /// sidebar's own, none is the folder or a folder it's in, and not all are in it already.
  func canMove(_ urls: [URL], into folder: FileNode) -> Bool {
    let rootPaths = Set(roots.map(\.url.path))
    let folderPath = folder.url.path
    return
      urls.allSatisfy { url in
        let path = url.standardizedFileURL.path
        return !rootPaths.contains(path) && folderPath != path
          && !folderPath.hasPrefix(path + "/")
      }
      && urls.contains { $0.deletingLastPathComponent().standardizedFileURL.path != folderPath }
  }

  static func isSupportedExternalDrop(_ urls: [URL]) -> Bool {
    urls.contains { url in
      (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        || Library.fileExtensions.contains(url.pathExtension.lowercased())
    }
  }
}
