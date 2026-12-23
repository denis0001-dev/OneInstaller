#!/usr/bin/env swift
// Renders the OneInstaller icon the way iOS 26 composites it on the home
// screen: squircle mask + liquid-glass frame (rim light, inner shadow,
// top specular sheen) over the flat artwork.
import AppKit
import CoreImage

setbuf(stdout, nil)
let size: CGFloat = 1024

func squirclePath(in rect: CGRect) -> NSBezierPath {
    let n: CGFloat = 5.0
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

// Source artwork.
let srcURL = URL(fileURLWithPath: CommandLine.arguments[1])
let srcImage = NSImage(contentsOf: srcURL)!
let out = URL(fileURLWithPath: CommandLine.arguments[2])

let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
let squircle = squirclePath(in: CGRect(x: 0, y: 0, width: size, height: size))

// 1. Base: squircle-clipped artwork.
ctx.saveGState()
ctx.addPath(squircle.cgPath)
ctx.clip()
srcImage.draw(in: CGRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .sourceOver, fraction: 1.0)

// 2. Inner shadow (top-left darker, bottom-right lifted) for glass depth.
let inner = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    CGColor(red: 0, green: 0, blue: 0, alpha: 0.28),
    CGColor(red: 0, green: 0, blue: 0, alpha: 0),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(inner, start: CGPoint(x: 0, y: size), end: CGPoint(x: size * 0.35, y: size * 0.65), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

// 3. Rim light: bright edge gradient hugging the squircle border.
ctx.saveGState()
ctx.addPath(squircle.cgPath)
ctx.clip()
ctx.addPath(squircle.cgPath)
ctx.setLineWidth(size * 0.045)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.55))
ctx.setLineCap(.round)
// Stroke only near the edge by clipping to an inner-offset band.
let inset = squirclePath(in: CGRect(x: size * 0.035, y: size * 0.035, width: size * 0.93, height: size * 0.93))
ctx.addPath(inset.cgPath)
ctx.clip(using: .evenOdd)
let rim = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.85),
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.15),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(rim, start: CGPoint(x: size * 0.2, y: size), end: CGPoint(x: size * 0.8, y: 0), options: [])
ctx.restoreGState()

// 4. Top specular sheen.
ctx.saveGState()
ctx.addPath(squircle.cgPath)
ctx.clip()
let sheen = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [
    CGColor(red: 1, green: 1, blue: 1, alpha: 0.30),
    CGColor(red: 1, green: 1, blue: 1, alpha: 0),
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: size / 2, y: size), end: CGPoint(x: size / 2, y: size * 0.45), options: [])
ctx.restoreGState()
ctx.restoreGState()

img.unlockFocus()

let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
let png = rep.representation(using: .png, properties: [:])!
try! png.write(to: out)
print("wrote \(out.path)")