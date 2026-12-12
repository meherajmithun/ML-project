import AppKit
import CoreGraphics
import Foundation

// Draw at 1024 px, then resize for each Android launcher density.
let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xff) / 255
    let g = CGFloat((hex >> 8) & 0xff) / 255
    let b = CGFloat(hex & 0xff) / 255
    return CGColor(colorSpace: colorSpace, components: [r, g, b, alpha])!
}
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                        bytesPerRow: 0, space: colorSpace,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.setAllowsAntialiasing(true)
context.setShouldAntialias(true)

// Deep night-sky background and a gentle atmospheric glow.
context.setFillColor(color(0x0A1828))
context.fill(CGRect(x: 0, y: 0, width: size, height: size))
let glow = CGGradient(colorsSpace: colorSpace,
    colors: [color(0x214C5C, 0.75), color(0x0A1828, 0)] as CFArray,
    locations: [0, 1])!
context.drawRadialGradient(glow, startCenter: CGPoint(x: 650, y: 630), startRadius: 0,
                           endCenter: CGPoint(x: 520, y: 520), endRadius: 670, options: [])

// A quiet circular gauge frames the air-current mark.
context.setStrokeColor(color(0x35586B, 0.72))
context.setLineWidth(20)
context.strokeEllipse(in: CGRect(x: 164, y: 164, width: 696, height: 696))

// Particle in amber, with a subtle halo.
context.setFillColor(color(0xFFC46B, 0.18))
context.fillEllipse(in: CGRect(x: 658, y: 602, width: 174, height: 174))
context.setFillColor(color(0xFFC46B))
context.fillEllipse(in: CGRect(x: 683, y: 627, width: 124, height: 124))

// Two flowing air bands, deliberately separated from the particle.
func strokeAir(_ path: CGMutablePath, width: CGFloat, hex: UInt32) {
    context.addPath(path)
    context.setStrokeColor(color(hex))
    context.setLineWidth(width)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.strokePath()
}
let upper = CGMutablePath()
upper.move(to: CGPoint(x: 272, y: 576))
upper.addCurve(to: CGPoint(x: 546, y: 576), control1: CGPoint(x: 394, y: 576),
               control2: CGPoint(x: 411, y: 704))
upper.addCurve(to: CGPoint(x: 742, y: 530), control1: CGPoint(x: 640, y: 480),
               control2: CGPoint(x: 677, y: 530))
strokeAir(upper, width: 60, hex: 0x76E2D0)

let lower = CGMutablePath()
lower.move(to: CGPoint(x: 280, y: 398))
lower.addCurve(to: CGPoint(x: 525, y: 398), control1: CGPoint(x: 382, y: 398),
               control2: CGPoint(x: 403, y: 496))
lower.addCurve(to: CGPoint(x: 741, y: 353), control1: CGPoint(x: 620, y: 310),
               control2: CGPoint(x: 678, y: 353))
strokeAir(lower, width: 56, hex: 0xB6F4E8)

let image = context.makeImage()!
let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "mobile/assets/app_icon.png"
try png.write(to: URL(fileURLWithPath: output))
print(output)
