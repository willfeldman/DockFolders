import AppKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers

/// Draws the closed-folder tile: a 3×3 grid of mini icons, as on iOS.
enum IconRenderer {
    static let canvas: CGFloat = 1024
    /// macOS app icons sit in an 824pt body on a 1024pt canvas…
    static let bodyInset: CGFloat = 100
    /// …with continuous corners at this fraction of the body's side (measured from system icons).
    static let cornerFraction: CGFloat = 214.0 / 824.0

    static func squircle(in rect: CGRect) -> CGPath {
        RoundedRectangle(cornerRadius: rect.width * cornerFraction, style: .continuous).path(in: rect).cgPath
    }

    /// The icon stored in the folder's app bundle: mini icons only, on a clear background.
    /// macOS sets any icon that isn't a full opaque tile on its own plate, which adapts to the
    /// light, dark, clear and tinted icon styles — so the plate is the folder's body here.
    /// The system shrinks the canvas to about 67% on that plate, hence the small inset.
    static func bundleIcon(items: [FolderItem]) -> NSImage {
        let icons = items.map(\.icon)
        return draw { _ in
            drawMinis(icons, in: CGRect(x: 0, y: 0, width: canvas, height: canvas).insetBy(dx: 50, dy: 50))
        }
    }

    /// The tile the Dock plug-in draws: a translucent glass body with the mini icons on it.
    static func glassTile(items: [FolderItem]) -> NSImage {
        glassTile(icons: items.map(\.icon))
    }

    static func glassTile(icons: [NSImage]) -> NSImage {
        draw { ctx in
            let body = CGRect(x: 0, y: 0, width: canvas, height: canvas).insetBy(dx: bodyInset, dy: bodyInset)
            let shape = squircle(in: body)

            ctx.saveGState()
            ctx.addPath(shape)
            ctx.clip()
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.22))
            ctx.fill(body)
            // A soft sheen from the top, like light catching the glass.
            let sheen = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                   colors: [CGColor(gray: 1, alpha: 0.16), CGColor(gray: 1, alpha: 0)] as CFArray,
                                   locations: [0, 1])!
            ctx.drawLinearGradient(sheen, start: CGPoint(x: body.midX, y: body.maxY),
                                   end: CGPoint(x: body.midX, y: body.midY), options: [])
            // Rim highlight: stroke is centered on the edge, so half of it is clipped away.
            ctx.addPath(shape)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.5))
            ctx.setLineWidth(14)
            ctx.strokePath()
            ctx.restoreGState()

            let pad = body.width * 0.125
            drawMinis(icons, in: body.insetBy(dx: pad, dy: pad))
        }
    }

    /// The main app's own icon: an SF Symbol grid on a blue tile.
    static func appIcon() -> NSImage {
        draw { ctx in
            let body = CGRect(x: 0, y: 0, width: canvas, height: canvas).insetBy(dx: bodyInset, dy: bodyInset)
            ctx.saveGState()
            ctx.addPath(squircle(in: body))
            ctx.clip()
            let fill = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                  colors: [CGColor(red: 0.36, green: 0.74, blue: 1, alpha: 1),
                                           CGColor(red: 0.02, green: 0.42, blue: 0.96, alpha: 1)] as CFArray,
                                  locations: [0, 1])!
            ctx.drawLinearGradient(fill, start: CGPoint(x: body.midX, y: body.maxY),
                                   end: CGPoint(x: body.midX, y: body.minY), options: [])
            ctx.restoreGState()

            let config = NSImage.SymbolConfiguration(pointSize: 400, weight: .semibold)
                .applying(.init(paletteColors: [.white]))
            if let symbol = NSImage(systemSymbolName: "square.grid.3x3.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(config) {
                let size = symbol.size
                symbol.draw(in: CGRect(x: body.midX - size.width / 2, y: body.midY - size.height / 2,
                                       width: size.width, height: size.height))
            }
        }
    }

    /// Up to nine icons, three across, filling `box` from the top left.
    private static func drawMinis(_ icons: [NSImage], in box: CGRect) {
        let gap = box.width * 0.07
        let cell = (box.width - 2 * gap) / 3
        for (index, icon) in icons.prefix(9).enumerated() {
            let row = CGFloat(index / 3), column = CGFloat(index % 3)
            let x = box.minX + column * (cell + gap)
            let y = box.maxY - cell - row * (cell + gap)
            // Icons carry their own transparent margin; grow the rect so the body fills the cell.
            let margin = cell * bodyInset / (canvas - 2 * bodyInset)
            icon.draw(in: CGRect(x: x, y: y, width: cell, height: cell).insetBy(dx: -margin, dy: -margin),
                           from: .zero, operation: .sourceOver, fraction: 1)
        }
    }

    private static func draw(_ body: @escaping (CGContext) -> Void) -> NSImage {
        NSImage(size: NSSize(width: canvas, height: canvas), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            body(ctx)
            return true
        }
    }

    // MARK: Writing files

    private static func bitmap(_ image: NSImage, pixels: Int) -> CGImage? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
        return rep.cgImage
    }

    static func writePNG(_ image: NSImage, pixels: Int, to url: URL) throws {
        guard let cg = bitmap(image, pixels: pixels),
              let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(dest, cg, nil)
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }

    static func writeICNS(_ image: NSImage, to url: URL) throws {
        let sizes = [16, 32, 64, 128, 256, 512, 1024]
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.icns.identifier as CFString, sizes.count, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for size in sizes {
            guard let cg = bitmap(image, pixels: size) else { continue }
            CGImageDestinationAddImage(dest, cg, nil)
        }
        guard CGImageDestinationFinalize(dest) else { throw CocoaError(.fileWriteUnknown) }
    }
}
