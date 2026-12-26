import AppKit
import CoreGraphics
import Foundation

// Renders a crisp 1024x1024 macOS-style squircle app icon for Antigravity Usage
guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: make_icon.swift <output_png_path>\n", stderr)
    exit(1)
}

let outputPath = CommandLine.arguments[1]
let size = 1024
let rect = CGRect(x: 0, y: 0, width: size, height: size)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to create bitmap\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Failed to create graphics context\n", stderr)
    exit(1)
}
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

// Squircle-like rounded rect inset for macOS icon grid
let iconRect = rect.insetBy(dx: 88, dy: 88)
let cornerRadius: CGFloat = 196
let path = NSBezierPath(roundedRect: iconRect, xRadius: cornerRadius, yRadius: cornerRadius)

cg.saveGState()
path.addClip()

// Deep slate-indigo gradient backdrop
let colorSpace = CGColorSpaceCreateDeviceRGB()
let bgColors = [
    NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.22, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.13, green: 0.12, blue: 0.30, alpha: 1.0).cgColor,
    NSColor(calibratedRed: 0.07, green: 0.19, blue: 0.26, alpha: 1.0).cgColor
] as CFArray
if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
    cg.drawLinearGradient(
        bgGradient,
        start: CGPoint(x: iconRect.minX, y: iconRect.maxY),
        end: CGPoint(x: iconRect.maxX, y: iconRect.minY),
        options: []
    )
}

// Soft glowing radial aura
let glowColors = [
    NSColor(calibratedRed: 0.38, green: 0.56, blue: 1.0, alpha: 0.45).cgColor,
    NSColor(calibratedRed: 0.38, green: 0.56, blue: 1.0, alpha: 0.0).cgColor
] as CFArray
if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
    cg.drawRadialGradient(
        glow,
        startCenter: CGPoint(x: 512, y: 540),
        startRadius: 20,
        endCenter: CGPoint(x: 512, y: 540),
        endRadius: 380,
        options: []
    )
}

// Outer progress gauge ring (5h + weekly visual motif)
let center = CGPoint(x: 512, y: 512)
let outerRadius: CGFloat = 275
cg.setLineCap(.round)

// Track
cg.setStrokeColor(NSColor.white.withAlphaComponent(0.14).cgColor)
cg.setLineWidth(44)
cg.addArc(center: center, radius: outerRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
cg.strokePath()

// Emerald active arc (~88%)
cg.setStrokeColor(NSColor(calibratedRed: 0.20, green: 0.85, blue: 0.62, alpha: 1.0).cgColor)
cg.setLineWidth(44)
cg.addArc(
    center: center,
    radius: outerRadius,
    startAngle: .pi * 0.5,
    endAngle: .pi * 0.5 - .pi * 1.65,
    clockwise: true
)
cg.strokePath()

// Inner secondary ring
let innerRadius: CGFloat = 195
cg.setStrokeColor(NSColor.white.withAlphaComponent(0.12).cgColor)
cg.setLineWidth(30)
cg.addArc(center: center, radius: innerRadius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
cg.strokePath()

cg.setStrokeColor(NSColor(calibratedRed: 0.45, green: 0.60, blue: 1.0, alpha: 1.0).cgColor)
cg.setLineWidth(30)
cg.addArc(
    center: center,
    radius: innerRadius,
    startAngle: .pi * 0.5,
    endAngle: .pi * 0.5 - .pi * 1.15,
    clockwise: true
)
cg.strokePath()

// Center 4-point Antigravity star sparkle
let star = NSBezierPath()
let rOuter: CGFloat = 96
let rInner: CGFloat = 26
for i in 0..<8 {
    let angle = CGFloat(i) * (.pi / 4.0) - (.pi / 2.0)
    let r = (i % 2 == 0) ? rOuter : rInner
    let pt = CGPoint(x: center.x + cos(angle) * r, y: center.y + sin(angle) * r)
    if i == 0 {
        star.move(to: pt)
    } else {
        star.line(to: pt)
    }
}
star.close()
NSColor.white.setFill()
star.fill()

cg.restoreGState()

// Subtle specular rim highlight
NSColor.white.withAlphaComponent(0.22).setStroke()
path.lineWidth = 6
path.stroke()

NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outputPath))
