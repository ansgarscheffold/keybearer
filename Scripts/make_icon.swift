// Renders Scripts/AppIcon.svg (SVG filters → via WebKit, transparent background) and writes an .iconset.
// Usage: swift Scripts/make_icon.swift <output.iconset> [preview.png]
import AppKit
import WebKit

let args = CommandLine.arguments
let scriptDir = URL(fileURLWithPath: args[0]).deletingLastPathComponent()
let outDir = URL(fileURLWithPath: args.count > 1 ? args[1] : "AppIcon.iconset")
let svg = try! String(contentsOf: scriptDir.appendingPathComponent("AppIcon.svg"), encoding: .utf8)

// Snapshot is taken at 2x, so a 512 pt view yields the 1024 px master.
let view = WKWebView(frame: NSRect(x: 0, y: 0, width: 512, height: 512))
view.setValue(false, forKey: "drawsBackground")
let html = "<html><body style='margin:0;background:transparent'><div style='width:512px;height:512px'>"
    + svg.replacingOccurrences(of: "width=\"1024\" height=\"1024\"", with: "width=\"512\" height=\"512\"") + "</div></body></html>"

func write(_ cg: CGImage, px: Int, to url: URL) {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: px, height: px))
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!.write(to: url)
}

final class Delegate: NSObject, WKNavigationDelegate {
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            let cfg = WKSnapshotConfiguration(); cfg.snapshotWidth = 1024
            w.takeSnapshot(with: cfg) { img, _ in
                guard let img = img, var rect = Optional(CGRect(x: 0, y: 0, width: img.size.width, height: img.size.height)),
                      let master = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) else { print("render failed"); exit(1) }
                try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
                for base in [16, 32, 128, 256, 512] {
                    for scale in [1, 2] {
                        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
                        write(master, px: base * scale, to: outDir.appendingPathComponent(name))
                    }
                }
                if args.count > 2 { write(master, px: 1024, to: URL(fileURLWithPath: args[2])) }
                print("iconset written to \(outDir.path)"); exit(0)
            }
        }
    }
}
let delegate = Delegate()
view.navigationDelegate = delegate
let app = NSApplication.shared
let win = NSWindow(contentRect: NSRect(x: -3000, y: -3000, width: 512, height: 512), styleMask: [.borderless], backing: .buffered, defer: false)
win.isOpaque = false; win.backgroundColor = .clear; win.contentView = view; win.orderBack(nil)
view.loadHTMLString(html, baseURL: nil)
app.run()
