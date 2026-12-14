import AppKit
import SwiftUI
import ChromeSpacesCore

final class SpacesModel: ObservableObject {
    @Published var profiles: [ChromeProfile] = []
    @Published var active: String?
    @Published var busy = false
    var images: [String: NSImage] = [:]
    var select: ((ChromeProfile) -> Void)?
}

struct ProfileRow: View {
    @ObservedObject var model: SpacesModel
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(model.profiles) { profile in
                        Button { ProfileTooltip.shared.hide(); model.select?(profile) } label: {
                            ZStack {
                                if let image = model.images[profile.id] {
                                    Image(nsImage: image).resizable().scaledToFill()
                                } else {
                                    Circle().fill(color(profile.id).gradient)
                                    Text(String(profile.name.prefix(2)).uppercased()).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
                                }
                            }
                            .frame(width: 28, height: 28).clipShape(Circle())
                            .padding(3)
                            .overlay(Circle().stroke(model.active == profile.id ? Color.accentColor : .clear, lineWidth: 2))
                            .frame(width: 36, height: 40)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(model.busy)
                        .background(ProfileHoverTarget(name: profile.menuName))
                        .accessibilityLabel("Switch to \(profile.menuName)")
                        .accessibilityValue(model.active == profile.id ? "Active profile" : "")
                        .id(profile.id)
                    }
                }.padding(.horizontal, 6)
            }
            .onAppear { if let id = model.active { proxy.scrollTo(id, anchor: .center) } }
            .onChange(of: model.active) { id in if let id { proxy.scrollTo(id, anchor: .center) } }
        }
        .frame(height: 48)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(.white.opacity(0.15), lineWidth: 0.5))
    }
    private func color(_ id: String) -> Color {
        let hash = id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xffff }
        return Color(hue: Double(hash % 360) / 360, saturation: 0.5, brightness: 0.65)
    }
}

final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func orderOut(_ sender: Any?) {
        ProfileTooltip.shared.hide()
        super.orderOut(sender)
    }
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        if frame != frameRect { ProfileTooltip.shared.hide() }
        super.setFrame(frameRect, display: flag)
    }
    init(model: SpacesModel) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Chrome Spaces Overlay"
        identifier = NSUserInterfaceItemIdentifier("chrome-spaces-overlay")
        isFloatingPanel = true; level = .floating; hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false; backgroundColor = .clear; hasShadow = true
        isMovable = false; animationBehavior = .none
        contentView = NSHostingView(rootView: ProfileRow(model: model))
    }
}


/// Native tracking stays active even though the profile row deliberately never becomes key.
private struct ProfileHoverTarget: NSViewRepresentable {
    let name: String
    func makeNSView(context: Context) -> ProfileHoverView { ProfileHoverView() }
    func updateNSView(_ view: ProfileHoverView, context: Context) { view.name = name }
}

private final class ProfileHoverView: NSView {
    var name = ""
    private var tracking: NSTrackingArea?
    override func hitTest(_ point: NSPoint) -> NSView? { nil } // Leave profile clicks to SwiftUI.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) {
        guard let window, window.isVisible else { return }
        let anchor = window.convertToScreen(convert(bounds, to: nil))
        ProfileTooltip.shared.show(name, anchor: anchor, parent: window, owner: ObjectIdentifier(self))
    }
    override func mouseExited(with event: NSEvent) { ProfileTooltip.shared.hide(owner: ObjectIdentifier(self)) }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { ProfileTooltip.shared.hide(owner: ObjectIdentifier(self)) }
    }
}

private final class TooltipPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class ProfileTooltip {
    static let shared = ProfileTooltip()
    private let panel: TooltipPanel
    private let label = NSTextField(labelWithString: "")
    private var owner: ObjectIdentifier?
    private init() {
        panel = TooltipPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "Chrome Spaces Profile Name"
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.animationBehavior = .none
        let background = NSVisualEffectView()
        background.material = .popover; background.blendingMode = .behindWindow; background.state = .active
        background.wantsLayer = true; background.layer?.cornerRadius = 7; background.layer?.masksToBounds = true
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor; label.lineBreakMode = .byTruncatingMiddle
        background.addSubview(label); panel.contentView = background
    }
    func show(_ name: String, anchor: NSRect, parent: NSWindow, owner: ObjectIdentifier) {
        hide()
        self.owner = owner
        label.stringValue = name
        let size = NSSize(width: min(360, label.intrinsicContentSize.width + 20), height: 30)
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSPoint(x: anchor.midX, y: anchor.midY)) }) ?? parent.screen
        let visible = screen?.visibleFrame ?? anchor.insetBy(dx: -400, dy: -400)
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 4), visible.maxX - size.width - 4)
        var y = anchor.maxY + 8
        if y + size.height > visible.maxY { y = anchor.minY - size.height - 8 }
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: false)
        label.frame = NSRect(x: 10, y: 7, width: size.width - 20, height: 16)
        parent.addChildWindow(panel, ordered: .above)
        panel.orderFrontRegardless()
    }
    func hide(owner: ObjectIdentifier? = nil) {
        if let owner, owner != self.owner { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil); self.owner = nil
    }
}
