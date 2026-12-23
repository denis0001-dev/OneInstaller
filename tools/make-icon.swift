#!/usr/bin/env swift
// Renders the OneInstaller app icon master: purple superellipse squircle
// gradient + arrowshape.down.fill glyph, then writes AppIcon* PNGs.
import AppKit

setbuf(stdout, nil)
let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// Superellipse (iOS-style squircle) path, continuous curvature.
func squirclePath(in rect: CGRect) -> NSBezierPath {
    let n: CGFloat = 5.0 // Apple-ish squircle exponent
    let a = rect.width / 2, b = rect.height / 2
    let c = rect.midX, d = rect.midY
    let steps = 720
    let path = NSBezierPath()
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * .pi * 2
        let ct = cos(t), st = sin(t)
        let x = c + a * pow(abs(ct), 2 / n) * (ct < 0 ? -1 : 1)
        let y = d + b * pow(abs(st), 2 / n) * (st < 0 ? -1 : 1)
        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.line(to: CGPoint(x: x, y: y)) }
    }
    path.close()
    return path
}

let rect = CGRect(x: 0, y: 0, width: size, height: size)
let squircle = squirclePath(in: rect)

// Purple gradient: cooler violet top -> deeper purple bottom.
ctx.saveGState()
squircle.addClip()
let cs = CGColorSpaceCreateDeviceRGB()
let grad = CGGradient(colorsSpace: cs, colors: [
    CGColor(red: 0.62, green: 0.35, blue: 0.96, alpha: 1), // top: cool violet
    CGColor(red: 0.50, green: 0.24, blue: 0.90, alpha: 1), // middle
    CGColor(red: 0.38, green: 0.18, blue: 0.78, alpha: 1), // bottom: deep purple
] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: size / 2, y: size), end: CGPoint(x: size / 2, y: 0), options: [])
// Subtle top sheen.
let sheen = CGGradient(colorsSpace: cs, colors: [
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.18),
    CGColor(red: 1, green: 1, blue: 1, alpha: 0),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: size / 2, y: size), end: CGPoint(x: size / 2, y: size * 0.55), options: [])
ctx.restoreGState()

// Inner soft edge (glass-like rim light).
ctx.saveGState()
ctx.addPath(squircle.cgPath)
ctx.setLineWidth(size * 0.01)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.12))
ctx.strokePath()
ctx.restoreGState()

// Glyph: arrowshape.down.fill in SF Symbols, white, ~55% of canvas.
let config = NSImage.SymbolConfiguration(pointSize: size * 0.55, weight: .bold)
if let base = NSImage(systemSymbolName: "arrowshape.down.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
    let tw = base.size.width, th = base.size.height
    let tinted = NSImage(size: NSSize(width: tw, height: th))
    tinted.lockFocus()
    base.draw(in: NSRect(x: 0, y: 0, width: tw, height: th))
    NSColor.white.set()
    NSRect(x: 0, y: 0, width: tw, height: th).fill(using: .sourceAtop)
    tinted.unlockFocus()
    tinted.draw(in: CGRect(x: (size - tw) / 2, y: (size - th) / 2, width: tw, height: th), from: .zero, operation: .sourceOver, fraction: 1.0)
} else {
    print("symbol not found")
    exit(1)
}

img.unlockFocus()

// Write PNG.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
let tiff = img.tiffRepresentation!
let rep = NSBitmapImageRep(data: tiff)!
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: out)
print("wrote \(out.path)")

// --- Icon Composer bundle (true Liquid Glass layered icon, iOS 26+) ---
let iconDir = URL(fileURLWithPath: CommandLine.arguments[2]) // AppIcon.icon/
let assets = iconDir.appendingPathComponent("Assets")
try? FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

// Foreground layer: transparent canvas, white glyph ~66% of the icon.
let fg = NSImage(size: NSSize(width: size, height: size))
fg.lockFocus()
if let base = NSImage(systemSymbolName: "arrowshape.down.fill", accessibilityDescription: nil)?
    .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size * 0.66, weight: .bold)) {
    let tw = base.size.width, th = base.size.height
    let tinted = NSImage(size: NSSize(width: tw, height: th))
    tinted.lockFocus()
    base.draw(in: NSRect(x: 0, y: 0, width: tw, height: th))
    NSColor.white.set()
    NSRect(x: 0, y: 0, width: tw, height: th).fill(using: .sourceAtop)
    tinted.unlockFocus()
    tinted.draw(in: CGRect(x: (size - tw) / 2, y: (size - th) / 2, width: tw, height: th),
                from: .zero, operation: .sourceOver, fraction: 1.0)
}
fg.unlockFocus()
let fgRep = NSBitmapImageRep(data: fg.tiffRepresentation!)!
try! fgRep.representation(using: .png, properties: [:])!
    .write(to: assets.appendingPathComponent("foreground.png"))

let iconJSON = """
{
  "fill": {
    "linear-gradient": [
      "srgb:0.545,0.361,0.965,1.000",
      "srgb:0.420,0.200,0.850,1.000"
    ],
    "orientation": { "start": { "x": 0.5, "y": 0 }, "stop": { "x": 0.5, "y": 1 } }
  },
  "groups": [
    {
      "name": "Glyph",
      "layers": [
        { "name": "Arrow", "glass": true, "image-name": "foreground.png" }
      ],
      "lighting": "individual",
      "specular": true,
      "shadow": { "kind": "neutral", "opacity": 0.5 },
      "translucency": { "enabled": true, "value": 0.4 }
    }
  ],
  "supported-platforms": { "squares": "shared" }
}
"""
try! iconJSON.write(to: iconDir.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
print("wrote \(iconDir.path)")