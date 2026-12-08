//
//  Sources.swift
//  AudioTag
//
//  Created by foyoodo on 21/10/2026.
//

import Foundation

/// The folders and files the user gave AudioTag, which are all it can reach in its sandbox.
/// Folders are kept as security-scoped bookmarks so they can be reached again after a relaunch;
/// individually opened files are kept for the current session.
@MainActor
final class Sources {
  static let didChangeNotification = Notification.Name("SourcesDidChange")

  /// A folder or file given, and whether it can be reached.
  struct Entry: Equatable {
    let url: URL
    let isFolder: Bool
    /// False where its bookmark couldn't be resolved, as when it was moved to a volume
    /// that's gone, or is no longer readable.
    let isAvailable: Bool
    fileprivate let bookmark: Data?
  }

  private nonisolated static let defaultsKey = "Sources"
  private let defaults: UserDefaults

  private(set) var entries: [Entry] = [] {
    didSet {
      save()
      NotificationCenter.default.post(name: Self.didChangeNotification, object: self)
    }
  }

  init(defaults: UserDefaults = .standard) {
    self.defaults = defaults
  }

  var folders: [Entry] { entries.filter(\.isFolder) }
  var files: [Entry] { entries.filter { !$0.isFolder } }

  func containsFile(_ url: URL) -> Bool {
    let url = url.standardizedFileURL
    return entries.contains { !$0.isFolder && $0.url == url }
  }

  /// Resolves the folder bookmarks kept, and starts reaching what they point to.
  func restore() {
    let saved = defaults.array(forKey: Self.defaultsKey) as? [[String: Any]] ?? []
    var entries: [Entry] = []
    for record in saved {
      guard let path = record["path"] as? String, let isFolder = record["isFolder"] as? Bool,
        isFolder
      else {
        continue
      }
      let fallback = URL(filePath: path, directoryHint: .isDirectory)
      guard let bookmark = record["bookmark"] as? Data else {
        entries.append(Entry(url: fallback, isFolder: true, isAvailable: false, bookmark: nil))
        continue
      }
      var isStale = false
      guard
        let url = try? URL(
          resolvingBookmarkData: bookmark, options: .withSecurityScope,
          bookmarkDataIsStale: &isStale),
        url.startAccessingSecurityScopedResource()
          || FileManager.default.isReadableFile(atPath: url.path)
      else {
        entries.append(
          Entry(url: fallback, isFolder: true, isAvailable: false, bookmark: bookmark))
        continue
      }
      let renewed = isStale ? Self.bookmark(for: url) ?? bookmark : bookmark
      entries.append(
        Entry(
          url: url.standardizedFileURL, isFolder: true, isAvailable: true, bookmark: renewed))
    }
    self.entries = entries
  }

  /// The folder given that is `url` or holds it.
  func folder(containing url: URL) -> URL? {
    let path = url.standardizedFileURL.path
    return folders.first {
      $0.isAvailable && (path == $0.url.path || path.hasPrefix($0.url.path + "/"))
    }?.url
  }

  /// Keeps the folders and files the user just gave, absorbing any loose files that fall inside
  /// a newly added folder and leaving out files already covered by a kept folder.
  func add(_ urls: [URL]) {
    var entries = entries
    let standardized = urls.map(\.standardizedFileURL)
    let folders = standardized.filter {
      (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }
    let files = standardized.filter {
      (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true
    }

    for url in folders {
      guard !entries.contains(where: { $0.url == url }),
        !entries.contains(where: {
          $0.isFolder && $0.isAvailable && url.path.hasPrefix($0.url.path + "/")
        })
      else { continue }
      guard let bookmark = Self.bookmark(for: url) else { continue }
      _ = url.startAccessingSecurityScopedResource()
      entries.removeAll { !$0.isFolder && $0.url.path.hasPrefix(url.path + "/") }
      entries.append(Entry(url: url, isFolder: true, isAvailable: true, bookmark: bookmark))
    }

    for url in files {
      guard !entries.contains(where: { $0.url == url }),
        !entries.contains(where: {
          $0.isFolder && $0.isAvailable && url.path.hasPrefix($0.url.path + "/")
        })
      else { continue }
      entries.append(Entry(url: url, isFolder: false, isAvailable: true, bookmark: nil))
    }

    if entries != self.entries { self.entries = entries }
  }

  func remove(_ url: URL) {
    remove([url])
  }

  func remove(_ urls: [URL]) {
    let targets = Set(urls.map(\.standardizedFileURL))
    guard !targets.isEmpty else { return }
    var changed = false
    for entry in entries where targets.contains(entry.url) {
      changed = true
      if entry.isFolder, entry.isAvailable, entry.bookmark != nil {
        entry.url.stopAccessingSecurityScopedResource()
      }
    }
    guard changed else { return }
    entries.removeAll { targets.contains($0.url) }
  }

  func removeFiles(at urls: [URL]) {
    let targets = Set(urls.map(\.standardizedFileURL))
    guard !targets.isEmpty,
      entries.contains(where: { !$0.isFolder && targets.contains($0.url) })
    else { return }
    entries.removeAll { !$0.isFolder && targets.contains($0.url) }
  }

  func removeAllFiles() {
    guard entries.contains(where: { !$0.isFolder }) else { return }
    entries.removeAll { !$0.isFolder }
  }

  private func save() {
    let records: [[String: Any]] = entries.filter(\.isFolder).map { entry in
      var record: [String: Any] = ["path": entry.url.path, "isFolder": true]
      record["bookmark"] = entry.bookmark
      return record
    }
    defaults.set(records, forKey: Self.defaultsKey)
  }

  private static func bookmark(for url: URL) -> Data? {
    try? url.bookmarkData(
      options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
  }
}
