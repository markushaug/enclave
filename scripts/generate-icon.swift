#!/usr/bin/swift
/// Generates Resources/AppIcon.icns and Resources/enclave-logo.png
/// using pure CoreGraphics vector geometry (no raster source required).
///
/// Design:
///   - Exact macOS superellipse squircle silhouette (824×824 inside 1024×1024 canvas)
///   - Deep obsidian-navy gradient surface with subtle emerald radial aura
///   - Subtle geofence perimeter rings
///   - Sculpted emerald-teal Enclave shield with crisp white inner shield & flared vault keyhole
///
/// Usage:
///   swift scripts/generate-icon.swift
import AppKit
import CoreGraphics
import Foundation

// MARK: - Paths

let repoRoot: String = {
    let script = CommandLine.arguments[0]
    let full = URL(fileURLWithPath: script).standardizedFileURL.path
    let scriptsDir = (full as NSString).deletingLastPathComponent
    return (scriptsDir as NSString).deletingLastPathComponent
}()

let iconsetDir = (NSTemporaryDirectory() as NSString).appendingPathComponent("EnclaveAppIcon.iconset")
let outputICNS = "\(repoRoot)/Resources/AppIcon.icns"
let outputPNG  = "\(repoRoot)/Resources/enclave-logo.png"

// MARK: - Vector Helpers (1024×1024 design space, origin bottom-left)

/// Exact macOS 824×824 rounded-square tile inside 1024×1024 canvas (22.5% corner radius).
func makeMacOSSquirclePath(in rect: CGRect) -> CGPath {
    let r = rect.width * 0.225
    return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
}

/// Sculpted, tangent-smooth modern shield path with softly rounded shoulders, crest, and tip.
func makeShieldPath(cx: CGFloat, topY: CGFloat, bottomY: CGFloat, halfW: CGFloat) -> CGPath {
    let h = topY - bottomY
    // Key landmarks
    let crestHalfSpan = halfW * 0.10
    let crestDrop     = h * 0.008
    let shoulderInX   = halfW * 0.90
    let shoulderTopY  = topY - h * 0.115
    let shoulderSideY = topY - h * 0.215
    let tipHalfSpan   = halfW * 0.08
    let tipRise       = h * 0.016

    let path = CGMutablePath()

    // Top rounded apex (left of center → right of center)
    path.move(to: CGPoint(x: cx - crestHalfSpan, y: topY - crestDrop))
    path.addQuadCurve(
        to: CGPoint(x: cx + crestHalfSpan, y: topY - crestDrop),
        control: CGPoint(x: cx, y: topY + h * 0.004)
    )

    // Gentle arch to upper-right shoulder entrance
    path.addCurve(
        to: CGPoint(x: cx + shoulderInX, y: shoulderTopY),
        control1: CGPoint(x: cx + halfW * 0.36, y: topY - h * 0.018),
        control2: CGPoint(x: cx + halfW * 0.70, y: topY - h * 0.068)
    )

    // Smoothly rounded right shoulder corner
    path.addQuadCurve(
        to: CGPoint(x: cx + halfW, y: shoulderSideY),
        control: CGPoint(x: cx + halfW * 1.005, y: shoulderTopY - h * 0.025)
    )

    // Right flank sweeping down cleanly to rounded bottom tip
    path.addCurve(
        to: CGPoint(x: cx + tipHalfSpan, y: bottomY + tipRise),
        control1: CGPoint(x: cx + halfW * 0.98, y: bottomY + h * 0.44),
        control2: CGPoint(x: cx + halfW * 0.56, y: bottomY + h * 0.13)
    )

    // Smoothly rounded bottom tip
    path.addQuadCurve(
        to: CGPoint(x: cx - tipHalfSpan, y: bottomY + tipRise),
        control: CGPoint(x: cx, y: bottomY - h * 0.006)
    )

    // Left flank sweeping up to left shoulder
    path.addCurve(
        to: CGPoint(x: cx - halfW, y: shoulderSideY),
        control1: CGPoint(x: cx - halfW * 0.56, y: bottomY + h * 0.13),
        control2: CGPoint(x: cx - halfW * 0.98, y: bottomY + h * 0.44)
    )

    // Smoothly rounded left shoulder corner
    path.addQuadCurve(
        to: CGPoint(x: cx - shoulderInX, y: shoulderTopY),
        control: CGPoint(x: cx - halfW * 1.005, y: shoulderTopY - h * 0.025)
    )

    // Gentle arch back to top apex
    path.addCurve(
        to: CGPoint(x: cx - crestHalfSpan, y: topY - crestDrop),
        control1: CGPoint(x: cx - halfW * 0.70, y: topY - h * 0.068),
        control2: CGPoint(x: cx - halfW * 0.36, y: topY - h * 0.018)
    )

    path.closeSubpath()
    return path
}

/// Classic architectural vault keyhole (round head, narrow neck, gently flared base).
func makeKeyholePath(cx: CGFloat, headCenterY: CGFloat, headRadius: CGFloat, bottomY: CGFloat) -> CGPath {
    let path = CGMutablePath()
    // Narrow neck (~25 deg from bottom vertical) flaring out cleanly toward the base
    let attachAngle: CGFloat = .pi * 0.155
    let neckHalfW = sin(attachAngle) * headRadius      // ~0.47 * R
    let joinY     = headCenterY - cos(attachAngle) * headRadius
    let baseHalfW = headRadius * 0.74                  // flares wider than neck
    let cornerR   = headRadius * 0.24

    let startAngle = -.pi / 2 + attachAngle
    let endAngle   = -.pi / 2 - attachAngle + 2 * .pi
    path.addArc(
        center: CGPoint(x: cx, y: headCenterY),
        radius: headRadius,
        startAngle: startAngle,
        endAngle: endAngle,
        clockwise: false
    )

    path.addLine(to: CGPoint(x: cx - baseHalfW, y: bottomY + cornerR))
    path.addQuadCurve(
        to: CGPoint(x: cx - baseHalfW + cornerR, y: bottomY),
        control: CGPoint(x: cx - baseHalfW, y: bottomY)
    )
    path.addLine(to: CGPoint(x: cx + baseHalfW - cornerR, y: bottomY))
    path.addQuadCurve(
        to: CGPoint(x: cx + baseHalfW, y: bottomY + cornerR),
        control: CGPoint(x: cx + baseHalfW, y: bottomY)
    )
    path.addLine(to: CGPoint(x: cx + neckHalfW, y: joinY))
    path.closeSubpath()
    return path
}

// MARK: - Icon Renderer

func renderIconCGImage(pixels: Int) -> CGImage {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let bitmapInfo = CGBitmapInfo(rawValue:
        CGImageAlphaInfo.premultipliedFirst.rawValue |
        CGBitmapInfo.byteOrder32Little.rawValue
    )
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: bitmapInfo.rawValue
    ) else {
        fatalError("CGContext(\(pixels)) failed")
    }

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    ctx.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))

    let scale = CGFloat(pixels) / 1024.0
    ctx.scaleBy(x: scale, y: scale)

    let tileRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = makeMacOSSquirclePath(in: tileRect)

    // 1. Exterior macOS icon drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -12 * scale),
        blur: 26 * scale,
        color: CGColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.30)
    )
    ctx.addPath(squircle)
    ctx.setFillColor(CGColor(srgbRed: 0.04, green: 0.08, blue: 0.13, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Clip inside squircle
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    // 2a. Deep obsidian-navy vertical gradient
    let bgColors = [
        CGColor(srgbRed: 0.086, green: 0.161, blue: 0.255, alpha: 1.0), // #162941 top
        CGColor(srgbRed: 0.051, green: 0.098, blue: 0.165, alpha: 1.0), // #0D192A mid
        CGColor(srgbRed: 0.027, green: 0.055, blue: 0.098, alpha: 1.0), // #070E19 bottom
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0])!
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 512, y: 924),
        end: CGPoint(x: 512, y: 100),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // 2b. Soft emerald ambient glow behind the shield
    let glowColors = [
        CGColor(srgbRed: 0.063, green: 0.725, blue: 0.506, alpha: 0.28),
        CGColor(srgbRed: 0.063, green: 0.725, blue: 0.506, alpha: 0.0),
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
    ctx.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: 512, y: 525),
        startRadius: 16,
        endCenter: CGPoint(x: 512, y: 525),
        endRadius: 420,
        options: []
    )

    // 2c. Subtle concentric geofence / enclave perimeter rings (at >= 64px)
    if pixels >= 64 {
        for (radius, alpha) in [(CGFloat(332), CGFloat(0.09)), (CGFloat(266), CGFloat(0.14))] {
            let ringRect = CGRect(x: 512 - radius, y: 518 - radius, width: radius * 2, height: radius * 2)
            ctx.setStrokeColor(CGColor(srgbRed: 0.22, green: 0.85, blue: 0.62, alpha: alpha))
            ctx.setLineWidth(2.75)
            ctx.strokeEllipse(in: ringRect)
        }
    }

    // 3. Outer Emerald Enclave Shield
    let outerShield = makeShieldPath(cx: 512, topY: 790, bottomY: 234, halfW: 226)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -14 * scale),
        blur: 32 * scale,
        color: CGColor(srgbRed: 0.0, green: 0.03, blue: 0.06, alpha: 0.50)
    )
    ctx.addPath(outerShield)
    ctx.setFillColor(CGColor(srgbRed: 0.04, green: 0.55, blue: 0.39, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(outerShield)
    ctx.clip()
    let shieldColors = [
        CGColor(srgbRed: 0.247, green: 0.878, blue: 0.651, alpha: 1.0), // #3FE0A6 top highlight
        CGColor(srgbRed: 0.063, green: 0.725, blue: 0.506, alpha: 1.0), // #10B981 emerald
        CGColor(srgbRed: 0.016, green: 0.459, blue: 0.333, alpha: 1.0), // #047555 deep emerald
    ] as CFArray
    let shieldGrad = CGGradient(colorsSpace: colorSpace, colors: shieldColors, locations: [0.0, 0.48, 1.0])!
    ctx.drawLinearGradient(
        shieldGrad,
        start: CGPoint(x: 512, y: 790),
        end: CGPoint(x: 512, y: 234),
        options: []
    )
    ctx.restoreGState()

    // Crisp specular edge on outer shield
    ctx.saveGState()
    ctx.addPath(outerShield)
    ctx.setStrokeColor(CGColor(srgbRed: 0.80, green: 1.0, blue: 0.92, alpha: 0.32))
    ctx.setLineWidth(3.5)
    ctx.strokePath()
    ctx.restoreGState()

    // 4. Overlapping Crisp White Inner Enclave Shield
    let innerShield = makeShieldPath(cx: 512, topY: 696, bottomY: 332, halfW: 136)

    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -6 * scale),
        blur: 16 * scale,
        color: CGColor(srgbRed: 0.01, green: 0.22, blue: 0.16, alpha: 0.34)
    )
    ctx.addPath(innerShield)
    ctx.setFillColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(innerShield)
    ctx.clip()
    let innerColors = [
        CGColor(srgbRed: 1.000, green: 1.000, blue: 1.000, alpha: 1.0),
        CGColor(srgbRed: 0.918, green: 0.988, blue: 0.961, alpha: 1.0),
    ] as CFArray
    let innerGrad = CGGradient(colorsSpace: colorSpace, colors: innerColors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(
        innerGrad,
        start: CGPoint(x: 512, y: 696),
        end: CGPoint(x: 512, y: 332),
        options: []
    )
    ctx.restoreGState()

    // 5. Architectural Flared Vault Keyhole Core
    let keyhole = makeKeyholePath(cx: 512, headCenterY: 560, headRadius: 42, bottomY: 438)
    ctx.saveGState()
    ctx.addPath(keyhole)
    ctx.clip()
    let coreColors = [
        CGColor(srgbRed: 0.059, green: 0.176, blue: 0.235, alpha: 1.0),
        CGColor(srgbRed: 0.031, green: 0.086, blue: 0.137, alpha: 1.0),
    ] as CFArray
    let coreGrad = CGGradient(colorsSpace: colorSpace, colors: coreColors, locations: [0.0, 1.0])!
    ctx.drawLinearGradient(
        coreGrad,
        start: CGPoint(x: 512, y: 602),
        end: CGPoint(x: 512, y: 438),
        options: []
    )
    ctx.restoreGState()

    // 6. Subtle inner border highlight on the squircle edge
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.setStrokeColor(CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.15))
    ctx.setLineWidth(4.0)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState() // End squircle clip

    guard let result = ctx.makeImage() else {
        fatalError("makeImage(\(pixels)) failed")
    }
    return result
}

// MARK: - Save Helper

func writePNG(_ image: CGImage, to path: String) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = NSSize(width: image.width, height: image.height)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "EnclaveIcon", code: 1, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
    }
    try png.write(to: URL(fileURLWithPath: path))
}

// MARK: - Build .iconset + preview PNG

let variants: [(pixels: Int, scalePoints: Int, name: String)] = [
    (16,   16,  "icon_16x16"),
    (32,   16,  "icon_16x16@2x"),
    (32,   32,  "icon_32x32"),
    (64,   32,  "icon_32x32@2x"),
    (128,  128, "icon_128x128"),
    (256,  128, "icon_128x128@2x"),
    (256,  256, "icon_256x256"),
    (512,  256, "icon_256x256@2x"),
    (512,  512, "icon_512x512"),
    (1024, 512, "icon_512x512@2x"),
]

try? FileManager.default.removeItem(atPath: iconsetDir)
try FileManager.default.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

for v in variants {
    let img = renderIconCGImage(pixels: v.pixels)
    let rep = NSBitmapImageRep(cgImage: img)
    rep.size = NSSize(width: v.scalePoints, height: v.scalePoints)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        fputs("❌ PNG encode failed for \(v.name)\n", stderr)
        exit(1)
    }
    let dest = "\(iconsetDir)/\(v.name).png"
    try png.write(to: URL(fileURLWithPath: dest))
    print("  ✓  \(v.name).png  (\(v.pixels)×\(v.pixels)px)")
}

let previewImg = renderIconCGImage(pixels: 512)
try writePNG(previewImg, to: outputPNG)
print("  ✓  enclave-logo.png (512×512px)")

print("\nRunning iconutil…")
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments     = ["-c", "icns", iconsetDir, "-o", outputICNS]
try proc.run()
proc.waitUntilExit()

guard proc.terminationStatus == 0 else {
    fputs("❌ iconutil failed (exit \(proc.terminationStatus))\n", stderr)
    exit(1)
}
print("✅ AppIcon.icns → \(outputICNS)")
