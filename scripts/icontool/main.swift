import AppKit

// Renders NBar's artwork from BrandMark.
//
//   icontool iconset <output.iconset>   App icon in every size iconutil needs
//   icontool icon <output.png> <pixels> One square icon
//   icontool banner <output.png>        The README banner

func bitmap(width: Int, height: Int, draw: (CGRect) -> Void) -> Data {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { fatalError("Cannot allocate \(width)x\(height) bitmap") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    draw(CGRect(x: 0, y: 0, width: width, height: height))
    NSGraphicsContext.restoreGraphicsState()
    guard let png = rep.representation(using: .png, properties: [:]) else { fatalError("Cannot encode PNG") }
    return png
}

/// The macOS icon grid: artwork occupies 824 of 1024 points.
func drawIcon(in canvas: CGRect) {
    let inset = canvas.width * 100 / 1024
    BrandMark.drawBadge(in: canvas.insetBy(dx: inset, dy: inset), includesShadow: canvas.width >= 64)
}

func writeIconset(to output: URL) throws {
    try? FileManager.default.removeItem(at: output)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    let sizes: [(String, Int)] = [
        ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
        ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256),
        ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024)
    ]
    for (name, pixels) in sizes {
        try bitmap(width: pixels, height: pixels, draw: drawIcon).write(to: output.appendingPathComponent("\(name).png"))
    }
}

func text(_ string: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, kern: CGFloat = 0) -> NSAttributedString {
    NSAttributedString(string: string, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: color,
        .kern: kern
    ])
}

func roundedRect(_ rect: CGRect, radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

/// A 1280×640 banner: brand on the left, a stylized NBar panel on the right.
/// The panel uses abstract rows so no real app names or icons appear.
func drawBanner(in canvas: CGRect) {
    NSGradient(colors: [
        NSColor(srgbRed: 0.07, green: 0.06, blue: 0.16, alpha: 1),
        NSColor(srgbRed: 0.14, green: 0.10, blue: 0.34, alpha: 1)
    ])?.draw(in: canvas, angle: -35)

    // A soft glow behind the panel.
    NSGradient(colors: [Palette.gradientTop.withAlphaComponent(0.45), Palette.gradientTop.withAlphaComponent(0)])?
        .draw(in: NSBezierPath(ovalIn: CGRect(x: 640, y: 40, width: 640, height: 640)), relativeCenterPosition: .zero)

    // Brand.
    drawIcon(in: CGRect(x: 92, y: 346, width: 168, height: 168))
    text("NBar", size: 112, weight: .heavy, color: .white, kern: -3).draw(at: NSPoint(x: 100, y: 196))
    text("Your menu bar, in a column.", size: 34, weight: .semibold, color: NSColor.white.withAlphaComponent(0.92))
        .draw(at: NSPoint(x: 104, y: 146))
    text("刘海再也挡不住你的菜单栏图标", size: 26, weight: .regular, color: NSColor.white.withAlphaComponent(0.6))
        .draw(at: NSPoint(x: 104, y: 104))

    // Menu bar strip with the notch, NBar's capsule and system items.
    let bar = CGRect(x: 690, y: 548, width: 540, height: 40)
    NSColor.white.withAlphaComponent(0.10).setFill()
    roundedRect(bar, radius: 12).fill()
    NSColor.black.setFill()
    roundedRect(CGRect(x: 760, y: 552, width: 150, height: 40), radius: 14).fill()
    let capsule = CGRect(x: 930, y: 554, width: 52, height: 28)
    NSColor.white.withAlphaComponent(0.22).setFill()
    roundedRect(capsule, radius: 14).fill()
    BrandMark.draw(in: CGRect(x: capsule.midX - 10, y: capsule.midY - 10, width: 20, height: 20), color: .white)
    for (index, width) in [26, 22, 30, 72].enumerated() {
        let x = 1000 + CGFloat([0, 40, 76, 120][index])
        NSColor.white.withAlphaComponent(0.55).setFill()
        roundedRect(CGRect(x: x, y: 562, width: CGFloat(width), height: 12), radius: 6).fill()
    }

    // The panel.
    let panel = CGRect(x: 780, y: 92, width: 360, height: 430)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.5)
    shadow.shadowBlurRadius = 40
    shadow.shadowOffset = NSSize(width: 0, height: -16)
    shadow.set()
    NSColor(srgbRed: 0.97, green: 0.97, blue: 0.99, alpha: 0.96).setFill()
    roundedRect(panel, radius: 22).fill()
    NSGraphicsContext.restoreGraphicsState()

    // Header: badge, title, search field.
    BrandMark.drawBadge(in: CGRect(x: panel.minX + 20, y: panel.maxY - 58, width: 36, height: 36))
    text("NBar", size: 19, weight: .semibold, color: NSColor(white: 0.1, alpha: 1))
        .draw(at: NSPoint(x: panel.minX + 68, y: panel.maxY - 44))
    text("8 icons collapsed", size: 13, weight: .regular, color: NSColor(white: 0.45, alpha: 1))
        .draw(at: NSPoint(x: panel.minX + 68, y: panel.maxY - 62))
    NSColor(white: 0, alpha: 0.06).setFill()
    roundedRect(CGRect(x: panel.minX + 18, y: panel.maxY - 108, width: panel.width - 36, height: 34), radius: 10).fill()
    text("Search", size: 14, weight: .regular, color: NSColor(white: 0.55, alpha: 1))
        .draw(at: NSPoint(x: panel.minX + 34, y: panel.maxY - 99))

    // Rows: colored app tiles with neutral text bars.
    let tiles: [NSColor] = [
        NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1),
        NSColor(srgbRed: 0.30, green: 0.55, blue: 1.00, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.58, blue: 0.20, alpha: 1),
        NSColor(srgbRed: 0.62, green: 0.40, blue: 0.98, alpha: 1),
        NSColor(srgbRed: 0.95, green: 0.30, blue: 0.40, alpha: 1)
    ]
    let titleWidths: [CGFloat] = [120, 160, 96, 140, 110]
    for (index, color) in tiles.enumerated() {
        let rowTop = panel.maxY - 130 - CGFloat(index) * 58
        let row = CGRect(x: panel.minX + 10, y: rowTop - 52, width: panel.width - 20, height: 52)
        let selected = index == 1
        if selected {
            NSColor.controlAccentColor.usingColorSpace(.sRGB)?.setFill()
            roundedRect(row, radius: 12).fill()
        }
        color.setFill()
        roundedRect(CGRect(x: row.minX + 12, y: row.midY - 16, width: 32, height: 32), radius: 8).fill()
        (selected ? NSColor.white : NSColor(white: 0.15, alpha: 1)).setFill()
        roundedRect(CGRect(x: row.minX + 58, y: row.midY + 2, width: titleWidths[index], height: 10), radius: 5).fill()
        (selected ? NSColor.white.withAlphaComponent(0.7) : NSColor(white: 0.7, alpha: 1)).setFill()
        roundedRect(CGRect(x: row.minX + 58, y: row.midY - 12, width: titleWidths[index] * 0.6, height: 7), radius: 3.5).fill()
        if selected {
            text("↩", size: 16, weight: .semibold, color: .white).draw(at: NSPoint(x: row.maxX - 30, y: row.midY - 10))
        }
    }
}

let arguments = CommandLine.arguments
guard arguments.count >= 3 else {
    fputs("usage: icontool iconset <dir> | icon <png> <pixels> | banner <png>\n", stderr)
    exit(2)
}
let output = URL(fileURLWithPath: arguments[2])
switch arguments[1] {
case "iconset":
    try writeIconset(to: output)
case "icon":
    let pixels = Int(arguments.count > 3 ? arguments[3] : "512") ?? 512
    try bitmap(width: pixels, height: pixels, draw: drawIcon).write(to: output)
case "banner":
    try bitmap(width: 1280, height: 640, draw: drawBanner).write(to: output)
default:
    fputs("unknown mode \(arguments[1])\n", stderr)
    exit(2)
}
print(output.path)
