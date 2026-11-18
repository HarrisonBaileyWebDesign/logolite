// Draws the LogoLite app icon (1024×1024 PNG): a dark lid with a glowing dot.
// Usage: swift make_icon.swift out.png
import AppKit

let px = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

// macOS icon grid: 824 px body, 100 px margin
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
ctx.addPath(CGPath(roundedRect: body, cornerWidth: 186, cornerHeight: 186, transform: nil))
ctx.clip()

let bg = CGGradient(colorsSpace: srgb, colors: [
    CGColor(srgbRed: 0.20, green: 0.24, blue: 0.31, alpha: 1),
    CGColor(srgbRed: 0.08, green: 0.10, blue: 0.14, alpha: 1)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])

let c = CGPoint(x: 512, y: 512)
let glow = CGGradient(colorsSpace: srgb, colors: [
    CGColor(srgbRed: 0.93, green: 0.95, blue: 1, alpha: 0.65),
    CGColor(srgbRed: 0.75, green: 0.83, blue: 1, alpha: 0.18),
    CGColor(srgbRed: 0.6, green: 0.7, blue: 1, alpha: 0)] as CFArray, locations: [0, 0.45, 1])!
ctx.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: 360, options: [])

ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.98, blue: 1, alpha: 1))
ctx.fillEllipse(in: CGRect(x: 512 - 92, y: 512 - 92, width: 184, height: 184))

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
