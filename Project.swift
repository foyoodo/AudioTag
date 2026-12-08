import ProjectDescription

let project = Project(
  name: "AudioTag",
  targets: [
    .target(
      name: "AudioTag",
      destinations: .macOS,
      product: .app,
      bundleId: "com.foyoodo.AudioTag",
      deploymentTargets: .macOS("14.0"),
      infoPlist: .extendingDefault(with: [
        // The interface is built in code.
        "NSMainStoryboardFile": "",
        "CFBundleShortVersionString": "$(MARKETING_VERSION)",
        "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)",
        "CFBundleDocumentTypes": [
          [
            "CFBundleTypeName": "Audio File",
            "CFBundleTypeRole": "Editor",
            "LSHandlerRank": "Alternate",
            "LSItemContentTypes": ["public.audio"],
          ]
        ],
      ]),
      buildableFolders: [
        "AudioTag/Sources",
        "AudioTag/Resources",
      ],
      // Sandboxed, AudioTag reaches only the files and folders the user gives it, and keeps
      // them as security-scoped bookmarks to reach them after a relaunch. Online lookup uses
      // the network.
      entitlements: .dictionary([
        "com.apple.security.app-sandbox": true,
        "com.apple.security.files.user-selected.read-write": true,
        "com.apple.security.files.bookmarks.app-scope": true,
        "com.apple.security.network.client": true,
      ]),
      dependencies: [
        .external(name: "TagLib")
      ],
      settings: .settings(base: [
        "SWIFT_VERSION": "6.0",
        // MARKETING_VERSION is the user-facing version and must match a v* git tag.
        // CURRENT_PROJECT_VERSION is CFBundleVersion; increase it by 1 on every release.
        "MARKETING_VERSION": "0.1.1",
        "CURRENT_PROJECT_VERSION": "2",
      ])
    ),
    .target(
      name: "AudioTagTests",
      destinations: .macOS,
      product: .unitTests,
      bundleId: "com.foyoodo.AudioTagTests",
      infoPlist: .default,
      buildableFolders: ["AudioTag/Tests"],
      dependencies: [.target(name: "AudioTag")],
      settings: .settings(base: ["SWIFT_VERSION": "6.0"])
    ),
  ]
)
