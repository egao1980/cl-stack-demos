// Rasterize the 80×24 snapshots from ui.sh, one PNG per screen.
import AppKit

let args = CommandLine.arguments
let frames = try String(contentsOfFile: args[1], encoding: .utf8)
    .components(separatedBy: "\n--- ").dropFirst()
let folder = URL(fileURLWithPath: args[2])
let font = NSFont(name: "Menlo", size: 18)!
let accent = NSColor(srgbRed: 0.45, green: 0.89, blue: 0.75, alpha: 1)
for (index, frame) in frames.enumerated() {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 960, pixelsHigh: 640,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                  isPlanar: false, colorSpaceName: .deviceRGB,
                                  bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor(srgbRed: 0.055, green: 0.08, blue: 0.12, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: 960, height: 640).fill()
    let lines = frame.components(separatedBy: "\n")
    let caption = lines[0].replacingOccurrences(of: " ---", with: "")
    let title = "MICRO    /    \(index+1)    \(caption)"
    title.draw(at: NSPoint(x: 36, y: 593), withAttributes: [.font: font, .foregroundColor: accent])
    for (row, line) in lines.dropFirst().prefix(24).enumerated() {
        let color = line.contains("=>") ? accent : NSColor.white
        line.draw(at: NSPoint(x: 36, y: 548 - row * 23),
                  withAttributes: [.font: font, .foregroundColor: color])
    }
    NSGraphicsContext.restoreGraphicsState()
    let file = folder.appendingPathComponent("frame-\(index).png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: file)
}
