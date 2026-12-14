import AppKit

public enum ProfileIcon {
public static func png(profile: ChromeProfile, pixels: Int) -> Data {
    let image = NSImage(size: NSSize(width: pixels, height: pixels))
    image.lockFocus()
    let canvas = CGFloat(pixels)
    let inset = canvas * 0.08
    let area = NSRect(x: inset, y: inset, width: canvas - 2 * inset, height: canvas - 2 * inset)
    let shape = NSBezierPath(roundedRect: area, xRadius: canvas * 0.18, yRadius: canvas * 0.18)
    let hash = profile.id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xffff }
    let color = NSColor(calibratedHue: CGFloat(hash % 360) / 360, saturation: 0.55, brightness: 0.72, alpha: 1)
    color.setFill(); shape.fill()
    if let url = profile.avatarURL, let avatar = NSImage(contentsOf: url) {
        NSGraphicsContext.saveGraphicsState(); shape.addClip()
        let scale = max(area.width / avatar.size.width, area.height / avatar.size.height)
        let size = NSSize(width: avatar.size.width * scale, height: avatar.size.height * scale)
        avatar.draw(in: NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height))
        NSGraphicsContext.restoreGraphicsState()
    } else {
        let label = String(profile.name.prefix(2)).uppercased() as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: canvas * 0.32, weight: .bold), .foregroundColor: NSColor.white]
        let size = label.size(withAttributes: attrs)
        label.draw(at: NSPoint(x: area.midX - size.width / 2, y: area.midY - size.height / 2), withAttributes: attrs)
    }
    // Several work profiles share the same photo: a name badge keeps their Dock icons distinguishable.
    let badge = NSRect(x: canvas * 0.53, y: canvas * 0.06, width: canvas * 0.42, height: canvas * 0.29)
    color.setFill(); NSBezierPath(roundedRect: badge, xRadius: canvas * 0.07, yRadius: canvas * 0.07).fill()
    let short = String(profile.name.prefix(2)).uppercased() as NSString
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: canvas * 0.17, weight: .heavy), .foregroundColor: NSColor.white]
    let size = short.size(withAttributes: attrs)
    short.draw(at: NSPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2), withAttributes: attrs)
    image.unlockFocus()
    let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
    return bitmap.representation(using: .png, properties: [:])!
}

}
