// Rasterize the TUI character grid beside the browser screenshot from the same commit.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
let header = try String(contentsOf: folder.appendingPathComponent("driver.log"), encoding: .utf8)
    .components(separatedBy: "\n").first { $0.contains("host Miser") && $0.contains("model gpt-") }!
let model = header.components(separatedBy: "model ").last!
func rgb(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}
let mint = rgb(0x72ebc4), pale = rgb(0xf2f6fa), dim = rgb(0x9caec6)
let mono = NSFont(name: "Menlo", size: 14)!
let label = NSFont.monospacedSystemFont(ofSize: 17, weight: .medium)
func draw(_ text: String, _ x: Int, _ y: Int, _ font: NSFont, _ color: NSColor) {
    text.draw(at: NSPoint(x: x, y: y), withAttributes: [.font: font, .foregroundColor: color])
}
let timeline = try String(contentsOf: folder.appendingPathComponent("timeline.txt"), encoding: .utf8)
    .split(separator: "\n")
for (index, cue) in timeline.enumerated() {
    try autoreleasepool {
        let i = index + 1
        let focus = cue.split(separator: " ")[1]
        let name = String(format: "pair-%03d", i)
        let rows = try String(contentsOf: folder.appendingPathComponent(name + ".txt"), encoding: .utf8)
            .components(separatedBy: "\n")
        let web = NSImage(contentsOf: folder.appendingPathComponent(name + ".png"))!
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1728, pixelsHigh: 972,
                                      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                      isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        rgb(0x141c29).setFill()
        NSRect(x: 0, y: 0, width: 1728, height: 972).fill()
        draw("Micro", 48, 891, .systemFont(ofSize: 38, weight: .bold), pale)
        draw("Miser   /   OpenAI   /   " + model, 1256, 900, label, mint)
        draw("TUI", 48, 834, label, dim)
        draw("WEB", 880, 834, label, dim)
        for x in [48, 880] {
            let box = NSRect(x: x, y: 79, width: 800, height: 733)
            rgb(0x080f19).setFill()
            box.fill()
            if x == 880 { web.draw(in: box) }
            let active = x == 48 ? focus == "tui" : focus == "web"
            (active ? mint : rgb(0x354155)).setStroke()
            let border = NSBezierPath(rect: box.insetBy(dx: -1, dy: -1))
            border.lineWidth = 2
            border.stroke()
        }
        for (r, row) in rows.dropFirst().prefix(40).enumerated() {
            var color = pale
            if row.hasPrefix("=>") || r == 0 { color = mint }
            if row.hasPrefix("(You)") { color = rgb(0x94c6ff) }
            if row.hasPrefix(";") || row.hasPrefix("▸") || r == 39 { color = dim }
            if r == 36 { color = rgb(0x425875) }
            draw(row, 68, 781 - 18*r, mono, color)
        }
        draw(rows[0], 48, 24, .systemFont(ofSize: 25, weight: .medium), pale)
        NSGraphicsContext.restoreGraphicsState()
        try bitmap.representation(using: .png, properties: [:])!
            .write(to: folder.appendingPathComponent(String(format: "frame-%03d.png", i)))
    }
}
