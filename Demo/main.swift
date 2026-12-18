// Renders the Dock Folders showcase video.
//
// This is a drawn animation, not a screen recording. The folder tile and the app icon come from
// the app's own IconRenderer and the open folder uses the app's real sizes (Metrics); the
// wallpaper, the Dock and the apps inside the folder are stand-ins drawn here.
//
//   Demo/render.sh                 → docs/demo.mp4 and docs/demo.webp
//   build/demo --still 8.6 x.png   → one frame, for checking

import AppKit
import SwiftUI

let W = 1920, H = 1080
let size = CGSize(width: W, height: H)
let fps = Int(ProcessInfo.processInfo.environment["FPS"] ?? "") ?? 60
let duration = 19.0
let Z: CGFloat = 1.7            // the open folder is drawn at 1.7× its real point size

// MARK: Small helpers

func clamp(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(max(x, a), b) }
func ramp(_ t: Double, _ from: Double, _ to: Double) -> Double { clamp((t - from) / (to - from)) }
func ease(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
/// The spring the app opens with: response 0.38, damping 0.8.
func spring(_ t: Double, response: Double = 0.38, damping: Double = 0.8) -> Double {
    guard t > 0 else { return 0 }
    let w = 2 * Double.pi / response, wd = w * sqrt(1 - damping * damping)
    return 1 - exp(-damping * w * t) * (cos(wd * t) + damping * w / wd * sin(wd * t))
}
func lerp(_ a: CGFloat, _ b: CGFloat, _ x: Double) -> CGFloat { a + (b - a) * CGFloat(x) }
func lerp(_ a: CGPoint, _ b: CGPoint, _ x: Double) -> CGPoint { CGPoint(x: lerp(a.x, b.x, x), y: lerp(a.y, b.y, x)) }
func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect).cgPath
}
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
func gray(_ w: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(gray: w, alpha: a) }
let space = CGColorSpaceCreateDeviceRGB()

func bitmap(_ pixels: CGSize, _ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    draw(ctx)
    return ctx.makeImage()!
}
func cg(_ image: NSImage, pixels: Int) -> CGImage {
    bitmap(CGSize(width: pixels, height: pixels)) { ctx in
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: Stand-in apps

/// A made-up app icon in the macOS shape: a gradient tile with one SF Symbol.
func standInIcon(_ symbol: String, _ top: CGColor, _ bottom: CGColor, glyph: NSColor = .white, scale: CGFloat = 1) -> NSImage {
    NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { _ in
        let ctx = NSGraphicsContext.current!.cgContext
        let body = CGRect(x: 0, y: 0, width: 1024, height: 1024).insetBy(dx: IconRenderer.bodyInset, dy: IconRenderer.bodyInset)
        ctx.saveGState()
        ctx.addPath(IconRenderer.squircle(in: body)); ctx.clip()
        ctx.drawLinearGradient(CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!,
                               start: CGPoint(x: body.midX, y: body.maxY), end: CGPoint(x: body.midX, y: body.minY), options: [])
        ctx.addPath(IconRenderer.squircle(in: body))
        ctx.setStrokeColor(gray(1, 0.22)); ctx.setLineWidth(12); ctx.strokePath()
        ctx.restoreGState()
        let config = NSImage.SymbolConfiguration(pointSize: 360 * scale, weight: .semibold).applying(.init(paletteColors: [glyph]))
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
            let s = image.size
            image.draw(in: CGRect(x: body.midX - s.width / 2, y: body.midY - s.height / 2, width: s.width, height: s.height))
        }
        return true
    }
}

struct App { let name: String; let icon: NSImage; let image: CGImage }
func app(_ name: String, _ symbol: String, _ top: CGColor, _ bottom: CGColor, glyph: NSColor = .white, scale: CGFloat = 1) -> App {
    let icon = standInIcon(symbol, top, bottom, glyph: glyph, scale: scale)
    return App(name: name, icon: icon, image: cg(icon, pixels: 360))
}

let folderApps: [App] = [
    app("Calculator", "plus.forwardslash.minus", gray(0.30), gray(0.10), glyph: .systemOrange),
    app("Notes", "note.text", rgb(1, 0.87, 0.35), rgb(0.98, 0.70, 0.05)),
    app("Maps", "map.fill", rgb(0.40, 0.85, 0.50), rgb(0.10, 0.60, 0.30)),
    app("Reminders", "checklist", gray(1), gray(0.88), glyph: .systemBlue),
    app("Weather", "cloud.sun.fill", rgb(0.40, 0.72, 1), rgb(0.08, 0.38, 0.92)),
    app("Clock", "clock.fill", gray(0.22), gray(0.04)),
    app("Camera", "camera.fill", gray(0.86), gray(0.62), glyph: NSColor(white: 0.18, alpha: 1)),
    app("Podcasts", "mic.fill", rgb(0.78, 0.45, 1), rgb(0.50, 0.18, 0.86)),
    app("Books", "book.fill", rgb(1, 0.66, 0.25), rgb(0.96, 0.42, 0.05)),
]
let dockApps: [App] = [
    app("Browser", "globe", rgb(0.45, 0.78, 1), rgb(0.05, 0.45, 0.95)),
    app("Messages", "message.fill", rgb(0.45, 0.92, 0.50), rgb(0.10, 0.72, 0.25)),
    app("Mail", "envelope.fill", rgb(0.40, 0.72, 1), rgb(0.06, 0.40, 0.92)),
    app("Music", "music.note", rgb(1, 0.45, 0.55), rgb(0.95, 0.15, 0.30)),
    app("Photos", "photo.fill", gray(1), gray(0.88), glyph: .systemPink),
    app("Calendar", "calendar", gray(1), gray(0.88), glyph: .systemRed),
    // the folder tile goes here (index 6)
    app("Settings", "gearshape.fill", gray(0.72), gray(0.42)),
]
let folderIndex = 6
let removedIndex = 6            // Camera
let launchedApp = 2             // Maps

let tileFull = cg(IconRenderer.glassTile(icons: folderApps.map(\.icon)), pixels: 360)
let tileAfter = cg(IconRenderer.glassTile(icons: folderApps.enumerated().filter { $0.offset != removedIndex }.map(\.element.icon)), pixels: 360)
let appIcon = cg(IconRenderer.appIcon(), pixels: 512)

// MARK: Wallpaper (made up) and its blurred copy for glass

let wallpaper = bitmap(size) { ctx in
    ctx.setFillColor(rgb(0.07, 0.06, 0.20)); ctx.fill(CGRect(origin: .zero, size: size))
    func blob(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: CGColor) {
        let clear = color.copy(alpha: 0)!
        ctx.drawRadialGradient(CGGradient(colorsSpace: space, colors: [color, clear] as CFArray, locations: [0, 1])!,
                               startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
    }
    blob(300, 820, 900, rgb(0.93, 0.22, 0.58, 0.95))
    blob(1650, 950, 800, rgb(0.20, 0.55, 1.00, 0.90))
    blob(1500, 120, 900, rgb(1.00, 0.55, 0.15, 0.95))
    blob(520, 60, 800, rgb(0.55, 0.25, 0.95, 0.90))
    blob(960, 560, 520, rgb(1.00, 0.35, 0.45, 0.55))
}
let ciContext = CIContext()
let blurred: CGImage = {
    let input = CIImage(cgImage: wallpaper).clampedToExtent()
    let out = input.applyingGaussianBlur(sigma: 36)
        .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.25, kCIInputBrightnessKey: 0.03])
    return ciContext.createCGImage(out, from: CGRect(origin: .zero, size: size))!
}()

// MARK: Layout

let dockHeight: CGFloat = 144, dockPad: CGFloat = 14, dockIcon: CGFloat = 116, dockGap: CGFloat = 10
let dockTop = CGFloat(H) - 14 - dockHeight

struct Dock {
    var count: Double           // 8 icons, then 9 once Maps is running
    var width: CGFloat { CGFloat(count) * dockIcon + CGFloat(count - 1) * dockGap + 2 * dockPad }
    var frame: CGRect { CGRect(x: (CGFloat(W) - width) / 2, y: dockTop, width: width, height: dockHeight) }
    func iconFrame(_ index: Int) -> CGRect {
        CGRect(x: frame.minX + dockPad + CGFloat(index) * (dockIcon + dockGap), y: dockTop + dockPad, width: dockIcon, height: dockIcon)
    }
    var tile: CGPoint { CGPoint(x: iconFrame(folderIndex).midX, y: iconFrame(folderIndex).midY) }
}

/// The open folder, in the app's real proportions.
struct Card {
    let tile: CGPoint
    var width: CGFloat { Metrics.cardWidth * Z }
    var height: CGFloat { Metrics.cardHeight * Z }
    var frame: CGRect { CGRect(x: tile.x - width / 2, y: dockTop - Metrics.gapFromDock * Z - height, width: width, height: height) }
    var title: CGRect { CGRect(x: frame.minX, y: frame.minY, width: width, height: Metrics.titleHeight * Z) }
    var glass: CGRect { CGRect(x: frame.minX, y: title.maxY + Metrics.titleSpacing * Z, width: width, height: Metrics.glassHeight * Z) }
    func cell(_ slot: Int) -> CGRect {
        CGRect(x: glass.minX + Metrics.glassPadding.leading * Z + CGFloat(slot % 3) * Metrics.cell.width * Z,
               y: glass.minY + Metrics.glassPadding.top * Z + CGFloat(slot / 3) * Metrics.cell.height * Z,
               width: Metrics.cell.width * Z, height: Metrics.cell.height * Z)
    }
    func icon(_ slot: Int) -> CGRect {
        let c = cell(slot), s = Metrics.icon * Z
        return CGRect(x: c.midX - s / 2, y: c.minY + 4 * Z, width: s, height: s)
    }
    func badge(_ slot: Int) -> CGPoint { let i = icon(slot); return CGPoint(x: i.minX + 7 * Z, y: i.minY + 7 * Z) }
    var doneButton: CGPoint { CGPoint(x: frame.maxX - 30 * Z, y: title.midY) }
    var addButton: CGPoint { CGPoint(x: frame.maxX - 72 * Z, y: title.midY) }
}

let cardA = Card(tile: Dock(count: 8).tile), cardB = Card(tile: Dock(count: 9).tile)

// MARK: The story

enum T {
    static let open1 = 1.6, launch = 3.6, close1 = 3.7, grow = 3.8
    static let open2 = 5.8, holdStart = 7.5, edit = 8.2, remove = 9.8
    static let rename = 11.5, typing = [11.9, 12.1, 12.3, 12.5], renamed = 13.0
    static let done = 14.1, close2 = 15.0, end = 15.7
}
let clicks: [Double] = [T.open1, T.launch, T.open2, T.remove, T.rename, T.done, T.close2]

func openness(_ t: Double) -> Double {
    if t >= T.close2 { return 1 - ramp(t, T.close2, T.close2 + 0.18) }
    if t >= T.open2 { return spring(t - T.open2) }
    if t >= T.close1 { return 1 - ramp(t, T.close1, T.close1 + 0.18) }
    return spring(t - T.open1)
}

let cursorPath: [(Double, CGPoint)] = [
    (0.0, CGPoint(x: 1560, y: 560)), (0.5, CGPoint(x: 1560, y: 560)),
    (1.4, cardA.tile), (2.3, cardA.tile),
    (3.3, CGPoint(x: cardA.icon(launchedApp).midX, y: cardA.icon(launchedApp).midY)), (4.3, CGPoint(x: cardA.icon(launchedApp).midX, y: cardA.icon(launchedApp).midY)),
    (5.5, cardB.tile), (6.5, cardB.tile),
    (7.3, CGPoint(x: cardB.icon(1).midX, y: cardB.icon(1).midY)), (8.7, CGPoint(x: cardB.icon(1).midX, y: cardB.icon(1).midY)),
    (9.5, cardB.badge(removedIndex)), (10.4, cardB.badge(removedIndex)),
    (11.2, CGPoint(x: cardB.title.midX, y: cardB.title.midY + 6)), (13.2, CGPoint(x: cardB.title.midX + 150, y: cardB.title.midY + 40)),
    (13.9, cardB.doneButton), (14.3, cardB.doneButton),
    (14.8, CGPoint(x: cardB.frame.minX - 190, y: 520)), (duration, CGPoint(x: cardB.frame.minX - 190, y: 520)),
]
func cursor(_ t: Double) -> CGPoint {
    for i in 1..<cursorPath.count where t <= cursorPath[i].0 {
        let (t0, p0) = cursorPath[i - 1], (t1, p1) = cursorPath[i]
        return lerp(p0, p1, ease(ramp(t, t0, t1)))
    }
    return cursorPath.last!.1
}

let captions: [(Double, Double, String)] = [
    (0.0, 2.5, "iOS-style folders for your Mac Dock"),
    (2.8, 5.5, "Click to open. Click an app to launch it."),
    (6.2, 9.3, "Press and hold to edit"),
    (9.6, 14.9, "Remove apps. Rename the folder."),
]

// MARK: Drawing

func text(_ string: String, size: CGFloat, weight: NSFont.Weight, color: NSColor = .white, center: CGPoint, alpha: CGFloat = 1,
          shadow: Bool = true, design: NSFontDescriptor.SystemDesign = .default) {
    var font = NSFont.systemFont(ofSize: size, weight: weight)
    if design != .default, let d = font.fontDescriptor.withDesign(design) { font = NSFont(descriptor: d, size: size) ?? font }
    var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color.withAlphaComponent(alpha)]
    if shadow {
        let s = NSShadow(); s.shadowColor = NSColor.black.withAlphaComponent(0.35 * alpha); s.shadowBlurRadius = size * 0.22
        s.shadowOffset = NSSize(width: 0, height: -2)
        attributes[.shadow] = s
    }
    let string = NSAttributedString(string: string, attributes: attributes)
    let bounds = string.size()
    string.draw(at: CGPoint(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2))
}
func textWidth(_ string: String, size: CGFloat, weight: NSFont.Weight) -> CGFloat {
    NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).size().width
}

func image(_ ctx: CGContext, _ image: CGImage, in rect: CGRect) {
    ctx.saveGState()
    ctx.translateBy(x: rect.minX, y: rect.maxY); ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .high
    ctx.draw(image, in: CGRect(origin: .zero, size: rect.size))
    ctx.restoreGState()
}

/// Glass: the blurred wallpaper showing through `path`, a light tint, a sheen and a bright rim.
func glass(_ ctx: CGContext, _ path: CGPath, tint: CGFloat, shadow: CGFloat = 0.28) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 14), blur: 44, color: gray(0, shadow))
    ctx.addPath(path); ctx.setFillColor(gray(0.5, 1)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    image(ctx, blurred, in: CGRect(origin: .zero, size: size))
    ctx.setFillColor(gray(1, tint)); ctx.fill(CGRect(origin: .zero, size: size))
    let box = path.boundingBox
    ctx.drawLinearGradient(CGGradient(colorsSpace: space, colors: [gray(1, 0.16), gray(1, 0)] as CFArray, locations: [0, 1])!,
                           start: CGPoint(x: box.midX, y: box.minY), end: CGPoint(x: box.midX, y: box.minY + box.height * 0.45), options: [])
    ctx.addPath(path); ctx.setStrokeColor(gray(1, 0.42)); ctx.setLineWidth(3.5); ctx.strokePath()
    ctx.restoreGState()
}

func drawFrame(_ ctx: CGContext, _ t: Double) {
    let full = CGRect(origin: .zero, size: size)
    image(ctx, wallpaper, in: full)

    let open = openness(t), second = t >= T.close1 + 0.3
    let card = second ? cardB : cardA
    let dock = Dock(count: 8 + easeOut(ramp(t, T.grow, T.grow + 0.35)))

    // Dimmed backdrop, as when a folder is open.
    ctx.setFillColor(gray(0, 0.22 * clamp(open))); ctx.fill(full)

    // The open folder.
    if open > 0.002 {
        let editing = second && t >= T.edit && t < T.done
        let editAmount = second ? min(ramp(t, T.edit, T.edit + 0.25), 1 - ramp(t, T.done, T.done + 0.2)) : 0
        let renaming = second && t >= T.rename && t < T.renamed
        let scale = CGFloat(0.12 + 0.88 * open)
        var transform = CGAffineTransform(translationX: card.tile.x, y: dockTop).scaledBy(x: scale, y: scale).translatedBy(x: -card.tile.x, y: -dockTop)

        ctx.saveGState()
        ctx.setAlpha(CGFloat(clamp(open * 1.6)))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        glass(ctx, rounded(card.glass, Metrics.glassRadius * Z).copy(using: &transform)!, tint: 0.17)
        // The + and ✓ buttons of edit mode are glass too. Glass is drawn in screen space so it
        // samples the wallpaper where it really is; everything on top follows the card's transform.
        if editAmount > 0.01 {
            for center in [card.addButton, card.doneButton] {
                let r = 17 * Z * CGFloat(editAmount)
                let circle = CGPath(ellipseIn: CGRect(x: center.x - r, y: center.y - r, width: 2 * r, height: 2 * r), transform: nil)
                glass(ctx, circle.copy(using: &transform)!, tint: 0.24, shadow: 0.12)
            }
        }
        ctx.concatenate(transform)

        // Title, or the field it turns into while renaming.
        let typed = T.typing.filter { t >= $0 }.count
        let name = t >= T.rename && second ? (typed == 0 ? "Everyday" : String("Work".prefix(typed))) : "Everyday"
        let titleCenter = CGPoint(x: card.title.midX, y: card.title.midY)
        let titleSize = 30 * Z
        if renaming {
            let width = max(textWidth(name, size: titleSize, weight: .bold), 60) + 44
            let field = CGRect(x: titleCenter.x - width / 2, y: card.title.minY + 6, width: width, height: card.title.height - 12)
            ctx.addPath(rounded(field, 16)); ctx.setFillColor(gray(1, 0.16)); ctx.fillPath()
            if typed == 0 {         // the old name starts out selected
                ctx.addPath(rounded(field.insetBy(dx: 14, dy: 8), 8)); ctx.setFillColor(rgb(0.25, 0.55, 1, 0.75)); ctx.fillPath()
            } else if Int(t * 2.2) % 2 == 0 || t - (T.typing.last { t >= $0 } ?? 0) < 0.4 {
                let x = titleCenter.x + textWidth(name, size: titleSize, weight: .bold) / 2 + 4
                ctx.setFillColor(gray(1, 0.95)); ctx.fill(CGRect(x: x, y: field.minY + 10, width: 4, height: field.height - 20))
            }
        }
        text(name, size: titleSize, weight: .bold, center: titleCenter)

        if editAmount > 0.01 {
            for (center, symbol) in [(card.addButton, "plus"), (card.doneButton, "checkmark")] {
                let pressed = symbol == "checkmark" && t >= T.done - 0.02 && t < T.done + 0.15
                let config = NSImage.SymbolConfiguration(pointSize: 14 * Z, weight: .semibold).applying(.init(paletteColors: [.white]))
                if let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) {
                    let s = glyph.size
                    glyph.draw(in: CGRect(x: center.x - s.width / 2, y: center.y - s.height / 2, width: s.width, height: s.height),
                               from: .zero, operation: .sourceOver, fraction: (pressed ? 0.6 : 1) * editAmount, respectFlipped: true, hints: nil)
                }
            }
        }

        let removedAmount = second ? ramp(t, T.remove, T.remove + 0.2) : 0
        let reflow = second ? ease(ramp(t, T.remove + 0.05, T.remove + 0.4)) : 0
        for (index, app) in folderApps.enumerated() {
            if second && index == removedIndex && removedAmount >= 1 { continue }
            // Where this icon sits: later icons slide up one place after the removal.
            let from = card.icon(index), to = card.icon(index > removedIndex ? index - 1 : index)
            var rect = CGRect(x: lerp(from.minX, to.minX, reflow), y: lerp(from.minY, to.minY, reflow), width: from.width, height: from.height)
            var alpha: CGFloat = 1
            var grow: CGFloat = 1
            if second && index == removedIndex { grow = CGFloat(1 - removedAmount); alpha = grow }
            if !second && index == launchedApp && t >= T.launch - 0.02 { grow = 0.9 }
            if second && index == 1 && t >= T.holdStart && t < T.edit { grow = 1 - 0.06 * CGFloat(ramp(t, T.holdStart, T.edit)) }
            rect = rect.insetBy(dx: rect.width * (1 - grow) / 2, dy: rect.height * (1 - grow) / 2)
            let label = CGPoint(x: rect.midX, y: lerp(from.maxY, to.maxY, reflow) + 11 * Z)

            ctx.saveGState()
            ctx.setAlpha(alpha)
            if editAmount > 0 {         // the jiggle
                let angle = sin(t * 22 + Double(index) * 1.9) * 1.7 * .pi / 180 * editAmount
                ctx.translateBy(x: rect.midX, y: rect.midY); ctx.rotate(by: CGFloat(angle)); ctx.translateBy(x: -rect.midX, y: -rect.midY)
            }
            image(ctx, app.image, in: rect)
            if editing || editAmount > 0.01 {
                let r = 11 * Z * CGFloat(editAmount), c = CGPoint(x: rect.minX + 7 * Z, y: rect.minY + 7 * Z)
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: gray(0, 0.25))
                ctx.setFillColor(gray(0.82)); ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
                ctx.restoreGState()
                ctx.addPath(rounded(CGRect(x: c.x - r * 0.48, y: c.y - r * 0.12, width: r * 0.96, height: r * 0.24), r * 0.12))
                ctx.setFillColor(gray(0, 0.8)); ctx.fillPath()
            }
            ctx.restoreGState()
            text(app.name, size: 12 * Z, weight: .regular, center: label, alpha: alpha, shadow: false)
        }
        // Page dot.
        ctx.setFillColor(gray(1, 0.75))
        ctx.fillEllipse(in: CGRect(x: card.glass.midX - 3 * Z, y: card.glass.maxY - Metrics.glassPadding.bottom * Z - 8 * Z, width: 6 * Z, height: 6 * Z))
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    // The Dock.
    glass(ctx, rounded(dock.frame, 40), tint: 0.16, shadow: 0.22)
    for (index, app) in dockApps.enumerated() {
        image(ctx, app.image, in: dock.iconFrame(index < folderIndex ? index : index + 1))
    }
    let tileRect = dock.iconFrame(folderIndex)
    let pressed = clicks.contains { [T.open1, T.open2].contains($0) && t >= $0 - 0.03 && t < $0 + 0.12 }
    let swap = ramp(t, T.close2 + 0.1, T.close2 + 0.4)
    ctx.saveGState()
    ctx.setAlpha(pressed ? 0.7 : 1)
    if swap < 1 { ctx.setAlpha((pressed ? 0.7 : 1) * CGFloat(1 - swap)); image(ctx, tileFull, in: tileRect) }
    if swap > 0 { ctx.setAlpha(CGFloat(swap)); image(ctx, tileAfter, in: tileRect) }
    ctx.restoreGState()
    // Maps, once launched: it pops into the Dock and bounces.
    if t >= T.grow {
        let appear = CGFloat(easeOut(ramp(t, T.grow + 0.05, T.grow + 0.35)))
        let b = t - (T.grow + 0.35)
        let bounce = b > 0 && b < 1.2 ? -46 * abs(sin(.pi * b / 0.6)) * (b < 0.6 ? 1 : 0.55) : 0
        var rect = dock.iconFrame(8).offsetBy(dx: 0, dy: CGFloat(bounce))
        rect = rect.insetBy(dx: rect.width * (1 - appear) / 2, dy: rect.height * (1 - appear) / 2)
        image(ctx, folderApps[launchedApp].image, in: rect)
        ctx.setFillColor(gray(1, 0.85 * CGFloat(ramp(t, T.grow + 1.2, T.grow + 1.5))))
        ctx.fillEllipse(in: CGRect(x: dock.iconFrame(8).midX - 3.5, y: dock.frame.maxY - 11, width: 7, height: 7))
    }

    // Caption.
    for (start, end, string) in captions where t >= start && t <= end {
        let alpha = min(ramp(t, start, start + 0.3), 1 - ramp(t, end - 0.3, end))
        text(string, size: 58, weight: .bold, center: CGPoint(x: CGFloat(W) / 2, y: 92 - CGFloat(1 - alpha) * 10), alpha: CGFloat(alpha))
    }

    // Click rings, the press-and-hold ring, and the pointer.
    let pointer = cursor(t)
    for click in clicks where t >= click && t < click + 0.4 {
        let p = (t - click) / 0.4
        ctx.setStrokeColor(gray(1, 0.75 * (1 - p))); ctx.setLineWidth(5)
        ctx.strokeEllipse(in: CGRect(x: pointer.x - 12 - 34 * p, y: pointer.y - 12 - 34 * p, width: 24 + 68 * p, height: 24 + 68 * p))
    }
    if t >= T.holdStart && t < T.edit + 0.25 {
        let p = ramp(t, T.holdStart, T.edit), fade = 1 - ramp(t, T.edit, T.edit + 0.25)
        ctx.setStrokeColor(gray(1, 0.3 * fade)); ctx.setLineWidth(6)
        ctx.strokeEllipse(in: CGRect(x: pointer.x - 34, y: pointer.y - 34, width: 68, height: 68))
        ctx.setStrokeColor(gray(1, 0.95 * fade)); ctx.setLineCap(.round)
        ctx.addArc(center: pointer, radius: 34, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * p, clockwise: false)
        ctx.strokePath()
    }
    drawPointer(ctx, at: pointer)

    // End card.
    let end = ramp(t, T.end, T.end + 0.5)
    if end > 0 {
        ctx.saveGState()
        ctx.setAlpha(CGFloat(end))
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        image(ctx, blurred, in: full)
        ctx.setFillColor(gray(0, 0.32)); ctx.fill(full)
        let pop = CGFloat(0.8 + 0.2 * spring(t - T.end, response: 0.5, damping: 0.7))
        let iconSize = 300 * pop
        image(ctx, appIcon, in: CGRect(x: CGFloat(W) / 2 - iconSize / 2, y: 330 - iconSize / 2, width: iconSize, height: iconSize))
        text("Dock Folders", size: 112, weight: .bold, center: CGPoint(x: CGFloat(W) / 2, y: 560))
        text("iOS-style folders for the Mac Dock. Free and open source.", size: 42, weight: .medium, center: CGPoint(x: CGFloat(W) / 2, y: 672), alpha: 0.9)
        let link = "github.com/willfeldman/DockFolders"
        let width = textWidth(link, size: 40, weight: .semibold) + 90
        let pill = CGRect(x: CGFloat(W) / 2 - width / 2, y: 780, width: width, height: 92)
        ctx.addPath(rounded(pill, 46)); ctx.setFillColor(gray(1, 0.18)); ctx.fillPath()
        ctx.addPath(rounded(pill, 46)); ctx.setStrokeColor(gray(1, 0.4)); ctx.setLineWidth(2); ctx.strokePath()
        text(link, size: 40, weight: .semibold, center: CGPoint(x: pill.midX, y: pill.midY), shadow: false)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }
}

/// A plain arrow pointer.
func drawPointer(_ ctx: CGContext, at p: CGPoint) {
    let s: CGFloat = 2.7
    let points: [(CGFloat, CGFloat)] = [(0, 0), (0, 17), (4.1, 13.3), (6.9, 19.6), (9.4, 18.5), (6.7, 12.3), (12, 12.3)]
    let path = CGMutablePath()
    path.addLines(between: points.map { CGPoint(x: p.x + $0.0 * s, y: p.y + $0.1 * s) })
    path.closeSubpath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: gray(0, 0.45))
    ctx.addPath(path); ctx.setFillColor(gray(0)); ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(path); ctx.setStrokeColor(gray(1)); ctx.setLineWidth(3.4); ctx.setLineJoin(.round); ctx.strokePath()
    ctx.addPath(path); ctx.setFillColor(gray(0)); ctx.fillPath()
}

// MARK: Output

func makeContext() -> CGContext {
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)      // top-left origin, like the app's layout
    return ctx
}
func render(_ ctx: CGContext, _ t: Double) {
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    drawFrame(ctx, t)
    NSGraphicsContext.restoreGraphicsState()
}

let arguments = CommandLine.arguments
let ctx = makeContext()
if arguments.count == 4, arguments[1] == "--still" {
    render(ctx, Double(arguments[2]) ?? 0)
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: arguments[3]))
} else {
    // Raw frames on standard output, for ffmpeg (see render.sh).
    let out = FileHandle.standardOutput
    let bytes = W * H * 4
    for frame in 0..<Int(duration * Double(fps)) {
        autoreleasepool {
            render(ctx, Double(frame) / Double(fps))
            out.write(Data(bytesNoCopy: ctx.data!, count: bytes, deallocator: .none))
        }
    }
}
