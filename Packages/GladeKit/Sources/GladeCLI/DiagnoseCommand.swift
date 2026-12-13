import ArgumentParser
import Foundation
import GladeKit

struct Diagnose: AsyncParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Root-cause diagnosis of CPU, GPU, memory, Spotlight indexing, sleep blockers, APFS snapshots and storage.",
    discussion: "Reads everything in one pass without changing anything on the Mac."
  )

  @OptionGroup var output: OutputOptions

  func run() async throws {
    let report = await SystemDiagnosis.collect()
    emit(report, json: output.json) {
      let s = report.snapshot
      print("CPU     \(Int(s.cpu.totalPercent.rounded()))% (\(s.cpu.logicalCores) cores) · GPU \(s.gpu?.utilizationPercent.map { "\(Int($0.rounded()))%" } ?? "—") · Memory \(Format.bytes(s.memory.usedBytes))/\(Format.bytes(s.memory.totalBytes)) (\(s.memory.pressure.rawValue), swap \(Format.bytes(s.memory.swapUsedBytes)))")
      print("Disk    \(Format.bytes(s.disk.availableBytes)) available of \(Format.bytes(s.disk.totalBytes)) (\(Format.bytes(s.disk.purgeableBytes)) purgeable)\n")

      if !report.findings.isEmpty {
        print("Key findings:")
        for item in report.findings {
          print("  [\(item.severity.rawValue.uppercased()) · \(item.area.rawValue)] \(item.title)")
          print("    \(item.detail)")
          print("    Next: \(item.nextStep)")
        }
        print("")
      }

      if !report.topCPU.isEmpty {
        print("Top CPU drivers:")
        for d in report.topCPU.prefix(6) {
          let note = d.explanation.map { " [\($0)]" } ?? ""
          print("  \(String(format: "%5.1f%%", d.cpuPercent))  \(Format.bytes(d.memoryBytes).leftPadded(9))  \(d.name)\(note)")
        }
        print("")
      }

      if !report.topGPU.isEmpty {
        print("Top GPU drivers:")
        for d in report.topGPU.prefix(5) {
          print("  \(String(format: "%5.1f%%", d.gpuPercent ?? 0))  \(d.name)")
        }
        print("")
      }

      if !report.spotlight.hotspots.isEmpty {
        print("Spotlight indexing hotspots:")
        for h in report.spotlight.hotspots {
          print("  \(h.indexedFiles.formatted().leftPadded(9)) files  \(h.path)  (\(h.title))")
        }
        print("")
      }

      if !report.apfsSnapshots.isEmpty {
        print("APFS snapshots (\(report.apfsSnapshots.count)):")
        for snap in report.apfsSnapshots {
          print("  • \(snap.kind): \(snap.name)")
        }
      }
    }
  }
}
