import Foundation
import GladeKit

/// A made-up proposal for screenshots and demo mode: two apps the person named (one
/// Glade can remove, one with its own uninstaller), one the AI added, and the second
/// opinion’s notes.
extension SampleData {
  static let sampleRemovalRequest = "Uninstall Final Cut Pro and Photoshop, I don’t edit any more"

  static func sampleProposal(scan: ScanResult, request: String = sampleRemovalRequest, reviewed: Bool = true) -> RemovalProposal {
    func app(_ name: String) -> Finding? {
      scan.findings.first { $0.category == .installedApps && $0.title == name }
    }
    let notes: [(name: String, why: String, caution: String?)] = [
      ("Final Cut Pro", "The video editor you named; not opened in over a year.", "Libraries made in Final Cut Pro only open in it, so keep it if you might edit one again."),
      ("Adobe Photoshop 2025", "The Photoshop you named.", "Uninstalling doesn’t end a Creative Cloud plan; cancel it with Adobe."),
      ("iMovie", "Another video editor, not opened in eight months.", nil),
    ]
    let items = notes.compactMap { note -> RemovalProposal.Item? in
      guard let finding = app(note.name) else { return nil }
      var item = RemovalProposal.item(for: finding, why: note.why, named: RemovalRequest.isNamed(finding, in: request))
      if reviewed { item.review = RemovalProposal.Review(verdict: note.caution == nil ? .ok : .caution, note: note.caution ?? "") }
      return item
    }
    return RemovalProposal(
      request: request,
      answer: "I found **Final Cut Pro** and **Photoshop**, and added iMovie, another video editor you haven’t opened in months. Photoshop comes with its own uninstaller.",
      items: items, rejected: [], provider: "claude", model: "sonnet", runID: "sample-proposal",
      reviewer: reviewed ? "apple" : nil, scanID: scan.id
    )
  }

  /// A storage plan, a question that failed and an older plan, for demo mode and
  /// snapshot inspection.
  static func sampleRuns() -> [AssistantRun] {
    let now = Date().timeIntervalSinceReferenceDate
    func run(_ id: String, minutesAgo: Double, _ purpose: String, prompt: String, reply: String?, error: String? = nil) -> [String: Any] {
      var record: [String: Any] = [
        "id": id, "date": now - minutesAgo * 60, "purpose": purpose, "provider": "claude", "model": "sonnet",
        "system": "You advise on freeing space on a Mac. You are shown names, sizes and dates only.",
        "prompt": prompt, "duration": 8.4, "inputTokens": 5_210, "outputTokens": 412, "costUSD": 0.021,
        "rejected": ["~/Documents/Old Projects: Not one of the findings it was shown."], "proactive": false,
      ]
      record["reply"] = reply
      record["error"] = error
      return record
    }
    let records = [
      run(
        "sample", minutesAgo: 4, "storage plan",
        prompt: "Goal: Free up 30 GB\n\nFindings (name · size · last used · comes back):\n- Build data – Lantern · 18.2 GB · 41 days ago · rebuilds\n- Simulator system · iOS 18.0 · 9.8 GB · never used · downloads again",
        reply: "{\"summary\": \"I’d add the Lantern build data and the iOS 18 simulator system.\"}"
      ),
      run("question", minutesAgo: 62, "question", prompt: "Why is my Mac slow right now?", reply: nil, error: "Claude Code didn’t answer within 180 seconds."),
      run("older", minutesAgo: 60 * 26, "storage plan", prompt: "Goal: none", reply: "{\"summary\": \"Nothing to add.\"}"),
    ]
    return records.compactMap { record in
      (try? JSONSerialization.data(withJSONObject: record)).flatMap { try? JSONDecoder().decode(AssistantRun.self, from: $0) }
    }
  }
}
