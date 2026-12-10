// Draws the Keybearer app icon (vault dial + keyhole) and writes an .iconset.
// Usage: swift Scripts/make_icon.swift <output.iconset>
import AppKit
import CoreGraphics

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

func drawIcon(pixels: Int) -> CGImage {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(pixels) / 1024
    ctx.scaleBy(x: s, y: s)
    ctx.interpolationQuality = .high

    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil)
    let c = CGPoint(x: 512, y: 512)

    // Drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 30, color: color(0x000000, 0.35))
    ctx.addPath(squircle); ctx.setFillColor(color(0x1E1B4B)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(squircle); ctx.clip()

    // Background gradient: indigo → deep night
    let bg = CGGradient(colorsSpace: space, colors: [color(0x7C7CFF), color(0x4F46E5), color(0x1E1B4B)] as CFArray,
                        locations: [0, 0.45, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

    // Soft top highlight
    let glow = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.28), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 860), startRadius: 0,
                           endCenter: CGPoint(x: 512, y: 860), endRadius: 560, options: [])

    // Vault dial: ticks
    for i in 0..<60 {
        let angle = CGFloat(i) / 60 * 2 * .pi
        let major = i % 5 == 0
        let r1: CGFloat = major ? 318 : 328
        let r2: CGFloat = 352
        ctx.setStrokeColor(color(0xFFFFFF, major ? 0.55 : 0.22))
        ctx.setLineWidth(major ? 9 : 4.5)
        ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: c.x + r1 * sin(angle), y: c.y + r1 * cos(angle)))
        ctx.addLine(to: CGPoint(x: c.x + r2 * sin(angle), y: c.y + r2 * cos(angle)))
        ctx.strokePath()
    }

    // Dial ring
    ctx.setStrokeColor(color(0xFFFFFF, 0.16))
    ctx.setLineWidth(18)
    ctx.addEllipse(in: CGRect(x: c.x - 290, y: c.y - 290, width: 580, height: 580))
    ctx.strokePath()

    // Inner disc (glassy)
    ctx.saveGState()
    let disc = CGRect(x: c.x - 250, y: c.y - 250, width: 500, height: 500)
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 24, color: color(0x0B0A2A, 0.45))
    ctx.addEllipse(in: disc); ctx.setFillColor(color(0x312E81, 0.55)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addEllipse(in: disc); ctx.clip()
    let discGrad = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF, 0.20), color(0xFFFFFF, 0.02)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(discGrad, start: CGPoint(x: 512, y: 762), end: CGPoint(x: 512, y: 262), options: [])
    ctx.restoreGState()
    ctx.setStrokeColor(color(0xFFFFFF, 0.28)); ctx.setLineWidth(3)
    ctx.addEllipse(in: disc); ctx.strokePath()

    // Accent marker at 12 o'clock (teal)
    ctx.setFillColor(color(0x2DD4BF))
    ctx.addEllipse(in: CGRect(x: c.x - 17, y: c.y + 290 - 17, width: 34, height: 34))
    ctx.fillPath()

    // Keyhole
    let holeC = CGPoint(x: 512, y: 568)
    let circle = CGPath(ellipseIn: CGRect(x: holeC.x - 78, y: holeC.y - 78, width: 156, height: 156), transform: nil)
    let slot = CGMutablePath()
    slot.move(to: CGPoint(x: 512 - 34, y: holeC.y - 30))
    slot.addLine(to: CGPoint(x: 512 + 34, y: holeC.y - 30))
    slot.addLine(to: CGPoint(x: 512 + 62, y: 370))
    slot.addQuadCurve(to: CGPoint(x: 512 + 44, y: 348), control: CGPoint(x: 512 + 66, y: 348))
    slot.addLine(to: CGPoint(x: 512 - 44, y: 348))
    slot.addQuadCurve(to: CGPoint(x: 512 - 62, y: 370), control: CGPoint(x: 512 - 66, y: 348))
    slot.closeSubpath()
    let parts: [CGPath] = [circle, slot]

    // Shadow once for the union (transparency layer), then gradient per part.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: color(0x0B0A2A, 0.5))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)
    let khGrad = CGGradient(colorsSpace: space, colors: [color(0xFFFFFF), color(0xDCE0FF)] as CFArray, locations: [0, 1])!
    for part in parts {
        ctx.saveGState()
        ctx.addPath(part); ctx.clip()
        ctx.drawLinearGradient(khGrad, start: CGPoint(x: 512, y: 646), end: CGPoint(x: 512, y: 348), options: [])
        ctx.restoreGState()
    }
    ctx.endTransparencyLayer()
    ctx.restoreGState()

    ctx.restoreGState()

    // Fine inner border
    ctx.addPath(squircle)
    ctx.setStrokeColor(color(0xFFFFFF, 0.14)); ctx.setLineWidth(3); ctx.strokePath()

    return ctx.makeImage()!
}

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset")
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = base * scale
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        let rep = NSBitmapImageRep(cgImage: drawIcon(pixels: px))
        try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
    }
}
print("iconset written to \(out.path)")
