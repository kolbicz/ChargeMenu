// Draws the app icon and writes Resources/AppIcon.icns.
//   xcrun swift Tools/make-icon.swift      (run from the project root)
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func fillGradient(_ ctx: CGContext, _ path: CGPath, top: CGColor, bottom: CGColor) {
    let bounds = path.boundingBox
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                              colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: bounds.maxY), end: CGPoint(x: 0, y: bounds.minY), options: [])
    ctx.restoreGState()
}

/// Draws on a 1024-point canvas (origin bottom-left), scaled to `pixels`.
func drawIcon(pixels: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)

    // Background tile on the standard macOS icon grid, with a soft drop shadow.
    let tile = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.35))
    ctx.addPath(tile)
    ctx.setFillColor(color(0x1B1E27))
    ctx.fillPath()
    ctx.restoreGState()
    fillGradient(ctx, tile, top: color(0x3D4558), bottom: color(0x161920))

    // Battery outline and terminal.
    let body = CGRect(x: 226, y: 372, width: 530, height: 280)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: color(0x000000, 0.35))
    ctx.addPath(rounded(body, 70))
    ctx.setStrokeColor(color(0xF4F6FA))
    ctx.setLineWidth(30)
    ctx.strokePath()
    ctx.addPath(rounded(CGRect(x: 778, y: 464, width: 34, height: 96), 15))
    ctx.setFillColor(color(0xF4F6FA))
    ctx.fillPath()
    ctx.restoreGState()

    // Charge level: about three quarters full.
    let inner = body.insetBy(dx: 40, dy: 40)
    let level = CGRect(x: inner.minX, y: inner.minY, width: inner.width * 0.72, height: inner.height)
    fillGradient(ctx, rounded(level, 34), top: color(0x7BEA6C), bottom: color(0x28B454))

    return ctx.makeImage()!
}

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let dest = CGImageDestinationCreateWithURL(iconset.appendingPathComponent(name) as CFURL,
                                                   UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, drawIcon(pixels: points * scale), nil)
        CGImageDestinationFinalize(dest)
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
print(iconutil.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns" : "iconutil failed")
