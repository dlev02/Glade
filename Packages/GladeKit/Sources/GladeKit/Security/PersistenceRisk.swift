import Foundation

/// How much attention something that starts by itself deserves, with the reasons in
/// plain words. It judges names, locations, commands and signatures only; it never
/// reads what a program does.
public enum PersistenceRisk: String, Codable, Sendable, Comparable, CaseIterable {
  /// Nothing stands out.
  case clean
  /// Probably fine, and worth recognising.
  case review
  /// Has a sign that malware often has. Not proof.
  case suspicious

  private var rank: Int {
    switch self {
    case .clean: 0
    case .review: 1
    case .suspicious: 2
    }
  }

  public static func < (lhs: PersistenceRisk, rhs: PersistenceRisk) -> Bool { lhs.rank < rhs.rank }

  public var title: String {
    switch self {
    case .clean: "Nothing stands out"
    case .review: "Worth a look"
    case .suspicious: "Looks suspicious"
    }
  }

  public struct Assessment: Sendable, Equatable {
    public var risk: PersistenceRisk
    public var reasons: [String]
  }

  /// Programs that run whatever they are handed, so what matters is their arguments.
  static let interpreters: Set<String> = [
    "sh", "bash", "zsh", "dash", "ksh", "csh", "tcsh", "env", "osascript", "python", "python3", "perl", "ruby",
    "node", "php", "swift", "open", "nohup", "caffeinate",
  ]

  /// Adware families that install launch items. A match on the name alone is a strong sign.
  static let adwareNames = [
    "genieo", "pirrit", "vsearch", "crossrider", "bundlore", "shlayer", "adload", "mughthesec", "searchmine",
    "operatormac", "installmac", "conduit.search", "spigot", "mplayerx.updater", "trovi", "kuklorest",
  ]

  /// Programs many people installed without meaning to. Legitimate for some, so only worth a look.
  static let oftenUnwantedNames = [
    "mackeeper", "zeobit", "kromtech", "advancedmaccleaner", "pcvark", "macbooster", "maccleanup", "mac-auto-fixer",
    "macautofixer", "tuneupmymac", "similarphotocleaner", "smartmacbooster", "macreviver",
  ]

  private static let downloadAndRun = try! NSRegularExpression(
    pattern: #"\b(curl|wget|fetch)\b[^|;&]*\|\s*(sudo\s+)?((ba|z|da|k)?sh|python[0-9.]*|perl|ruby|osascript|node)\b"#,
    options: [.caseInsensitive]
  )
  private static let downloadThenRun = try! NSRegularExpression(
    pattern: #"\b(curl|wget)\b.*(-o|-O|>)\s*\S+.*(&&|;)\s*(chmod\s+\+x|(ba|z)?sh\b|open\b|\./)"#,
    options: [.caseInsensitive]
  )
  private static let encodedPayload = try! NSRegularExpression(
    pattern: #"(base64\s+(-d|-D|--decode)\b|openssl\s+(enc|base64)\b[^|;&]*\s-d\b|xxd\s+-r\b|\bb64decode\b|\bfrombase64string\b|\batob\()"#,
    options: [.caseInsensitive]
  )
  private static let remoteShell = try! NSRegularExpression(
    pattern: #"(/dev/tcp/|\bnc(at)?\b[^|;&]*\s-e\b|\bbash\s+-i\b.*>&)"#, options: [.caseInsensitive]
  )
  private static let inlineAppleScript = try! NSRegularExpression(pattern: #"\bosascript\b.*\s-e\b"#, options: [.caseInsensitive])

  private static func matches(_ expression: NSRegularExpression, _ text: String) -> Bool {
    expression.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
  }

  /// Judges one item from facts already gathered.
  /// - Parameters:
  ///   - name: Its label or file name.
  ///   - executable: The program it starts, if known.
  ///   - arguments: Everything passed to that program, the program itself included or not.
  ///   - signing: What the signature check said, or `nil` when the program wasn’t checked.
  ///   - compiled: Whether the program is compiled code rather than a script.
  public static func assess(
    name: String, executable: String?, arguments: [String] = [], signing: CodeSigning? = nil, compiled: Bool = true
  ) -> Assessment {
    var risk = PersistenceRisk.clean
    var reasons: [String] = []
    func flag(_ level: PersistenceRisk, _ reason: String) {
      risk = max(risk, level)
      if !reasons.contains(reason) { reasons.append(reason) }
    }

    let command = ([executable].compactMap { $0 } + arguments).joined(separator: " ")
    if matches(downloadAndRun, command) || matches(downloadThenRun, command) {
      flag(.suspicious, "It downloads something from the internet and runs it straight away.")
    }
    if matches(encodedPayload, command) {
      flag(.suspicious, "It runs a command that is hidden as encoded text.")
    }
    if matches(remoteShell, command) {
      flag(.suspicious, "It opens a connection that lets another computer control this one.")
    }
    if matches(inlineAppleScript, command) {
      flag(.review, "It runs an AppleScript written straight into the item.")
    }

    // The program, and a script handed to an interpreter, both count as where it runs from.
    let places = ([executable].compactMap { $0 } + arguments.filter { $0.hasPrefix("/") }).map(Protection.clean)
    if places.contains(where: isTemporary) {
      flag(.suspicious, "It runs from a temporary folder, where software isn’t normally installed.")
    }
    if places.contains(where: { $0 == "/Users/Shared" || $0.hasPrefix("/Users/Shared/") }) {
      flag(.suspicious, "It runs from the Shared folder, which anyone using this Mac can change.")
    }
    if places.contains(where: isHidden) {
      flag(.review, "It runs from a hidden folder.")
    }

    switch signing {
    case .unchecked:
      flag(.review, "macOS couldn’t verify this program’s signature.")
    case .missingBinary:
      flag(.review, "The program it starts is no longer on this Mac. It is probably left over from something you removed.")
    case .invalidSignature:
      flag(.suspicious, "The program has changed since its developer signed it.")
    case .revokedCertificate:
      flag(.suspicious, "Apple has withdrawn the certificate it was signed with, which it does for software it no longer trusts.")
    case .unsigned:
      flag(.review, compiled
        ? "The program isn’t signed, so there is no telling who made it."
        : "It starts a script, which can’t be signed. Check you recognise it.")
    case .adHoc:
      flag(.review, "The program is signed without a developer’s name, as tools built on this Mac are.")
    case .appleSigned, .developerSigned, nil:
      break
    }

    let lower = (name + " " + (executable ?? "")).lowercased()
    if let match = adwareNames.first(where: lower.contains) {
      flag(.suspicious, "Its name matches known adware (\(match)).")
    } else if let match = oftenUnwantedNames.first(where: lower.contains) {
      flag(.review, "Its name matches software people often install without meaning to (\(match)).")
    }
    return Assessment(risk: risk, reasons: reasons)
  }

  static func isTemporary(_ path: String) -> Bool {
    ["/tmp", "/private/tmp", "/var/tmp", "/private/var/tmp"].contains { path == $0 || path.hasPrefix($0 + "/") }
  }

  /// Whether any folder on the way to a program, or the program itself, is hidden.
  static func isHidden(_ path: String) -> Bool {
    path.split(separator: "/").contains { $0.hasPrefix(".") && $0 != "." && $0 != ".." }
  }
}
