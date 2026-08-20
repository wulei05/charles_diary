import AppKit

// Renders a 1024×1024 macOS app-icon master PNG.
// Concept: squircle with a day-cycle gradient (morning → evening) and a
// white journal/timeline glyph — fits a daily activity-review diary.

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
let symbolName = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "book.pages.fill"
let size = CGFloat(1024)

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

// Squircle background
let inset: CGFloat = 96
let rect = NSRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let radius: CGFloat = 196
let squircle = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

// Day-cycle gradient: warm sunrise (top) → violet → deep evening indigo (bottom)
ctx.saveGState()
squircle.addClip()
let grad = NSGradient(colors: [
    NSColor(srgbRed: 1.00, green: 0.62, blue: 0.36, alpha: 1),   // sunrise amber
    NSColor(srgbRed: 0.83, green: 0.38, blue: 0.72, alpha: 1),   // magenta dusk
    NSColor(srgbRed: 0.36, green: 0.31, blue: 0.86, alpha: 1)    // evening indigo
])!
grad.draw(in: rect, angle: -90)

// Soft top-left sheen for depth
let sheen = NSGradient(colors: [
    NSColor(white: 1, alpha: 0.28), NSColor(white: 1, alpha: 0.0)
])!
sheen.draw(from: NSPoint(x: rect.minX + 120, y: rect.maxY - 120),
           to: NSPoint(x: rect.midX, y: rect.midY),
           options: [])
ctx.restoreGState()

// White journal glyph with a soft shadow
let shadow = NSShadow()
shadow.shadowColor = NSColor(white: 0, alpha: 0.28)
shadow.shadowBlurRadius = 26
shadow.shadowOffset = NSSize(width: 0, height: -14)
shadow.set()

let cfg = NSImage.SymbolConfiguration(pointSize: 500, weight: .semibold)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
if let base = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil),
   let sym = base.withSymbolConfiguration(cfg) {
    let s = sym.size
    let r = NSRect(x: (size - s.width) / 2, y: (size - s.height) / 2 - 6,
                   width: s.width, height: s.height)
    sym.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1.0)
}

NSGraphicsContext.restoreGraphicsState()

guard let data = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write("failed to encode PNG\n".data(using: .utf8)!)
    exit(1)
}
try! data.write(to: URL(fileURLWithPath: outPath))
print("wrote \(outPath)")
