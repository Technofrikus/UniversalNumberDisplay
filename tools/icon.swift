// Zeichnet das App-Icon (Instrument mit Skala und Zeiger) in den Asset-Katalog.
// Aufruf aus dem Projektordner: swift tools/icon.swift
import AppKit

let folder = URL(fileURLWithPath: "app/App/Assets.xcassets/AppIcon.appiconset")

/// Zeichnet im Koordinatensystem 1024 × 1024, Ursprung unten links.
func draw(_ context: CGContext) {
    func gray(_ white: CGFloat) -> CGColor { CGColor(gray: white, alpha: 1) }
    func rounded(_ rect: CGRect, _ radius: CGFloat, _ color: CGColor) {
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.setFillColor(color)
        context.fillPath()
    }
    func disc(_ center: CGPoint, _ radius: CGFloat, _ color: CGColor) {
        context.setFillColor(color)
        context.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius,
                                       width: 2 * radius, height: 2 * radius))
    }
    // Rahmen und Skalenblatt nach dem Raster für macOS-Icons
    rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185, gray(0.13))
    rounded(CGRect(x: 168, y: 168, width: 688, height: 688), 92, gray(0.95))

    let pivot = CGPoint(x: 718, y: 306)
    func point(_ degrees: CGFloat, _ radius: CGFloat) -> CGPoint {
        let angle = degrees * .pi / 180
        return CGPoint(x: pivot.x + radius * cos(angle), y: pivot.y + radius * sin(angle))
    }
    func line(_ from: CGPoint, _ to: CGPoint, _ width: CGFloat, _ color: CGColor) {
        context.setLineCap(.round)
        context.setLineWidth(width)
        context.setStrokeColor(color)
        context.move(to: from)
        context.addLine(to: to)
        context.strokePath()
    }
    // Viertelkreis-Skala: 0 % links, 100 % oben
    for step in 0...4 {
        let degrees = 180 - CGFloat(step) * 22.5
        line(point(degrees, 400), point(degrees, 484), 30, gray(0.13))
    }
    let needle = CGColor(srgbRed: 0.91, green: 0.33, blue: 0.15, alpha: 1)
    line(pivot, point(123, 372), 30, needle)
    disc(pivot, 72, gray(0.13))
    disc(pivot, 24, gray(0.95))
}

func png(_ size: Int) -> Data {
    let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    draw(context)
    return NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
}

try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
var images: [String] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)@\(scale)x.png"
        try png(points * scale).write(to: folder.appending(path: name))
        images.append(#"    { "filename" : "\#(name)", "idiom" : "mac", "scale" : "\#(scale)x", "size" : "\#(points)x\#(points)" }"#)
    }
}
let info = #""info" : { "author" : "xcode", "version" : 1 }"#
try "{\n  \"images\" : [\n\(images.joined(separator: ",\n"))\n  ],\n  \(info)\n}\n"
    .write(to: folder.appending(path: "Contents.json"), atomically: true, encoding: .utf8)
try "{\n  \(info)\n}\n".write(to: folder.deletingLastPathComponent().appending(path: "Contents.json"),
                              atomically: true, encoding: .utf8)
