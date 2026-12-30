// Makes Icon/AppIcon.icns from Icon/source.jpeg: the picture inside the rounded square
// that macOS app icons use (824 of 1024 points, with clear space around it).
// Run from the project folder: swift Icon/make-icon.swift
import AppKit

let source = NSImage(contentsOfFile: "Icon/source.jpeg")!
let canvas: CGFloat = 1024
let plate = CGRect(x: 100, y: 100, width: 824, height: 824)

let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(canvas), pixelsHigh: Int(canvas),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
bitmap.size = NSSize(width: canvas, height: canvas)
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
NSGraphicsContext.current?.imageInterpolation = .high
NSBezierPath(roundedRect: plate, xRadius: 185, yRadius: 185).addClip()
source.draw(in: plate, from: .zero, operation: .copy, fraction: 1)
NSGraphicsContext.current?.flushGraphics()

let iconset = "Icon/AppIcon.iconset"
try? FileManager.default.removeItem(atPath: iconset)
try FileManager.default.createDirectory(atPath: iconset, withIntermediateDirectories: true)
let master = iconset + "/icon_512x512@2x.png"
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: master))
