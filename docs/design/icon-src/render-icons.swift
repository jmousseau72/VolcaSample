// Draws the SVG files beside this script into an iconset each for the app, library files and songs.
// Run it through docs/design/icon-src/build-icons.sh.
import AppKit

let sources = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])

func render(_ name: String, pixels: Int, to url: URL) throws {
    let file = sources.appendingPathComponent("\(name).svg")
    guard let image = NSImage(contentsOf: file), image.isValid,
          let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fatalError("Cannot draw \(file.path)")
    }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
    NSGraphicsContext.current = nil
    let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
    try png.write(to: url)
}

for kind in ["app", "library", "song"] {
    for points in [16, 32, 128, 256, 512] {
        // 16 and 32 pt have their own drawings. Everything larger uses the full one.
        let name = points <= 32 ? "\(kind)-\(points)-light" : "\(kind)-light"
        for scale in [1, 2] {
            let file = "\(kind).iconset/icon_\(points)x\(points)\(scale == 1 ? "" : "@2x").png"
            try render(name, pixels: points * scale, to: output.appendingPathComponent(file))
        }
    }
}
