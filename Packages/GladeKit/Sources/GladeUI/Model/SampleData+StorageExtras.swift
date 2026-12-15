import Foundation
import GladeKit

/// Made-up sets of copies, photos, add-ons and updates for screenshots. Every name and
/// path is invented; pictures are drawn by `SamplePicture`, never read from the disk.
extension SampleData {
  private typealias File = (path: String, megabytes: Double, daysAgo: Double, width: Int?, height: Int?, score: Double?, app: String?)

  private static func set(
    rule: String, category: StorageCategory, title: String, detail: String, files: [File], keeps: Bool, note: String
  ) -> Finding {
    let home = NSHomeDirectory()
    let day: TimeInterval = 86_400
    let copies = files.enumerated().map { index, file in
      let date = Date().addingTimeInterval(-file.daysAgo * day)
      return DuplicateCopy(
        path: home + "/" + file.path, bytes: Int64(file.megabytes * 1e6), length: Int64(file.megabytes * 1e6),
        modified: date, created: date, isDefaultKeeper: keeps && index == 0, managedBy: file.app,
        pixelWidth: file.width, pixelHeight: file.height, score: file.score
      )
    }
    let own = copies.filter { $0.managedBy == nil }
    let going = keeps ? Array(own.dropFirst()) : own
    var finding = Finding(
      id: Finding.makeID(rule: rule, path: copies[0].path), ruleID: rule, category: category, title: title, detail: detail,
      paths: going.map(\.path), bytes: going.reduce(0) { $0 + $1.bytes }, fileCount: going.count,
      lastUsed: copies.map(\.modified).max(), recovery: .permanent, risk: .personal, method: .trash,
      evidence: (keeps ? ["Keeps \(Redactor.tilde(copies[0].path))."] : []) + [note],
      keeps: keeps ? copies[0].path : nil, autoLevel: nil
    )
    finding.duplicateCopies = copies
    return finding
  }

  /// What apps that are gone left behind, for the Leftovers list.
  static func sampleLeftovers() -> [Finding] {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    func leftovers(_ name: String, _ identifier: String, megabytes: Double, daysAgo: Double, folders: [String]) -> Finding {
      Finding(
        id: Finding.makeID(rule: "leftovers.app", path: identifier),
        ruleID: "leftovers.app", category: .appLeftovers, title: "\(name) leftovers",
        detail: "Settings, caches and data from an app that’s no longer installed. Reinstalling the app starts fresh; this can’t be brought back once the Trash is emptied.",
        paths: folders.map { "\(home)/Library/\($0)/\(identifier)" },
        bytes: Int64(megabytes * 1_000_000), fileCount: Int(megabytes * 6),
        lastUsed: Date().addingTimeInterval(-daysAgo * 86_400),
        recovery: .permanent, risk: .caution, owner: Owner(name, bundleIDs: [identifier]),
        method: .trash,
        evidence: ["If the app lives on another disk, or you plan to reinstall it, keep this."],
        autoLevel: nil, idleDaysRequired: 0
      )
    }
    return [
      leftovers("Tidewater Notes", "com.example.tidewater-notes", megabytes: 1840, daysAgo: 310, folders: ["Application Support", "Caches", "Containers"]),
      leftovers("Sketchbook Preview", "com.example.sketchbook-preview", megabytes: 412, daysAgo: 96, folders: ["Application Support", "Preferences"]),
      leftovers("Harbour Radio", "com.example.harbour-radio", megabytes: 38, daysAgo: 540, folders: ["Caches"]),
    ]
  }

  static func sampleCopySets() -> [Finding] {
    let identical = "Every byte is the same, checked on this Mac."
    func duplicate(_ name: String, _ files: [File]) -> Finding {
      set(
        rule: DuplicateScanner.ruleID, category: .duplicates, title: "\(name) – \(files.count) copies",
        detail: "Identical copies of the same file. Removing the extra \(files.count == 2 ? "copy" : "copies") keeps ~/\(files[0].path); what’s removed can’t be brought back once the Trash is emptied.",
        files: files, keeps: true, note: identical
      )
    }
    func alike(_ name: String, _ files: [File]) -> Finding {
      set(
        rule: SimilarPhotoScanner.similarRule, category: .similarPhotos, title: "\(name) – \(files.count) alike",
        detail: "Photos that look almost the same. The best one stays; the others you choose go to the Trash.",
        files: files, keeps: true, note: "They look almost the same, compared on this Mac. They are not identical files."
      )
    }
    func burst(_ name: String, _ files: [File]) -> Finding {
      set(
        rule: SimilarPhotoScanner.burstRule, category: .similarPhotos, title: "Burst of \(files.count) – \(name)",
        detail: "Photos taken in one burst. The best shot stays; the others you choose go to the Trash.",
        files: files, keeps: true, note: "Taken within seconds of each other and nearly alike, compared on this Mac."
      )
    }
    func screenshots(_ month: String, daysAgo: Double, _ names: [(String, Double)]) -> Finding {
      set(
        rule: SimilarPhotoScanner.screenshotRule, category: .screenshots,
        title: "\(month) – \(names.count) screenshots",
        detail: "Screenshots more than 90 days old. The ones you choose go to the Trash.",
        files: names.enumerated().map { index, entry in
          ("Desktop/\(entry.0)", entry.1, daysAgo + Double(index) * 2.5, 3024, 1964, nil, nil)
        },
        keeps: false, note: "Named or marked by macOS as screenshots, taken in \(month)."
      )
    }
    return [
      duplicate("holiday-2025.mov", [
        ("Movies/Holiday/holiday-2025.mov", 1150, 200, nil, nil, nil, nil),
        ("Downloads/holiday-2025 copy.mov", 1150, 180, nil, nil, nil, nil),
        ("Desktop/holiday-2025.mov", 1150, 120, nil, nil, nil, nil),
      ]),
      duplicate("Lantern-press-kit.zip", [
        ("Documents/Press/Lantern-press-kit.zip", 412, 64, nil, nil, nil, nil),
        ("Downloads/Lantern-press-kit (1).zip", 412, 61, nil, nil, nil, nil),
      ]),
      duplicate("IMG_2291.heic", [
        ("Pictures/Lisbon/IMG_2291.heic", 3.8, 240, 4032, 3024, nil, nil),
        ("Downloads/IMG_2291.heic", 3.8, 236, 4032, 3024, nil, nil),
      ]),
      alike("IMG_2304.heic", [
        ("Pictures/Lisbon/IMG_2304.heic", 4.6, 239, 4032, 3024, 0.82, nil),
        ("Pictures/Lisbon/IMG_2305.heic", 4.4, 239, 4032, 3024, 0.71, nil),
        ("Pictures/Lisbon/IMG_2306.heic", 4.5, 239, 4032, 3024, 0.64, nil),
        ("Downloads/IMG_2304 edited.jpg", 2.1, 230, 3024, 2268, 0.6, nil),
      ]),
      alike("harbour-sunrise.jpg", [
        ("Pictures/Exports/harbour-sunrise.jpg", 6.2, 96, 5472, 3648, 0.77, nil),
        ("Pictures/Exports/harbour-sunrise-2.jpg", 5.9, 96, 5472, 3648, 0.69, nil),
        ("Desktop/harbour-sunrise small.jpg", 1.3, 90, 2048, 1365, 0.66, nil),
      ]),
      burst("IMG_3170.heic", [
        ("Pictures/Garden/IMG_3170.heic", 3.9, 51, 4032, 3024, 0.74, nil),
        ("Pictures/Garden/IMG_3171.heic", 3.9, 51, 4032, 3024, 0.7, nil),
        ("Pictures/Garden/IMG_3172.heic", 4.0, 51, 4032, 3024, 0.58, nil),
        ("Pictures/Garden/IMG_3173.heic", 3.8, 51, 4032, 3024, 0.55, nil),
        ("Pictures/Garden/IMG_3174.heic", 3.9, 51, 4032, 3024, 0.41, nil),
      ]),
      screenshots("March 2026", daysAgo: 262, [
        ("Screenshot 2026-03-27 at 16.02.11.png", 4.1), ("Screenshot 2026-03-24 at 09.41.50.png", 2.6),
        ("Screenshot 2026-03-21 at 11.15.03.png", 5.3), ("Screenshot 2026-03-19 at 18.30.44.png", 1.9),
        ("Screenshot 2026-03-12 at 08.05.27.png", 3.4), ("Screenshot 2026-03-04 at 14.52.09.png", 2.2),
      ]),
      screenshots("June 2026", daysAgo: 170, [
        ("Screenshot 2026-06-28 at 10.11.39.png", 3.7), ("Screenshot 2026-06-20 at 21.47.16.png", 2.9),
        ("Screenshot 2026-06-14 at 12.03.58.png", 4.8), ("Screenshot 2026-06-02 at 07.26.31.png", 1.6),
      ]),
    ]
  }

  static func samplePhotoLibrary() -> [PhotoLibraryGroup] {
    let day: TimeInterval = 86_400
    func items(_ prefix: String, _ count: Int, daysAgo: Double, favourite: Int? = nil, size: (Int, Int) = (4032, 3024)) -> [PhotoLibraryGroup.Item] {
      (0..<count).map { index in
        PhotoLibraryGroup.Item(
          id: "sample-\(prefix)-\(index)", taken: Date().addingTimeInterval(-daysAgo * day - Double(index) * 2),
          pixelWidth: size.0, pixelHeight: size.1, isFavourite: favourite == index
        )
      }
    }
    return [
      PhotoLibraryGroup(id: "sample-alike-coast", kind: .similar, title: "4 photos that look alike", items: items("coast", 4, daysAgo: 33, favourite: 0)),
      PhotoLibraryGroup(id: "sample-alike-table", kind: .similar, title: "3 photos that look alike", items: items("table", 3, daysAgo: 128)),
      PhotoLibraryGroup(id: "sample-burst-dog", kind: .burst, title: "Burst of 6", items: items("dog", 6, daysAgo: 71)),
      PhotoLibraryGroup(
        id: "sample-shots-2026-02", kind: .screenshots, title: "February 2026 – 5 screenshots",
        items: items("shots", 5, daysAgo: 300, size: (1179, 2556))
      ),
    ]
  }

  static func sampleExtensions() -> [ExtensionItem] {
    let home = NSHomeDirectory()
    func megabytes(_ value: Double) -> Int64 { Int64(value * 1e6) }
    return [
      ExtensionItem(id: "com.lanternco.clipper.safari", name: "Lantern Clipper", kind: .safari, detail: "Lantern", scope: .insideApp, enabled: true),
      ExtensionItem(id: "com.harbourapps.reader.safari", name: "Quiet Reader", kind: .safari, detail: "Harbour Reader", scope: .insideApp, enabled: false),
      ExtensionItem(id: "com.lanternco.lantern.share", name: "Save to Lantern", kind: .app, detail: "Share Menu · Lantern", scope: .insideApp, enabled: true),
      ExtensionItem(id: "com.harbourapps.notes.widget", name: "Harbour Notes", kind: .app, detail: "Widget · Harbour Notes", scope: .insideApp, enabled: true),
      ExtensionItem(
        id: home + "/Library/QuickLook/Markdown Peek.qlgenerator", name: "Markdown Peek", kind: .quickLook, detail: "Only for you",
        path: home + "/Library/QuickLook/Markdown Peek.qlgenerator", bytes: megabytes(4.2), scope: .user, removable: true
      ),
      ExtensionItem(
        id: "/Library/QuickLook/Sketchbook Preview.qlgenerator", name: "Sketchbook Preview", kind: .quickLook, detail: "For everyone on this Mac",
        path: "/Library/QuickLook/Sketchbook Preview.qlgenerator", bytes: megabytes(11.8), scope: .everyone
      ),
      ExtensionItem(
        id: home + "/Library/Audio/Plug-Ins/Components/Tidewater Reverb.component", name: "Tidewater Reverb", kind: .audio, detail: "Only for you",
        path: home + "/Library/Audio/Plug-Ins/Components/Tidewater Reverb.component", bytes: megabytes(86), scope: .user, removable: true
      ),
      ExtensionItem(
        id: "/Library/Audio/Plug-Ins/VST3/Northlight Synth.vst3", name: "Northlight Synth", kind: .audio, detail: "For everyone on this Mac",
        path: "/Library/Audio/Plug-Ins/VST3/Northlight Synth.vst3", bytes: megabytes(412), scope: .everyone
      ),
      ExtensionItem(
        id: home + "/Library/Screen Savers/Drift.saver", name: "Drift", kind: .screenSaver, detail: "Only for you",
        path: home + "/Library/Screen Savers/Drift.saver", bytes: megabytes(23), scope: .user, removable: true
      ),
      ExtensionItem(
        id: home + "/.vscode/extensions/harbour.swift-tools-2.4.0", name: "harbour.swift-tools", kind: .editor, detail: "Visual Studio Code · 2.4.0",
        path: home + "/.vscode/extensions/harbour.swift-tools-2.4.0", bytes: megabytes(64), scope: .user
      ),
      ExtensionItem(
        id: home + "/.vscode/extensions/harbour.swift-tools-2.3.1", name: "harbour.swift-tools", kind: .editor, detail: "Visual Studio Code · 2.3.1",
        path: home + "/.vscode/extensions/harbour.swift-tools-2.3.1", bytes: megabytes(61), scope: .user, isOldVersion: true
      ),
      ExtensionItem(
        id: home + "/.vscode/extensions/lanternco.theme-pack-1.9.0", name: "lanternco.theme-pack", kind: .editor, detail: "Visual Studio Code · 1.9.0",
        path: home + "/.vscode/extensions/lanternco.theme-pack-1.9.0", bytes: megabytes(7.4), scope: .user
      ),
    ]
  }

  static func sampleUpdates() -> AppUpdateReport {
    AppUpdateReport(
      checked: Date(),
      outdated: [
        AppUpdate(id: "/Applications/Docker.app", name: "Docker", bundlePath: "/Applications/Docker.app", channel: .homebrew, installed: "4.52", latest: "4.55.1", cask: "docker"),
        AppUpdate(id: "/Applications/Minecraft.app", name: "Minecraft", bundlePath: "/Applications/Minecraft.app", channel: .homebrew, installed: "1.2.5", latest: "1.3.0", cask: "minecraft"),
      ],
      appStore: [
        AppUpdate(id: "/Applications/Final Cut Pro.app", name: "Final Cut Pro", bundlePath: "/Applications/Final Cut Pro.app", channel: .appStore, installed: "11.0.1"),
        AppUpdate(id: "/Applications/iMovie.app", name: "iMovie", bundlePath: "/Applications/iMovie.app", channel: .appStore, installed: "10.4.5"),
        AppUpdate(id: "/Applications/Xcode.app", name: "Xcode", bundlePath: "/Applications/Xcode.app", channel: .appStore, installed: "27.2"),
      ],
      selfUpdating: [
        AppUpdate(id: "/Applications/Blender.app", name: "Blender", bundlePath: "/Applications/Blender.app", channel: .itself, installed: "5.2.2"),
        AppUpdate(id: "/Applications/Android Studio Preview.app", name: "Android Studio", bundlePath: "/Applications/Android Studio Preview.app", channel: .itself, installed: "2026.2"),
      ],
      hasHomebrew: true
    )
  }
}
