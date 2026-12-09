// swift ios/scripts/make-icon.swift <output.png>
import CoreGraphics
import Foundation
import ImageIO

let size = 1024.0
let space = CGColorSpace(name: CGColorSpace.sRGB)!
// No alpha channel: App Store Connect rejects transparent icons.
let c = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(colorSpace: space, components: [r, g, b, 1])! }

c.drawLinearGradient(
    CGGradient(colorsSpace: space, colors: [color(0.10, 0.16, 0.28), color(0.14, 0.40, 0.75)] as CFArray, locations: nil)!,
    start: .zero, end: CGPoint(x: 0, y: size), options: [])

let center = CGPoint(x: 512, y: 452)
func arc(_ from: Double, _ to: Double, _ stroke: CGColor) {
    c.setStrokeColor(stroke)
    c.setLineWidth(72)
    c.setLineCap(.round)
    c.addArc(center: center, radius: 300, startAngle: from * .pi / 180, endAngle: to * .pi / 180, clockwise: true)
    c.strokePath()
}
arc(210, -30, color(1, 1, 1))
arc(15, -30, color(0.96, 0.45, 0.19))

let angle = 50.0 * .pi / 180
c.setStrokeColor(color(1, 1, 1))
c.setLineWidth(44)
c.move(to: center)
c.addLine(to: CGPoint(x: center.x + 205 * cos(angle), y: center.y + 205 * sin(angle)))
c.strokePath()
c.setFillColor(color(1, 1, 1))
c.fillEllipse(in: CGRect(x: center.x - 58, y: center.y - 58, width: 116, height: 116))

let url = URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL
let destination = CGImageDestinationCreateWithURL(url, "public.png" as CFString, 1, nil)!
CGImageDestinationAddImage(destination, c.makeImage()!, nil)
precondition(CGImageDestinationFinalize(destination))
