//
//  MainSplitViewController.swift
//  AudioTag
//
//  Created by foyoodo on 21/10/2026.
//

import AppKit

/// The sources of tracks in a sidebar, the selected source's tracks, and an inspector of the
/// tracks selected.
final class MainSplitViewController: NSSplitViewController {
  private let library: Library
  private let sources: Sources
  private let fileOperations: FileOperations
  let sidebar: SidebarViewController
  let trackList: TrackListViewController
  let inspector: InspectorViewController

  /// Told of the source shown.
  var onSourceChange: ((TrackSource?) -> Void)?
  /// Told of the status line to show.
  var onStatusChange: ((String) -> Void)?
  /// Asks whether to proceed when removing sources that contain unsaved edits.
  var onConfirmRemoval: (([Track]) async -> Bool)?

  init(library: Library, sources: Sources) {
    self.library = library
    self.sources = sources
    fileOperations = FileOperations(library: library, sources: sources)
    sidebar = SidebarViewController(
      library: library, sources: sources, fileOperations: fileOperations,
      thumbnails: ArtworkThumbnails(pointSize: FileCell.iconSize))
    trackList = TrackListViewController(
      library: library, sources: sources, fileOperations: fileOperations)
    inspector = InspectorViewController(library: library)
    super.init(nibName: nil, bundle: nil)

    sidebar.onSelect = { [weak self] source, file in
      guard let self else { return }
      trackList.show(source)
      // A file is shown in its folder, selected.
      if let file { trackList.select([file]) }
      onSourceChange?(source)
    }
    sidebar.onRemoveFolder = { [weak self] url in
      Task { await self?.removeFolder(url) }
    }
    sidebar.onClearOpenedFiles = { [weak self] in
      Task { await self?.clearOpenedFiles() }
    }
    sidebar.onOpen = { [weak self] urls in
      self?.open(urls)
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(filesDidChange), name: FileOperations.didChangeNotification,
      object: fileOperations)
    trackList.onSelectionChange = { [weak self] tracks in
      guard let self else { return }
      inspector.tracks = tracks
      library.unloadPictures(except: tracks)
      if tracks.count == 1 { sidebar.follow(tracks[0].url) }
    }
    trackList.onStatusChange = { [weak self] status in
      self?.onStatusChange?(status)
    }
    trackList.onOpen = { [weak self] urls in
      self?.open(urls)
    }
    trackList.onRemoveOpenedFiles = { [weak self] urls in
      Task { await self?.removeOpenedFiles(urls) }
    }
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func viewDidLoad() {
    let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
    sidebarItem.minimumThickness = 160
    sidebarItem.maximumThickness = 360

    let trackListItem = NSSplitViewItem(contentListWithViewController: trackList)
    trackListItem.minimumThickness = 360

    let inspectorItem = NSSplitViewItem(inspectorWithViewController: inspector)
    inspectorItem.minimumThickness = 280
    inspectorItem.maximumThickness = 480
    inspectorItem.canCollapse = true

    for item in [sidebarItem, trackListItem, inspectorItem] {
      addSplitViewItem(item)
    }
    splitView.autosaveName = "Main"
    super.viewDidLoad()
  }

  /// Shows folders and audio files the user gave, which are kept to be reached again: a
  /// folder in the sidebar, selected; files in the folder of the sidebar that holds them, or
  /// else among the files opened on their own.
  func open(_ urls: [URL]) {
    var folders: [URL] = []
    var files: [URL] = []
    for url in urls.map(\.standardizedFileURL) {
      if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
        folders.append(url)
      } else if Library.fileExtensions.contains(url.pathExtension.lowercased()) {
        files.append(url)
      }
    }
    sources.add(folders + files)
    if let folder = folders.first {
      sidebar.select(.folder(folder))
    } else if let file = files.first {
      let folder = file.deletingLastPathComponent()
      sidebar.select(sources.folder(containing: folder) != nil ? .folder(folder) : .openedFiles)
      trackList.select(files)
    }
  }

  /// Lists the source's files afresh, as they were moved, renamed or trashed.
  @objc private func filesDidChange() {
    trackList.show(trackList.source, reloading: true)
  }

  /// Makes a folder in the folder selected in the sidebar, or the selected file's, whatever has
  /// the focus.
  @objc func newFolder(_ sender: Any?) {
    sidebar.newFolder(sender)
  }

  @objc func removeFromOpenedFiles(_ sender: Any?) {
    Task { await removeOpenedFiles(trackList.selectedTracks.map(\.url)) }
  }

  @objc func clearOpenedFiles(_ sender: Any?) {
    Task { await clearOpenedFiles() }
  }

  func removeOpenedFiles(_ urls: [URL]) async {
    let targets = urls.map(\.standardizedFileURL).filter { sources.containsFile($0) }
    guard !targets.isEmpty else { return }
    let affected = library.knownTracks(at: targets)
    guard await onConfirmRemoval?(affected) ?? true else { return }
    sources.removeFiles(at: targets)
    library.forget(targets)
  }

  func clearOpenedFiles() async {
    await removeOpenedFiles(sources.files.map(\.url))
  }

  func removeFolder(_ url: URL) async {
    let url = url.standardizedFileURL
    let otherFolders = sources.folders.filter { $0.isAvailable && $0.url != url }.map(\.url)
    let leaving = library.knownTracks(at: [url]).filter { track in
      let path = track.url.path
      return !otherFolders.contains { path == $0.path || path.hasPrefix($0.path + "/") }
    }
    guard await onConfirmRemoval?(leaving) ?? true else { return }
    sources.remove(url)
    library.forget(leaving.map(\.url))
  }
}

extension MainSplitViewController: NSMenuItemValidation {
  func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
    switch menuItem.action {
    case #selector(newFolder(_:)):
      sidebar.selectedFolder != nil
    case #selector(removeFromOpenedFiles(_:)):
      trackList.selectedTracks.contains { sources.containsFile($0.url) }
    case #selector(clearOpenedFiles(_:)):
      !sources.files.isEmpty
    default:
      true
    }
  }
}
