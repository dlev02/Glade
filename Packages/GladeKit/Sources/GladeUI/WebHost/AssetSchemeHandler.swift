import AppKit
import UniformTypeIdentifiers
import WebKit

/// Only the bundled frontend can supply executable content. Icons are rasterised
/// here so a file URL (or a file's contents) never reaches the web process.
final class AssetSchemeHandler: NSObject, WKURLSchemeHandler {
  static let scheme = "glade-app"
  private let icons = NSCache<NSString, NSData>()

  override init() {
    super.init()
    icons.totalCostLimit = 16 * 1024 * 1024
  }

  func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
    guard let url = task.request.url else {
      task.didFailWithError(URLError(.badURL))
      return
    }
    let resource: (Data, String)?
    switch url.host {
    case "ui": resource = asset(url)
    case "icon": resource = icon(url).map { ($0, "image/png") }
    default: resource = nil
    }
    let cacheControl = url.host == "icon" ? "public, max-age=3600" : "no-cache"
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

  func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
    // Responses finish synchronously, so there is no outstanding work to cancel.
  }

  private func asset(_ url: URL) -> (Data, String)? {
    guard let root = Bundle.module.url(forResource: "WebUI", withExtension: nil)?.resolvingSymlinksInPath() else { return nil }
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

  private func icon(_ url: URL) -> Data? {
    let key = url.absoluteString as NSString
    if let cached = icons.object(forKey: key) { return cached as Data }
    let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
    func value(_ name: String) -> String? { query?.first { $0.name == name }?.value }
    let size = min(512, max(1, Int(value("size") ?? "") ?? 64))
    let image: NSImage
    if value("app") == "glade" {
      image = NSApp.applicationIconImage
    } else {
      let bundle = value("bundleId").flatMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
      guard let path = bundle?.path ?? value("path"), path.hasPrefix("/"),
            FileManager.default.fileExists(atPath: path) else { return nil }
      image = NSWorkspace.shared.icon(forFile: path)
    }
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
      bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    image.draw(in: CGRect(x: 0, y: 0, width: size, height: size))
    NSGraphicsContext.restoreGraphicsState()
    guard let data = bitmap.representation(using: .png, properties: [:]) else { return nil }
    icons.setObject(data as NSData, forKey: key, cost: data.count)
    return data
  }
}
