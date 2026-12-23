#!/usr/bin/env swift
// Renders the OneInstaller icon the way iOS 26 composites it on the home
// screen: transparent canvas, squircle mask (Apple's continuous-corner
// shape), liquid-glass rim light, inner shadow and top specular sheen over
// the flat artwork. Output: 1024x1024 PNG with transparent corners.
import AppKit

setbuf(stdout, nil)
let size: CGFloat = 1024

// Apple's iOS icon mask: superellipse, n = 5 ("squircle"). Edges touch the
// canvas, corners fully transparent.
func squirclePath(in rect: CGRect) -> NSBezierPath {
    let n: CGFloat = 5.0
    let a = rect.width / 2, b = rect.height / 2
    let c = rect.midX, d = rect.midY
    let steps = 1440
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

let srcURL = URL(fileURLWithPath: CommandLine.arguments[1])
let srcImage = NSImage(contentsOf: srcURL)!
let out = URL(fileURLWithPath: CommandLine.arguments[2])

// Target: RGBA bitmap so the corners outside the squircle stay transparent.
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: Int(size) * 4, bitsPerPixel: 32)!
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ctx

let squircle = squirclePath(in: CGRect(x: 0, y: 0, width: size, height: size))
let cg = ctx.cgContext

// 1. Base: artwork clipped to the squircle.
cg.saveGState()
cg.addPath(squircle.cgPath)
cg.clip()
srcImage.draw(in: CGRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .copy, fraction: 1.0)

// 2. Thin glass rim: a single bright edge stroke hugging the squircle.
cg.addPath(squircle.cgPath)
cg.clip()
cg.setLineWidth(size * 0.016)
cg.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.5))
cg.strokePath()

// 3. Subtle top sheen only.
cg.saveGState()
cg.resetClip()
cg.addPath(squircle.cgPath)
cg.clip()
let sheen = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.18),
    CGColor(red: 1, green: 1, blue: 1, alpha: 0),
] as CFArray, locations: [0, 1])!
cg.drawLinearGradient(sheen, start: CGPoint(x: size / 2, y: size), end: CGPoint(x: size / 2, y: size * 0.6), options: [])
cg.restoreGState()
cg.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: out)
print("wrote \(out.path)")