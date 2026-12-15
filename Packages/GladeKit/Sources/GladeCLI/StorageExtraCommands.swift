import ArgumentParser
import Foundation
import GladeKit

/// Sets of copies from the last scan: identical files, photos that look alike,
/// bursts and old screenshots. Removing goes through `clean --ids`, like any finding.
struct Photos: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "List duplicate files, photos that look alike, bursts and old screenshots, and choose which copy stays.",
    discussion: """
      These come from a deep scan (`\(Brand.cli) scan --deep`, or `--scan` here), which compares pictures in \
      Pictures, Desktop and Downloads, and files in your other personal folders, on this Mac. Each set has an id; \
      `\(Brand.cli) clean --ids <id>` shows what would go to the Trash, and one copy of a set always stays. \
      The Photos library is never read from the command line: scanning it is a button in Glade’s window.
      """,
    subcommands: [PhotoSets.self, KeepCopy.self],
    defaultSubcommand: PhotoSets.self
  )

  /// The kinds of set, as the window names them.
  enum Kind: String, ExpressibleByArgument, CaseIterable {
    case duplicates, similar, bursts, screenshots

    func holds(_ finding: Finding) -> Bool {
      switch self {
      case .duplicates: finding.ruleID == DuplicateScanner.ruleID
      case .similar: finding.ruleID == SimilarPhotoScanner.similarRule
      case .bursts: finding.ruleID == SimilarPhotoScanner.burstRule
      case .screenshots: finding.ruleID == SimilarPhotoScanner.screenshotRule
      }
    }

    var title: String {
      switch self {
      case .duplicates: "Exact duplicates"
      case .similar: "Similar photos"
      case .bursts: "Bursts"
      case .screenshots: "Old screenshots"
      }
    }
  }

  /// Every set in a scan, biggest first.
  static func sets(in scan: ScanResult, kind: Kind? = nil) -> [Finding] {
    scan.findings
      .filter { finding in
        guard finding.duplicateCopies?.isEmpty == false else { return false }
        return kind.map { $0.holds(finding) } ?? Kind.allCases.contains { $0.holds(finding) }
      }
      .sorted { $0.bytes > $1.bytes }
  }
}

struct PhotoSets: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "list",
    abstract: "List the sets the last deep scan found. Changes nothing."
  )

  @OptionGroup var output: OutputOptions

  @Option(name: .long, help: "Only this kind: duplicates, similar, bursts or screenshots.")
  var kind: Photos.Kind?

  @Flag(name: .long, help: "Run a deep scan now instead of reading the last one. Takes a few minutes.")
  var scan = false

  @Option(name: .long, help: "How many sets to list.")
  var limit = 20

  struct Copy: Encodable {
    var number: Int
    var path: String
    var size: String
    var bytes: Int64
    var modified: Date
    var pixels: String?
    var stays: Bool
    var wouldBeRemoved: Bool
    var belongsTo: String?
  }

  struct Row: Encodable {
    var id: String
    var kind: String
    var title: String
    var wouldFree: String
    var wouldFreeBytes: Int64
    var oneAlwaysStays: Bool
    var copies: [Copy]

    init(_ finding: Finding) {
      id = finding.id
      kind = Photos.Kind.allCases.first { $0.holds(finding) }?.rawValue ?? finding.category.rawValue
      title = finding.title
      wouldFree = Format.bytes(finding.bytes)
      wouldFreeBytes = finding.bytes
      oneAlwaysStays = CopyChoice.keepsOne(finding)
      let going = Set(finding.paths)
      copies = (finding.duplicateCopies ?? []).enumerated().map { index, copy in
        Copy(
          number: index + 1, path: Redactor.tilde(copy.path), size: Format.bytes(copy.bytes), bytes: copy.bytes,
          modified: copy.modified,
          pixels: copy.pixelWidth.flatMap { width in copy.pixelHeight.map { "\(width) × \($0)" } },
          stays: copy.path == finding.keeps, wouldBeRemoved: going.contains(copy.path), belongsTo: copy.managedBy
        )
      }
    }
  }

  struct Report: Encodable {
    var scanned: Date
    var wasDeepScan: Bool
    var sets: [Row]
    var notShown: Int
  }

  func run() async throws {
    var result = scan ? nil : ScanEngine.loadLast()
    if result == nil {
      let fresh = await ScanEngine.run(deep: true) { progress in
        guard !output.json else { return }
        FileHandle.standardError.write(Data("\r\u{1B}[K  scanning… \(progress.finished)/\(progress.total) \(progress.scanner)".utf8))
      }
      if !output.json { FileHandle.standardError.write(Data("\r\u{1B}[K".utf8)) }
      ScanEngine.save(fresh)
      result = fresh
    }
    guard let result else { throw ExitCode.failure }
    let all = Photos.sets(in: result, kind: kind)
    let deep = result.findings.contains { $0.duplicateCopies != nil } || scan
    let report = Report(
      scanned: result.finished, wasDeepScan: deep, sets: all.prefix(limit).map(Row.init), notShown: max(0, all.count - limit)
    )
    emit(report, json: output.json) {
      guard !all.isEmpty else {
        print(deep
          ? "No \(kind?.title.lowercased() ?? "duplicates or look-alike photos") in the last scan."
          : "The last scan wasn’t a deep one, so it didn’t look for these. Run `\(Brand.cli) photos --scan`.")
        return
      }
      for row in report.sets {
        print("\(row.id)  \(row.title)  · would free \(row.wouldFree)")
        for copy in row.copies {
          let mark = copy.stays ? "keep " : copy.belongsTo != nil ? "fixed" : copy.wouldBeRemoved ? "trash" : "stays"
          let facts = [copy.pixels, copy.size, Format.age(copy.modified), copy.belongsTo.map { "belongs to \($0)" }]
            .compactMap { $0 }.joined(separator: " · ")
          print("    \(String(copy.number).leftPadded(2))  \(mark)  \(copy.path)  (\(facts))")
        }
      }
      if report.notShown > 0 { print("… \(report.notShown) more (raise --limit)") }
      print("\nKeep a different copy: \(Brand.cli) photos keep <id> <number>")
      print("See what would go to the Trash: \(Brand.cli) clean --ids <id>   (add --confirm to do it)")
    }
  }
}

struct KeepCopy: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "keep",
    abstract: "Choose which copy of a set stays. Removes nothing.",
    discussion: "The number is the copy’s number in `\(Brand.cli) photos`. The other copies become what `clean --ids <id>` would move to the Trash."
  )

  @OptionGroup var output: OutputOptions

  @Argument(help: "The set’s full id or a unique prefix from `photos`.")
  var id: String

  @Argument(help: "The number of the copy to keep.")
  var number: Int

  struct Report: Encodable {
    var id: String
    var keeps: String
    var wouldBeRemoved: [String]
    var wouldFree: String
  }

  func run() async throws {
    guard var scan = ScanEngine.loadLast() else {
      throw ValidationError("No scan yet. Run `\(Brand.cli) photos --scan` first.")
    }
    guard !id.isEmpty else { throw ValidationError("Enter the set’s id from \(Brand.cli) photos.") }
    let matches = scan.findings.indices.filter { scan.findings[$0].id.hasPrefix(id) }
    guard let index = matches.first else {
      throw ValidationError("No set with the id \(id) in the last scan. Run `\(Brand.cli) photos` to list them.")
    }
    guard matches.count == 1 else { throw ValidationError("Several items match. Enter the full set id.") }
    let finding = scan.findings[index]
    guard let copies = finding.duplicateCopies, !copies.isEmpty, CopyChoice.keepsOne(finding) else {
      throw ValidationError("That item isn’t a set where one copy stays.")
    }
    guard number > 0, number <= copies.count else {
      throw ValidationError("That set has copies numbered 1 to \(copies.count).")
    }
    switch CopyChoice.apply(finding, keep: copies[number - 1].path) {
    case .failure(let refusal):
      throw ValidationError(refusal.reason)
    case .success(let chosen):
      scan.findings[index] = chosen
      ScanEngine.save(scan)
      Log.info(.clean, "Keeper changed for \(chosen.id): copy \(number) of \(copies.count)")
      let report = Report(
        id: chosen.id, keeps: Redactor.tilde(chosen.keeps ?? ""), wouldBeRemoved: chosen.paths.map(Redactor.tilde),
        wouldFree: Format.bytes(chosen.bytes)
      )
      emit(report, json: output.json) {
        print("Keeps \(report.keeps).")
        print("\(Brand.cli) clean --ids \(chosen.id) would move \(report.wouldBeRemoved.count) to the Trash (\(report.wouldFree)):")
        for path in report.wouldBeRemoved { print("  \(path)") }
      }
    }
  }
}

struct Extensions: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "List the add-ons on this Mac: Safari and app extensions, plug-ins, screen savers and editor extensions. Changes nothing.",
    discussion: """
      Reads names, sizes and whether macOS has each one switched on. Old versions of editor extensions are \
      findings in `\(Brand.cli) scan --category editorExtensions`. Moving a plug-in to the Trash is done in \
      Glade’s window, or by uninstalling the app it came with; no command takes a path.
      """
  )

  @OptionGroup var output: OutputOptions

  @Option(name: .long, help: "Only this kind, such as safari, appExtension, quickLook, audio or editor. `--json` lists each item’s kind.")
  var kind: String?

  struct Row: Encodable {
    var name: String
    var kind: String
    var kindTitle: String
    var detail: String
    var path: String?
    var size: String?
    var bytes: Int64?
    var on: Bool?
    var isOldVersion: Bool
    var canBeTrashedInGlade: Bool
  }

  func run() async throws {
    var items = await ExtensionsScanner.inventory()
    if let kind {
      let wanted = kind.lowercased()
      let kinds = ExtensionItem.Kind.allCases.filter { $0.rawValue.lowercased() == wanted }
      guard !kinds.isEmpty else {
        throw ValidationError("Unknown kind. Use one of: \(ExtensionItem.Kind.allCases.map(\.rawValue).joined(separator: ", ")).")
      }
      items = items.filter { kinds.contains($0.kind) }
    }
    let rows = items.map { item in
      Row(
        name: item.name, kind: item.kind.rawValue, kindTitle: item.kind.title, detail: item.detail,
        path: item.path.map(Redactor.tilde), size: item.bytes.map(Format.bytes), bytes: item.bytes, on: item.enabled,
        isOldVersion: item.isOldVersion, canBeTrashedInGlade: item.removable
      )
    }
    emit(rows, json: output.json) {
      guard !rows.isEmpty else {
        print("No add-ons found.")
        return
      }
      var title = ""
      for row in rows {
        if row.kindTitle != title {
          title = row.kindTitle
          print("\n\(title)")
        }
        let facts = [
          row.on.map { $0 ? "on" : "off" }, row.isOldVersion ? "old version" : nil, row.detail.isEmpty ? nil : row.detail,
        ].compactMap { $0 }.joined(separator: " · ")
        print("  \((row.size ?? "").leftPadded(10))  \(row.name)\(facts.isEmpty ? "" : "  (\(facts))")")
      }
      print("\n\(rows.count) add-ons. Switch Safari and app extensions on or off in System Settings › General › Login Items & Extensions.")
    }
  }
}

struct Updates: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Show which apps have a newer version. Installs nothing.",
    discussion: """
      Asks Homebrew (`brew outdated`) about the apps it installed, which may contact Homebrew’s servers; \
      apps from the App Store and apps that update themselves are listed so you know where their updates come from. \
      Glade never runs an update: it prints the command for you to run.
      """
  )

  @OptionGroup var output: OutputOptions

  struct Row: Encodable {
    var name: String
    var installed: String?
    var latest: String?
    var command: String?
  }

  struct Report: Encodable {
    var checked: Date
    var hasHomebrew: Bool
    var problem: String?
    var updatesAvailable: [Row]
    var updatedByAppStore: [Row]
    var updateThemselves: [Row]
  }

  func run() async throws {
    let apps = await InstalledApps.current(config: ConfigStore.load())
    let found = await AppUpdates.check(apps: apps.apps)
    func rows(_ updates: [AppUpdate]) -> [Row] {
      updates.map {
        Row(name: $0.name, installed: $0.installed, latest: $0.latest, command: $0.cask.flatMap(AppUpdates.upgradeCommand))
      }
    }
    let report = Report(
      checked: found.checked, hasHomebrew: found.hasHomebrew, problem: found.problem,
      updatesAvailable: rows(found.outdated), updatedByAppStore: rows(found.appStore), updateThemselves: rows(found.selfUpdating)
    )
    emit(report, json: output.json) {
      if let problem = report.problem { print(problem) }
      if !report.hasHomebrew {
        print("Homebrew isn’t installed, so there is nothing for Glade to ask.")
      } else if report.updatesAvailable.isEmpty, report.problem == nil {
        print("Apps installed with Homebrew are up to date.")
      }
      if !report.updatesAvailable.isEmpty {
        print("Updates available (\(report.updatesAvailable.count)):")
        for row in report.updatesAvailable {
          print("  \(row.name)  \(row.installed ?? "?") → \(row.latest ?? "?")")
          if let command = row.command { print("      \(command)") }
        }
      }
      func list(_ title: String, _ rows: [Row]) {
        guard !rows.isEmpty else { return }
        print("\n\(title) (\(rows.count)): \(rows.map(\.name).joined(separator: ", "))")
      }
      list("Updated by the App Store", report.updatedByAppStore)
      list("Update themselves", report.updateThemselves)
    }
  }
}
