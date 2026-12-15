import ArgumentParser
import Foundation
import GladeKit

struct Usage: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Show what is taking up the whole disk, folder by folder. Reads names and sizes only; changes nothing.",
    discussion: """
      Protected folders are stepped around and never measured, so their space is in “Not measured”. \
      Glade remembers a few earlier measurements, so `--grew` can say which folders got bigger since; \
      `--unused` lists big folders where nothing has changed for a year.
      """
  )

  @OptionGroup var output: OutputOptions

  @Flag(name: .long, help: "Show the last measurement instead of measuring again.")
  var cached = false

  @Option(name: .long, help: "How many levels of folders to print.")
  var depth = 2

  @Flag(name: .long, help: "List the folders that grew most since an earlier measurement, instead of the whole disk.")
  var grew = false

  @Flag(name: .long, help: "List big folders where nothing has changed for a year, instead of the whole disk.")
  var unused = false

  struct Folder: Encodable {
    var title: String
    var path: String?
    var size: String
    var bytes: Int64
    var grewBy: String?
    var grewByBytes: Int64?
    var lastChanged: Date?

    init(_ node: UsageNode) {
      title = node.title
      path = node.path.map(Redactor.tilde)
      size = Format.bytes(node.bytes)
      bytes = node.bytes
      grewBy = node.deltaBytes.map(Format.bytes)
      grewByBytes = node.deltaBytes
      lastChanged = node.lastUsed
    }
  }

  struct Folders: Encodable {
    var measured: Date
    /// The earlier measurement the growth is counted from.
    var comparedWith: Date?
    var grew: [Folder]?
    var unusedForAYear: [Folder]?
    /// False for a measurement saved before Glade recorded when folders last changed.
    var recordsChanges = true
  }

  func run() async throws {
    var usage = cached ? DiskUsageMeter.loadLast() : nil
    if usage == nil {
      usage = await DiskUsageMeter.measure { progress in
        guard !output.json else { return }
        FileHandle.standardError.write(Data("\r\u{1B}[K  measuring… \(progress.finished)/\(progress.total) \(progress.area?.title ?? "")".utf8))
      }
      if !output.json { FileHandle.standardError.write(Data("\r\u{1B}[K".utf8)) }
      if let usage { DiskUsageMeter.save(usage) }
    }
    guard let usage else { throw ExitCode.failure }
    if grew || unused {
      let report = Folders(
        measured: usage.measured, comparedWith: usage.comparedWith,
        grew: grew ? usage.growingFolders().map(Folder.init) : nil,
        unusedForAYear: unused ? usage.unusedFolders().map(Folder.init) : nil,
        recordsChanges: usage.areas.contains { $0.lastUsed != nil || $0.children.contains { $0.lastUsed != nil } }
      )
      emit(report, json: output.json) { printFolders(report) }
      return
    }
    if output.json {
      print(JSONFiles.string(usage))
      return
    }

    let volume = usage.volume
    print("\(volume.name): \(Format.bytes(volume.usedBytes)) used of \(Format.bytes(volume.totalBytes)), measured in \(String(format: "%.1f", usage.seconds))s\n")
    let clearable = ScanEngine.loadLast().map(usage.clearable) ?? [:]
    for area in usage.areas { printNode(area, level: 0, clearable: clearable) }
    if usage.unmeasuredBytes > 0 {
      print("\(Format.bytes(usage.unmeasuredBytes).leftPadded(10))  Not measured: protected folders, folders this account can’t read, and snapshots macOS keeps")
    }
    if let purgeable = usage.purgeableBytes, purgeable > 0 {
      print("\(Format.bytes(purgeable).leftPadded(10))  Purgeable: macOS frees this by itself when space is needed")
    }
    if let snapshots = usage.snapshots, !snapshots.isEmpty {
      print("\nLocal snapshots (\(snapshots.count)), which macOS keeps and removes by itself:")
      for snapshot in snapshots { print("  \(snapshot.name)  · \(snapshot.kind)") }
    }
    if usage.protectedSkipped > 0 || usage.unreadable > 0 {
      print("\nLeft out: \(usage.protectedSkipped) protected and \(usage.unreadable) unreadable places.")
    }
  }

  private func printFolders(_ report: Folders) {
    func row(_ folder: Folder, lead: String) -> String {
      "\(lead.leftPadded(14))  \(folder.size.leftPadded(10))  \(folder.path ?? folder.title)"
    }
    if let grew = report.grew {
      if let since = report.comparedWith {
        print("Bigger than at the measurement made \(Format.age(since)):")
        if grew.isEmpty { print("  Nothing grew by much.") }
        for folder in grew { print(row(folder, lead: "+" + (folder.grewBy ?? ""))) }
      } else {
        print("Nothing to compare with yet. Glade keeps each measurement, so run this again in an hour or more to see what grew.")
      }
    }
    if let idle = report.unusedForAYear {
      if report.grew != nil { print("") }
      print("Nothing changed for a year or more:")
      if idle.isEmpty {
        print(report.recordsChanges
          ? "  No big folders have sat untouched that long."
          : "  This measurement was made before Glade recorded when folders last changed. Run this again without --cached.")
      }
      for folder in idle { print(row(folder, lead: folder.lastChanged.map { Format.age($0) } ?? "")) }
    }
  }

  private func printNode(_ node: UsageNode, level: Int, clearable: [String: Int64]) {
    let indent = String(repeating: "  ", count: level)
    var line = "\(Format.bytes(node.bytes).leftPadded(10))  \(indent)\(node.title)"
    if level == 0, let path = node.path { line += "  (\(Redactor.tilde(path)))" }
    if let path = node.path, let bytes = clearable[path], bytes > 0 { line += "  · \(Format.bytes(min(bytes, node.bytes))) found by the last scan" }
    print(line)
    guard level < depth else { return }
    for child in node.children { printNode(child, level: level + 1, clearable: clearable) }
    if !node.children.isEmpty, node.unlistedBytes >= 50_000_000 {
      print("\(Format.bytes(node.unlistedBytes).leftPadded(10))  \(indent)  Smaller items")
    }
  }
}
