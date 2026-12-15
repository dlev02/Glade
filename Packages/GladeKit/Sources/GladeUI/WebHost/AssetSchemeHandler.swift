import AppKit
import GladeKit
import ImageIO
import UniformTypeIdentifiers
import WebKit

/// Only the bundled frontend can supply executable content. Icons are rasterised
/// here so a file URL never reaches the web process. The one thing made from a file’s
/// contents is a small copy of a picture the current scan lists in a set of copies
/// (or of a photo in a set the Photos library scan found), so the person can see
/// which is which: never any other file, and never the file itself.
final class AssetSchemeHandler: NSObject, WKURLSchemeHandler {
  static let scheme = "glade-app"
  private static let icons: NSCache<NSString, NSData> = {
    let cache = NSCache<NSString, NSData>()
    cache.totalCostLimit = 16 * 1024 * 1024
    return cache
  }()
  private static let webUIRoot: URL? = Bundle.module.url(forResource: "WebUI", withExtension: nil)?.resolvingSymlinksInPath()
  private static let pictures: NSCache<NSString, NSData> = {
    let cache = NSCache<NSString, NSData>()
    cache.totalCostLimit = 32 * 1024 * 1024
    return cache
  }()
  private var activeTasks: Set<ObjectIdentifier> = []
  private weak var model: AppModel?

  init(model: AppModel?) {
    self.model = model
  }

  func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
    guard let url = task.request.url else {
      task.didFailWithError(URLError(.badURL))
      return
    }
    switch url.host {
    case "ui":
      deliver(asset(url), for: url, to: task)
    case "icon":
      let cacheKey = url.absoluteString
      if let cached = Self.icons.object(forKey: cacheKey as NSString) {
        deliver((cached as Data, "image/png"), for: url, to: task)
        return
      }
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
      func value(_ name: String) -> String? { query?.first { $0.name == name }?.value }
      let size = min(512, max(1, Int(value("size") ?? "") ?? 64))
      let gladeImage: CGImage?
      let bundleID: String?
      let rawPath: String?
      if value("app") == "glade" {
        var rect = CGRect(x: 0, y: 0, width: size, height: size)
        gladeImage = NSApp.applicationIconImage.cgImage(forProposedRect: &rect, context: nil, hints: nil)
        bundleID = nil
        rawPath = nil
      } else {
        gladeImage = nil
        bundleID = value("bundleId")
        rawPath = value("path")
      }
      let taskID = ObjectIdentifier(task)
      activeTasks.insert(taskID)
      Task { [weak self] in
        let data = await Task.detached(priority: .userInitiated) {
          Self.loadIcon(gladeImage: gladeImage, bundleID: bundleID, rawPath: rawPath, size: size)
        }.value
        guard let self, self.activeTasks.remove(taskID) != nil else { return }
        if let data { Self.icons.setObject(data as NSData, forKey: cacheKey as NSString, cost: data.count) }
        self.deliver(data.map { ($0, "image/png") }, for: url, to: task)
      }
    case "thumb":
      picture(url, for: task)
    default:
      deliver(nil, for: url, to: task)
    }
  }

  /// `thumb?path=…&size=240` for a file in one of the scan’s sets, `thumb?asset=…` for
  /// a photo in one of the Photos library’s. Anything else gets nothing.
  private func picture(_ url: URL, for task: any WKURLSchemeTask) {
    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    func value(_ name: String) -> String? { query?.first { $0.name == name }?.value }
    let side = min(PhotoThumbnail.maximumSide, max(32, Int(value("size") ?? "") ?? 240))
    let path = value("path"), asset = value("asset")
    guard let model, path.map(model.mayShowPicture) ?? asset.map(model.mayShowPhoto) ?? false else {
      deliver(nil, for: url, to: task)
      return
    }
    let cacheKey = "\(model.scanRevision)|\(url.absoluteString)" as NSString
    if let cached = Self.pictures.object(forKey: cacheKey) {
      deliver((cached as Data, "image/png"), for: url, to: task)
      return
    }
    if model.isDemo {
      let data = path.map { model.samplePicture(path: $0, side: side) } ?? asset.flatMap { model.samplePicture(asset: $0, side: side) }
      deliver(data.map { ($0, "image/png") }, for: url, to: task)
      return
    }
    let config = model.config
    let taskID = ObjectIdentifier(task)
    activeTasks.insert(taskID)
    Task { [weak self] in
      let data: Data? = if let path {
        await Task.detached(priority: .userInitiated) {
          PhotoThumbnail.png(path: path, side: side, protection: Protection(config: config))
        }.value
      } else if let asset {
        await PhotoLibraryScanner.thumbnail(id: asset, side: side)
      } else {
        nil
      }
      guard let self, self.activeTasks.remove(taskID) != nil else { return }
      if let data { Self.pictures.setObject(data as NSData, forKey: cacheKey, cost: data.count) }
      self.deliver(data.map { ($0, "image/png") }, for: url, to: task)
    }
  }

  func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
    activeTasks.remove(ObjectIdentifier(task))
  }

  private func deliver(_ resource: (Data, String)?, for url: URL, to task: any WKURLSchemeTask) {
    let cacheControl = switch url.host {
    case "icon": "public, max-age=3600"
    case "thumb": "private, max-age=600"
    default: "no-cache"
    }
    let headers = [
      "Content-Type": resource?.1 ?? "text/plain", "Cache-Control": cacheControl,
      "X-Content-Type-Options": "nosniff",
      "Content-Security-Policy": "default-src 'self'; img-src 'self' glade-app: data: blob:; style-src 'self' 'unsafe-inline'; font-src 'self' data:; connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'",
    ]
    guard let response = HTTPURLResponse(url: url, statusCode: resource == nil ? 404 : 200,
                                         httpVersion: nil, headerFields: headers) else {
      task.didFailWithError(URLError(.badServerResponse))
      return
    }
    task.didReceive(response)
    if let resource { task.didReceive(resource.0) }
    task.didFinish()
  }

  private func asset(_ url: URL) -> (Data, String)? {
    guard let root = Self.webUIRoot else { return nil }
    let path = url.path(percentEncoded: false)
    guard !path.split(separator: "/").contains(".."), !path.contains("\0") else { return nil }
    var file = root.appendingPathComponent(path).standardizedFileURL.resolvingSymlinksInPath()
    if file.pathExtension.isEmpty { file = root.appendingPathComponent("index.html") }
    guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
    let ext = file.pathExtension.lowercased()
    let mime = ["js": "application/javascript", "mjs": "application/javascript", "woff2": "font/woff2",
                "woff": "font/woff", "svg": "image/svg+xml", "css": "text/css", "json": "application/json"]
    return (data, mime[ext] ?? UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream")
  }

  nonisolated private static func loadIcon(gladeImage: CGImage?, bundleID: String?, rawPath: String?, size: Int) -> Data? {
    let source: CGImage?
    if let gladeImage {
      source = gladeImage
    } else {
      let bundle = bundleID.flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
      guard let path = bundle?.path ?? rawPath, path.hasPrefix("/"),
            FileManager.default.fileExists(atPath: path) else { return nil }
      let image = NSWorkspace.shared.icon(forFile: path)
      var rect = CGRect(x: 0, y: 0, width: size, height: size)
      source = image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }
    guard let source else { return nil }
    return rasterise(source, size: size)
  }

  nonisolated private static func rasterise(_ cgImage: CGImage, size: Int) -> Data? {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let context = CGContext(
      data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
      space: colorSpace, bitmapInfo: bitmapInfo
    ) else { return nil }
    context.interpolationQuality = .high
    context.draw(cgImage, in: CGRect(x: 0, y: 0, width: size, height: size))
    guard let scaled = context.makeImage() else { return nil }
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
    CGImageDestinationAddImage(destination, scaled, nil)
    guard CGImageDestinationFinalize(destination) else { return nil }
    return data as Data
  }
}
