import AppKit

let picture = NSImage(contentsOfFile: CommandLine.arguments[1])!

func drawn(_ side: Int) -> Data {
    let sheet = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
    NSGraphicsContext.current!.imageInterpolation = .high
    let unit = CGFloat(side) / 1024
    let tile = NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
    let outline = NSBezierPath(roundedRect: tile, xRadius: 185 * unit, yRadius: 185 * unit)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: 0.3)
    shadow.shadowBlurRadius = 24 * unit
    shadow.shadowOffset = NSSize(width: 0, height: -10 * unit)
    shadow.set()
    NSColor.white.setFill()
    outline.fill()
    NSGraphicsContext.restoreGraphicsState()
    outline.addClip()
    picture.draw(in: tile)
    return sheet.representation(using: .png, properties: [:])!
}

let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for side in [16, 32, 128, 256, 512] {
    try drawn(side).write(to: folder.appending(path: "icon_\(side)x\(side).png"))
    try drawn(side * 2).write(to: folder.appending(path: "icon_\(side)x\(side)@2x.png"))
}
let pack = Process()
pack.executableURL = URL(filePath: "/usr/bin/iconutil")
pack.arguments = ["-c", "icns", folder.path(), "-o", "assets/AppIcon.icns"]
try pack.run()
pack.waitUntilExit()
try drawn(256).write(to: URL(filePath: "assets/icon.png"))
try FileManager.default.removeItem(at: folder)
exit(pack.terminationStatus)
