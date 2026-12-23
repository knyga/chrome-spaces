import AppKit
import SwiftUI
import ChromeSpacesCore

final class SpacesModel: ObservableObject {
    @Published var profiles: [ChromeProfile] = []
    @Published var active: String?
    @Published var busy = false
    @Published var needsBackdrop = false
    @Published var rowWidth: CGFloat = 44
    var images: [String: NSImage] = [:]
    var select: ((ChromeProfile) -> Void)?
}

struct ProfileRow: View {
    @ObservedObject var model: SpacesModel
    var body: some View {
        Group {
            if model.rowWidth < 84 {
                if let profile = model.profiles.first(where: { $0.id == model.active }) {
                    avatar(profile)
                        .background(ProfileHoverTarget(name: profile.menuName))
                        .accessibilityLabel(profile.menuName)
                        .accessibilityValue("Active profile")
                } else {
                    Image(systemName: "person.crop.circle")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Current profile unavailable")
                }
            } else {
                profileList
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 48)
        .background {
            if model.needsBackdrop && model.rowWidth >= 84 {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
                    }
            }
        }
    }

    @ViewBuilder private var profileList: some View {
        let layout = ProfileRowLayout(width: model.rowWidth, count: model.profiles.count)
        let row = HStack(spacing: 0) {
            ForEach(model.profiles) { profile in
                Button { ProfileTooltip.shared.hide(); model.select?(profile) } label: {
                    avatar(profile)
                        .scaleEffect(min(1, layout.cellWidth / 36))
                        .frame(width: layout.cellWidth, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(model.busy)
                .background(ProfileHoverTarget(name: profile.menuName))
                .accessibilityLabel("Switch to \(profile.menuName)")
                .accessibilityValue(model.active == profile.id ? "Active profile" : "")
                .id(profile.id)
            }
        }
        if layout.scrolls {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) { row }
                    .onAppear { if let id = model.active { proxy.scrollTo(id, anchor: .center) } }
                    .onChange(of: model.active) { id in
                        if let id { proxy.scrollTo(id, anchor: .center) }
                    }
            }
            .frame(height: 40)
        } else {
            row
        }
    }

    private func avatar(_ profile: ChromeProfile) -> some View {
        ZStack {
            if let image = model.images[profile.id] {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Circle().fill(color(profile.id).gradient)
                Text(String(profile.name.prefix(2)).uppercased())
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: 28, height: 28).clipShape(Circle())
        .padding(3)
        .overlay(Circle().stroke(model.active == profile.id ? Color.accentColor : .clear, lineWidth: 2))
        .frame(width: 36, height: 40)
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
        isOpaque = false; backgroundColor = .clear; hasShadow = false
        isMovable = false; animationBehavior = .none
        let host = NSHostingView(rootView: ProfileRow(model: model))
        host.sizingOptions = []
        contentView = host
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

extension NSStatusItem {
    func showAccessibilityStatus(trusted: Bool) {
        length = trusted ? NSStatusItem.squareLength : NSStatusItem.variableLength
        button?.title = trusted ? "" : "Chrome Spaces"
        button?.imagePosition = trusted ? .imageOnly : .imageLeading
        let symbol = trusted ? "person.crop.square.filled.and.at.rectangle" : "exclamationmark.triangle"
        button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Chrome Spaces")
            ?? NSImage(systemSymbolName: "person.circle", accessibilityDescription: "Chrome Spaces")
        button?.toolTip = trusted ? "Chrome Spaces" : SwitchError.permission.localizedDescription
    }
}
