import Foundation
import Security

/// Who signed a program, as macOS’s own code-signing checks see it.
public enum CodeSigning: Sendable, Hashable {
  /// Signed by Apple as part of macOS or one of its own apps.
  case appleSigned
  /// Signed with a certificate Apple issued to a developer.
  case developerSigned(teamID: String, authority: String)
  /// Signed without a certificate, as tools built on this Mac are. It names nobody.
  case adHoc
  case unsigned
  /// Signed, but the file no longer matches its signature.
  case invalidSignature
  /// Signed with a certificate Apple has since withdrawn.
  case revokedCertificate
  case missingBinary
  case unchecked

  public var kind: String {
    switch self {
    case .appleSigned: "appleSigned"
    case .developerSigned: "developerSigned"
    case .adHoc: "adHoc"
    case .unsigned: "unsigned"
    case .invalidSignature: "invalidSignature"
    case .revokedCertificate: "revokedCertificate"
    case .missingBinary: "missingBinary"
    case .unchecked: "unchecked"
    }
  }

  /// A few words for a list, such as "Apple" or "Signed by Example Ltd".
  public var title: String {
    switch self {
    case .appleSigned: "Apple"
    case .developerSigned(let teamID, let authority):
      Self.developerName(authority).map { "Signed by \($0)" } ?? "Signed by developer \(teamID)"
    case .adHoc: "Signed without a developer"
    case .unsigned: "Not signed"
    case .invalidSignature: "Changed since it was signed"
    case .revokedCertificate: "Certificate withdrawn by Apple"
    case .missingBinary: "Program missing"
    case .unchecked: "Signature couldn’t be checked"
    }
  }

  /// "Developer ID Application: Example Ltd (ABCDE12345)" → "Example Ltd".
  static func developerName(_ authority: String) -> String? {
    guard let colon = authority.firstIndex(of: ":") else { return authority.isEmpty ? nil : authority }
    var name = authority[authority.index(after: colon)...].trimmingCharacters(in: .whitespaces)
    if name.hasSuffix(")"), let open = name.lastIndex(of: "(") {
      name = name[..<open].trimmingCharacters(in: .whitespaces)
    }
    return name.isEmpty ? nil : name
  }

  /// Checks a program or app bundle with Security.framework. It reads the file to
  /// compare it with its signature and never runs it.
  /// - Parameter thorough: Also check every resource inside a bundle, which is slow for
  ///   large apps. Off, the main program is still compared with its signature.
  public static func check(_ path: String, thorough: Bool = false) -> CodeSigning {
    guard FileManager.default.fileExists(atPath: path) else { return .missingBinary }
    var created: SecStaticCode?
    let url = URL(fileURLWithPath: path) as CFURL
    let status = SecStaticCodeCreateWithPath(url, [], &created)
    guard status == errSecSuccess, let code = created else {
      Log.debug(.security, "Couldn’t open program for signature check (\(status))")
      return status == errSecCSUnsigned ? .unsigned : .unchecked
    }
    // Never ask Apple’s servers whether a certificate was revoked: this check stays on the Mac.
    var flags: SecCSFlags = [.noNetworkAccess]
    if !thorough { flags.insert(SecCSFlags(rawValue: kSecCSDoNotValidateResources)) }
    let validity = SecStaticCodeCheckValidity(code, flags, nil)
    if validity == errSecCSUnsigned { return .unsigned }
    guard validity == errSecSuccess else {
      Log.debug(.security, "Signature check of \(Redactor.tilde(path)) failed (\(validity))")
      if revoked.contains(validity) { return .revokedCertificate }
      switch validity {
      case errSecCSSignatureFailed, errSecCSBadResource, errSecCSInfoPlistFailed, errSecCSResourceDirectoryFailed:
        return .invalidSignature
      default: return .unchecked
      }
    }
    var requirement: SecRequirement?
    if SecRequirementCreateWithString("anchor apple" as CFString, [], &requirement) == errSecSuccess, let requirement,
       SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess {
      return .appleSigned
    }
    var copied: CFDictionary?
    guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &copied) == errSecSuccess,
          let info = copied as? [String: Any] else { return .unchecked }
    let signatureFlags = (info[kSecCodeInfoFlags as String] as? NSNumber)?.uint32Value ?? 0
    let certificates = info[kSecCodeInfoCertificates as String] as? [SecCertificate] ?? []
    if signatureFlags & SecCodeSignatureFlags.adhoc.rawValue != 0 || certificates.isEmpty { return .adHoc }
    let team = info[kSecCodeInfoTeamIdentifier as String] as? String ?? ""
    let authority = certificates.first.flatMap { SecCertificateCopySubjectSummary($0) as String? } ?? ""
    return .developerSigned(teamID: team, authority: authority)
  }

  /// What macOS answers when the certificate, or Apple’s approval of the program, was
  /// withdrawn: CSSMERR_TP_CERT_REVOKED and errSecCSRevokedNotarization. macOS already
  /// knows; nothing is looked up.
  static let revoked: Set<OSStatus> = [-2_147_409_652, -66992]

  /// Whether a file is a compiled program rather than a script or a document, judged
  /// from its first four bytes.
  public static func isCompiledProgram(_ path: String) -> Bool {
    guard let handle = FileHandle(forReadingAtPath: path) else { return false }
    defer { try? handle.close() }
    guard let head = try? handle.read(upToCount: 4), head.count == 4 else { return false }
    let magic = head.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
    // Thin and universal Mach-O files, in either byte order.
    return [0xfeed_face, 0xfeed_facf, 0xcefa_edfe, 0xcffa_edfe, 0xcafe_babe, 0xbeba_feca, 0xcafe_babf, 0xbfba_feca].contains(magic)
  }
}

extension CodeSigning: Codable {
  private enum CodingKeys: String, CodingKey { case kind, teamID, authority, title }

  public init(from decoder: Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    switch try container.decode(String.self, forKey: .kind) {
    case "appleSigned": self = .appleSigned
    case "developerSigned":
      self = .developerSigned(
        teamID: try container.decodeIfPresent(String.self, forKey: .teamID) ?? "",
        authority: try container.decodeIfPresent(String.self, forKey: .authority) ?? ""
      )
    case "adHoc": self = .adHoc
    case "invalidSignature": self = .invalidSignature
    case "revokedCertificate": self = .revokedCertificate
    case "missingBinary": self = .missingBinary
    case "unsigned": self = .unsigned
    default: self = .unchecked
    }
  }

  public func encode(to encoder: Encoder) throws {
    var container = encoder.container(keyedBy: CodingKeys.self)
    try container.encode(kind, forKey: .kind)
    try container.encode(title, forKey: .title)
    if case .developerSigned(let teamID, let authority) = self {
      try container.encode(teamID, forKey: .teamID)
      try container.encode(authority, forKey: .authority)
    }
  }
}
