//
//  AudioTagTests.swift
//  AudioTag
//
//  Created by foyoodo on 21/10/2026.
//

import AppKit
import Foundation
import TagLib
import Testing

@testable import AudioTag

@Suite("Tag fields")
struct TagFieldTests {
  @Test("Text fields show every value of their key, and set one")
  func text() {
    var tags: Tags = ["ARTIST": ["YOASOBI", "Ayase"]]
    #expect(TagField.artist.value(in: tags) == "YOASOBI; Ayase")
    TagField.artist.set("Ikura", in: &tags)
    #expect(tags["ARTIST"] == ["Ikura"])
    TagField.artist.set("", in: &tags)
    #expect(tags.values.isEmpty)
  }

  @Test("Numeric fields keep only positive numbers")
  func numbers() {
    var tags: Tags = ["TRACKNUMBER": ["3/12"]]
    #expect(TagField.trackNumber.value(in: tags) == "3")
    #expect(TagField.trackCount.value(in: tags) == "12")
    TagField.trackNumber.set(" 4 ", in: &tags)
    #expect(tags["TRACKNUMBER"] == ["4/12"])
    TagField.trackCount.set("none", in: &tags)
    #expect(tags["TRACKNUMBER"] == ["4"])
  }

  @Test("Positions are shown and edited as a number and a count")
  func positions() {
    var tags: Tags = ["DISCNUMBER": ["1"], "DISCTOTAL": ["2"]]
    #expect(Position.disc.value(in: tags) == "1/2")
    Position.disc.set("2", in: &tags)
    #expect(tags["DISCNUMBER"] == ["2"])
    #expect(tags["DISCTOTAL"] == ["2"])
    Position.disc.set("1/3", in: &tags)
    #expect(Position.disc.value(in: tags) == "1/3")
    Position.track.set("5/", in: &tags)
    #expect(tags["TRACKNUMBER"] == ["5"])
  }
}

@Suite("Editing in the track list")
struct CellNavigationTests {
  /// Columns 2, 3 and 5 can be edited; row 2 can't.
  let navigation = CellNavigation(editableColumns: [2, 3, 5], rowCount: 4, isEditable: { $0 != 2 })

  @Test("Return goes to the same field of the next row, Shift-Return of the one before")
  func rows() {
    #expect(navigation.cell(from: .init(row: 0, column: 3), rows: 1) == .init(row: 1, column: 3))
    #expect(navigation.cell(from: .init(row: 3, column: 3), rows: -1) == .init(row: 1, column: 3))
    #expect(navigation.cell(from: .init(row: 3, column: 3), rows: 1) == nil)
    #expect(navigation.cell(from: .init(row: 0, column: 3), rows: -1) == nil)
  }

  @Test("Rows that can't be edited are passed over")
  func passesOver() {
    #expect(navigation.cell(from: .init(row: 1, column: 5), rows: 1) == .init(row: 3, column: 5))
    #expect(navigation.cell(from: .init(row: 1, column: 5), fields: 1) == .init(row: 3, column: 2))
  }

  @Test("Tab goes through the fields shown, on into the next row and the one before")
  func fields() {
    #expect(navigation.cell(from: .init(row: 0, column: 2), fields: 1) == .init(row: 0, column: 3))
    #expect(navigation.cell(from: .init(row: 0, column: 3), fields: 1) == .init(row: 0, column: 5))
    #expect(navigation.cell(from: .init(row: 0, column: 5), fields: 1) == .init(row: 1, column: 2))
    #expect(navigation.cell(from: .init(row: 1, column: 2), fields: -1) == .init(row: 0, column: 5))
    #expect(navigation.cell(from: .init(row: 3, column: 5), fields: 1) == nil)
    #expect(navigation.cell(from: .init(row: 0, column: 2), fields: -1) == nil)
  }

  @Test("A column that can't be edited leads nowhere")
  func uneditableColumn() {
    #expect(navigation.cell(from: .init(row: 0, column: 4), rows: 1) == nil)
  }
}

@Suite("File operations")
@MainActor
struct FileOperationsTests {
  let folder: URL
  let library = Library()
  let operations: FileOperations
  let undoManager = UndoManager()

  init() throws {
    folder =
      FileManager.default.temporaryDirectory.appending(path: "FileOperationsTests/\(UUID())")
      .standardizedFileURL
    try FileManager.default.createDirectory(
      at: folder.appending(path: "Album"), withIntermediateDirectories: true)
    try Data().write(to: folder.appending(path: "Album/song.mp3"))
    operations = FileOperations(library: library)
    // Every operation its own undoable action, as each event's would be.
    undoManager.groupsByEvent = false
  }

  private func exists(_ path: String) -> Bool {
    FileManager.default.fileExists(atPath: folder.appending(path: path).path)
  }

  private func undoably(_ operation: () throws -> Void) rethrows {
    undoManager.beginUndoGrouping()
    defer { undoManager.endUndoGrouping() }
    try operation()
  }

  @Test("Renaming follows the file with its track, edits and all, and is undone")
  func rename() throws {
    let track = library.track(for: folder.appending(path: "Album/song.mp3"))
    try undoably {
      try operations.rename(track.url, to: "renamed.mp3", undoManager: undoManager)
    }
    #expect(exists("Album/renamed.mp3") && !exists("Album/song.mp3"))
    #expect(track.url.lastPathComponent == "renamed.mp3")
    #expect(library.track(for: folder.appending(path: "Album/renamed.mp3")) === track)

    undoManager.undo()
    #expect(exists("Album/song.mp3") && !exists("Album/renamed.mp3"))
    #expect(track.url.lastPathComponent == "song.mp3")
    undoManager.redo()
    #expect(exists("Album/renamed.mp3"))
  }

  @Test("Names that can't be a file's aren't given")
  func invalidNames() {
    let url = folder.appending(path: "Album/song.mp3")
    for name in ["", "  ", "a/b", ".hidden"] {
      #expect(throws: CocoaError.self) { try operations.rename(url, to: name, undoManager: nil) }
    }
  }

  @Test("Moving a folder moves the tracks of the files in it")
  func move() throws {
    let track = library.track(for: folder.appending(path: "Album/song.mp3"))
    let made = try operations.makeFolder(in: folder, undoManager: nil)
    #expect(made.lastPathComponent == "untitled folder")
    #expect(
      try operations.makeFolder(in: folder, undoManager: nil).lastPathComponent
        == "untitled folder 2")

    try undoably {
      try operations.move([folder.appending(path: "Album")], into: made, undoManager: undoManager)
    }
    #expect(exists("untitled folder/Album/song.mp3"))
    #expect(track.url.path.hasSuffix("untitled folder/Album/song.mp3"))
    undoManager.undo()
    #expect(exists("Album/song.mp3"))
    #expect(track.url.path.hasSuffix("/Album/song.mp3") && !track.url.path.contains("untitled"))
  }

  @Test("Moving onto a file of the same name fails, and moves nothing")
  func moveConflict() throws {
    let other = try operations.makeFolder(in: folder, undoManager: nil)
    try Data().write(to: other.appending(path: "song.mp3"))
    try Data().write(to: folder.appending(path: "Album/other.mp3"))
    #expect(throws: (any Error).self) {
      try operations.move(
        [folder.appending(path: "Album/other.mp3"), folder.appending(path: "Album/song.mp3")],
        into: other, undoManager: nil)
    }
    #expect(exists("Album/other.mp3") && exists("Album/song.mp3"))
  }

  @Test("A folder made is removed again by undoing, while it's empty")
  func makeFolder() throws {
    try undoably { _ = try operations.makeFolder(in: folder, undoManager: undoManager) }
    #expect(exists("untitled folder"))
    undoManager.undo()
    #expect(!exists("untitled folder"))
    undoManager.redo()
    #expect(exists("untitled folder"))
  }

  @Test("Trashing lets go of the tracks, and undoing brings the files back")
  func trash() throws {
    let url = folder.appending(path: "Album/song.mp3")
    let track = library.track(for: url)
    try undoably { try operations.trash([url], undoManager: undoManager) }
    #expect(!exists("Album/song.mp3"))
    #expect(library.track(for: url) !== track)
    undoManager.undo()
    #expect(exists("Album/song.mp3"))
  }

  @Test("Trashing an opened file removes it from Opened Files, and undoing restores it")
  func trashOpenedFile() throws {
    let suiteName = "AudioTagTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let sources = Sources(defaults: defaults)
    let operations = FileOperations(library: library, sources: sources)
    let url = folder.appending(path: "Album/song.mp3").standardizedFileURL
    sources.add([url])
    #expect(sources.containsFile(url))

    try undoably { try operations.trash([url], undoManager: undoManager) }
    #expect(!exists("Album/song.mp3"))
    #expect(!sources.containsFile(url))

    undoManager.undo()
    #expect(exists("Album/song.mp3"))
    #expect(sources.containsFile(url))

    undoManager.redo()
    #expect(!exists("Album/song.mp3"))
    #expect(!sources.containsFile(url))
  }

  @Test("Moving an opened file into a sidebar folder absorbs it, and undoing restores it")
  func moveOpenedFileIntoFolder() throws {
    let suiteName = "AudioTagTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    defer { defaults.removePersistentDomain(forName: suiteName) }
    let sources = Sources(defaults: defaults)
    let operations = FileOperations(library: library, sources: sources)

    let sidebarFolder = try operations.makeFolder(in: folder, undoManager: nil)
    let looseURL = folder.appending(path: "loose.mp3").standardizedFileURL
    try Data().write(to: looseURL)
    sources.add([sidebarFolder, looseURL])
    #expect(sources.folders.count == 1)
    #expect(sources.containsFile(looseURL))

    try undoably {
      try operations.move([looseURL], into: sidebarFolder, undoManager: undoManager)
    }
    let movedURL = sidebarFolder.appending(path: "loose.mp3").standardizedFileURL
    #expect(exists("untitled folder/loose.mp3"))
    #expect(!sources.containsFile(looseURL))
    #expect(!sources.containsFile(movedURL))

    undoManager.undo()
    #expect(exists("loose.mp3"))
    #expect(sources.containsFile(looseURL))
  }
}

@Suite("Sources")
@MainActor
final class SourcesTests {
  private let folder: URL
  private let suiteName = "SourcesTests.\(UUID())"
  private let defaults: UserDefaults

  init() throws {
    folder =
      FileManager.default.temporaryDirectory.appending(path: "SourcesTests/\(UUID())")
      .standardizedFileURL
    try FileManager.default.createDirectory(
      at: folder.appending(path: "Album"), withIntermediateDirectories: true)
    try Data().write(to: folder.appending(path: "Album/a.mp3"))
    try Data().write(to: folder.appending(path: "Album/b.mp3"))
    try Data().write(to: folder.appending(path: "loose.mp3"))
    defaults = UserDefaults(suiteName: suiteName)!
  }

  deinit {
    UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    try? FileManager.default.removeItem(at: folder)
  }

  @Test("Loose files are session-only and legacy persisted file entries are pruned on restore")
  func sessionOnlyFilesAndLegacyPruning() {
    let loose = folder.appending(path: "loose.mp3").standardizedFileURL
    let album = folder.appending(path: "Album").standardizedFileURL

    let sources = Sources(defaults: defaults)
    sources.add([album, loose])
    #expect(sources.folders.count == 1)
    #expect(sources.containsFile(loose))

    let restored = Sources(defaults: defaults)
    restored.restore()
    #expect(restored.folders.map(\.url) == [album])
    #expect(restored.files.isEmpty)

    // Simulate legacy UserDefaults records containing an individually opened file.
    var records = defaults.array(forKey: "Sources") as? [[String: Any]] ?? []
    records.append(["path": loose.path, "isFolder": false])
    defaults.set(records, forKey: "Sources")

    let migrated = Sources(defaults: defaults)
    migrated.restore()
    #expect(migrated.files.isEmpty)
    let persisted = defaults.array(forKey: "Sources") as? [[String: Any]] ?? []
    #expect(persisted.allSatisfy { ($0["isFolder"] as? Bool) == true })
  }

  @Test("Adding a folder absorbs existing loose files inside it and skips future ones")
  func folderAbsorbsLooseFiles() {
    let insideA = folder.appending(path: "Album/a.mp3").standardizedFileURL
    let insideB = folder.appending(path: "Album/b.mp3").standardizedFileURL
    let loose = folder.appending(path: "loose.mp3").standardizedFileURL
    let album = folder.appending(path: "Album").standardizedFileURL

    let sources = Sources(defaults: defaults)
    sources.add([insideA, loose])
    #expect(sources.files.map(\.url) == [insideA, loose])

    sources.add([album])
    #expect(sources.folders.map(\.url) == [album])
    #expect(sources.files.map(\.url) == [loose])

    sources.add([insideB])
    #expect(sources.files.map(\.url) == [loose])
  }

  @Test("Batch file removals leave folders untouched")
  func batchRemoveFiles() {
    let insideA = folder.appending(path: "Album/a.mp3").standardizedFileURL
    let insideB = folder.appending(path: "Album/b.mp3").standardizedFileURL
    let loose = folder.appending(path: "loose.mp3").standardizedFileURL

    let sources = Sources(defaults: defaults)
    sources.add([insideA, insideB, loose])
    #expect(sources.files.count == 3)

    sources.removeFiles(at: [insideA, loose])
    #expect(sources.files.map(\.url) == [insideB])

    sources.add([folder.appending(path: "Album")])
    sources.removeAllFiles()
    #expect(sources.files.isEmpty)
    #expect(sources.folders.count == 1)
  }
}

@Suite("Sidebar")
@MainActor
final class SidebarModelTests {
  private let folder: URL
  private let suiteName = "SidebarModelTests.\(UUID())"
  private let defaults: UserDefaults

  init() throws {
    folder =
      FileManager.default.temporaryDirectory.appending(path: "SidebarModelTests/\(UUID())")
      .standardizedFileURL
    try FileManager.default.createDirectory(
      at: folder.appending(path: "Music/Album"), withIntermediateDirectories: true)
    try Data().write(to: folder.appending(path: "Music/Album/track.mp3"))
    try Data().write(to: folder.appending(path: "loose.mp3"))
    defaults = UserDefaults(suiteName: suiteName)!
  }

  deinit {
    UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    try? FileManager.default.removeItem(at: folder)
  }

  @Test("Source items and empty-folders placeholder reflect current sources")
  func sourceItemsAndPlaceholder() {
    let sources = Sources(defaults: defaults)
    let model = SidebarModel(sources: sources, defaults: defaults)
    model.syncRoots()

    #expect(model.sourceItems.map(\.source) == [.allFiles, .edited])
    #expect(model.numberOfChildren(of: model.foldersSection) == 1)
    let placeholder = model.child(0, of: model.foldersSection)
    #expect(placeholder is SidebarModel.PlaceholderItem)
    #expect(!model.isSelectable(placeholder))
    #expect(!model.isGroupItem(placeholder))

    sources.add([folder.appending(path: "loose.mp3")])
    #expect(model.sourceItems.map(\.source) == [.allFiles, .edited, .openedFiles])

    sources.add([folder.appending(path: "Music")])
    model.syncRoots()
    #expect(model.numberOfChildren(of: model.foldersSection) == 1)
    #expect(model.child(0, of: model.foldersSection) is FileNode)
  }

  @Test("syncRoots reuses existing available nodes and updates when folders change")
  func syncRootsReuse() {
    let sources = Sources(defaults: defaults)
    let model = SidebarModel(sources: sources, defaults: defaults)
    let music = folder.appending(path: "Music").standardizedFileURL
    sources.add([music])
    model.syncRoots()
    let firstNode = model.roots.first
    #expect(firstNode?.url == music)

    model.syncRoots()
    #expect(model.roots.first === firstNode)

    sources.remove(music)
    model.syncRoots()
    #expect(model.roots.isEmpty)
  }

  @Test("Tree lookup finds nested files and only expands when loadedOnly is false")
  func nodeLookup() {
    let sources = Sources(defaults: defaults)
    let model = SidebarModel(sources: sources, defaults: defaults)
    let music = folder.appending(path: "Music").standardizedFileURL
    let album = folder.appending(path: "Music/Album").standardizedFileURL
    let track = folder.appending(path: "Music/Album/track.mp3").standardizedFileURL
    sources.add([music])
    model.syncRoots()

    #expect(model.node(for: track, loadedOnly: true) == nil)

    var expanded: [URL] = []
    let found = model.node(for: track) { expanded.append($0.url) }
    #expect(found?.url == track)
    #expect(expanded == [music, album])
    #expect(model.node(for: track, loadedOnly: true) === found)
  }

  @Test("Persistent objects keep section keys and restore nested nodes")
  func persistentObjects() {
    let sources = Sources(defaults: defaults)
    let model = SidebarModel(sources: sources, defaults: defaults)
    let music = folder.appending(path: "Music").standardizedFileURL
    let track = folder.appending(path: "Music/Album/track.mp3").standardizedFileURL
    sources.add([music])
    model.syncRoots()

    #expect(model.persistentObject(for: model.librarySection) as? String == "Library")
    #expect(model.persistentObject(for: model.foldersSection) as? String == "Folders")
    #expect(model.item(forPersistentObject: "Library") as AnyObject === model.librarySection)
    #expect(model.item(forPersistentObject: "Folders") as AnyObject === model.foldersSection)

    let node = model.node(for: track)
    let key = model.persistentObject(for: node)
    #expect(key as? String == track.path)
    #expect(model.item(forPersistentObject: key!) as AnyObject === node)
  }

  @Test("Drag-and-drop move validation rejects roots, self/descendants, and same-folder drops")
  func dragMoveValidation() throws {
    let sources = Sources(defaults: defaults)
    let model = SidebarModel(sources: sources, defaults: defaults)
    let music = folder.appending(path: "Music").standardizedFileURL
    let other = folder.appending(path: "Music/Other").standardizedFileURL
    try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    sources.add([music])
    model.syncRoots()

    let musicNode = try #require(model.node(for: music))
    let albumNode = try #require(model.node(for: folder.appending(path: "Music/Album")))
    let otherNode = try #require(model.node(for: other))
    let trackURL = folder.appending(path: "Music/Album/track.mp3").standardizedFileURL

    #expect(!model.canMove([music], into: otherNode))
    #expect(!model.canMove([albumNode.url], into: albumNode))
    #expect(!model.canMove([trackURL], into: albumNode))
    #expect(model.canMove([trackURL], into: otherNode))
    #expect(model.dropFolder(for: musicNode) === musicNode)
    let trackNode = try #require(model.node(for: trackURL))
    #expect(model.dropFolder(for: trackNode) === albumNode)
  }

  @Test("Selection persistence round-trips sources and file paths")
  func selectionPersistence() {
    let sources = Sources(defaults: defaults)
    let model = SidebarModel(sources: sources, defaults: defaults)
    let track = folder.appending(path: "Music/Album/track.mp3").standardizedFileURL

    #expect(model.savedSelection() == .source(.allFiles))
    model.saveSelection(model.editedItem)
    #expect(model.savedSelection() == .source(.edited))
    model.saveSelection(model.openedFilesItem)
    #expect(model.savedSelection() == .source(.openedFiles))

    sources.add([folder.appending(path: "Music")])
    model.syncRoots()
    let node = model.node(for: track)
    model.saveSelection(node)
    #expect(model.savedSelection() == .file(track))
  }
}

@Suite("Dates")
struct TagDateTests {
  @Test(
    "Dates are read in the forms they're typed in, and written as ISO 8601 has them",
    arguments: [
      ("2021", "2021"), ("2021-6", "2021-06"), ("2021/6/1", "2021-06-01"),
      ("2021.06.01", "2021-06-01"), ("20210601", "2021-06-01"), ("202106", "2021-06"),
      (" 2021-06-01 8:30 ", "2021-06-01T08:30"), ("2021-06-01T08:30:15Z", "2021-06-01T08:30:15Z"),
      ("2024-02-29", "2024-02-29"),
    ])
  func forms(_ typed: String, written: String) {
    #expect(TagDate(typed)?.text == written)
  }

  @Test(
    "What's no date isn't one",
    arguments: ["", "s", "21", "2021-13", "2023-02-29", "2021-06-01 24:00", "June 2021"])
  func invalid(_ text: String) {
    #expect(TagDate(text) == nil)
  }

  @Test("Dates are ordered by when they are, a year before its months")
  func order() {
    let dates = ["2021-06-01", "2021", "2020-12-31", "2021-06"].compactMap(TagDate.init)
    #expect(dates.sorted().map(\.text) == ["2020-12-31", "2021", "2021-06", "2021-06-01"])
  }

  @Test("Date fields write dates as ISO 8601 has them, show them so, and refuse what isn't one")
  func fields() {
    #expect(TagField.date.normalized("2021/6/1") == "2021-06-01")
    #expect(TagField.date.normalized("") == "")
    #expect(TagField.date.normalized("soon") == nil)
    #expect(TagField.title.normalized("soon") == "soon")
    let tags: Tags = ["DATE": ["2021-06-01 08:30:15"]]
    #expect(TagField.date.value(in: tags) == "2021-06-01T08:30:15")
  }
}

@Suite("Inspector pictures")
@MainActor
final class InspectorPicturesTests {
  private let folder: URL

  init() throws {
    folder =
      FileManager.default.temporaryDirectory.appending(path: "InspectorPicturesTests/\(UUID())")
      .standardizedFileURL
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  }

  deinit {
    try? FileManager.default.removeItem(at: folder)
  }

  private func labelTexts(in view: NSView) -> [String] {
    var result: [String] = []
    if let field = view as? NSTextField { result.append(field.stringValue) }
    for subview in view.subviews { result.append(contentsOf: labelTexts(in: subview)) }
    return result
  }

  @Test("Covers load automatically when a selected unread track finishes reading")
  func loadsCoverAfterInitialRead() async throws {
    let fixture = URL(filePath: #filePath)
      .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .appending(path: "Frameworks/TagLib-Swift/Sources/CTagLib/taglib/tests/data/xing.mp3")
    let url = folder.appending(path: "song.mp3").standardizedFileURL
    try FileManager.default.copyItem(at: fixture, to: url)

    let cover = Picture(
      data: Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3]), mimeType: "image/png")
    try AudioFile(url: url).write(tags: Tags(), pictures: [cover])

    let library = Library()
    let track = library.track(for: url)
    let summary = SummaryViewController(library: library)
    let pictures = PicturesViewController(library: library)
    _ = summary.view
    _ = pictures.view

    summary.tracks = [track]
    pictures.tracks = [track]

    #expect(!labelTexts(in: pictures.view).contains("The files selected have different pictures."))

    await library.read([track])

    for _ in 0..<200 where track.pictures == nil {
      try await Task.sleep(for: .milliseconds(10))
    }

    #expect(track.isRead)
    #expect(track.artwork?.data == cover.data)
    #expect(!labelTexts(in: pictures.view).contains("The files selected have different pictures."))
  }

  @Test("Summary does not show placeholder kind/duration while multiple tracks are unread")
  func unreadMultiSelectionSummary() throws {
    let library = Library()
    let trackA = library.track(for: folder.appending(path: "a.mp3"))
    let trackB = library.track(for: folder.appending(path: "b.mp3"))
    let summary = SummaryViewController(library: library)
    _ = summary.view

    summary.tracks = [trackA, trackB]
    let texts = labelTexts(in: summary.view)
    #expect(!texts.contains(where: { $0.contains("Multiple Kinds") }))
  }
}
