import AppKit

/// Opt-in: fetches a service's icon directly from its own domain (never via a third-party
/// favicon service), normalised to a 64 px PNG. Only the domain is contacted, no cookies.
enum FaviconFetcher {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.httpCookieStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config)
    }()

    static func fetch(domain: String) async -> Data? {
        let base = domain.hasPrefix("http") ? domain : "https://\(domain)"
        for path in ["/apple-touch-icon.png", "/apple-touch-icon-precomposed.png", "/favicon.ico", "/favicon.png"] {
            guard let url = URL(string: base + path),
                  let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  data.count < 2_000_000,
                  let image = NSImage(data: data),
                  let png = normalized(image) else { continue }
            return png
        }
        return nil
    }

    private static func normalized(_ image: NSImage) -> Data? {
        let best = image.representations.max { $0.pixelsWide < $1.pixelsWide }
        guard let best, best.pixelsWide >= 16 || image.size.width >= 16 else { return nil }
        let size = 64
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
