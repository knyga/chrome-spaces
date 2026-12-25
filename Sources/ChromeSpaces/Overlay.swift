import AppKit
import SwiftUI
import ChromeSpacesCore

// The native window keeps its final hit area throughout the reveal. Animate
// only the mask and artwork so buttons never reflow under the pointer.
struct FlyoutMotion {
    var progress: CGFloat = 1
    var spread: CGFloat = 1
    var originWidth: CGFloat = 32

    static func smooth(_ value: CGFloat) -> CGFloat {
        let t = min(1, max(0, value))
        return t * t * (3 - 2 * t)
    }

    func sample(open: Bool, elapsed: TimeInterval) -> FlyoutMotion {
        let distance = open ? 1 - progress : progress
        let duration = (open ? 0.320 : 0.210) * distance
        let t = duration > 0 ? min(1, max(0, elapsed / duration)) : 1
        let eased = open ? 1 - pow(1 - t, 4) : Self.smooth(t)
        return FlyoutMotion(progress: open ? progress + distance * t : progress * (1 - t),
                            spread: open ? spread + (1 - spread) * eased : spread * (1 - eased),
                            originWidth: originWidth)
    }

    func reveal(_ index: Int) -> CGFloat {
        if index == 0 { return 1 }
        let delay = min(0.225, CGFloat(index) * 0.045)
        return min(1, max(0, (progress - delay) / 0.77))
    }
}

final class SpacesModel: ObservableObject {
    @Published var profiles: [ChromeProfile] = []
    @Published var active: String?
    @Published var busy = false
    @Published var needsBackdrop = false
    @Published var flyout = false
    @Published var motion = FlyoutMotion()
    private var animation: Timer?
    private var opening = false

    func resetFlyout() {
        animation?.invalidate()
        animation = nil
        opening = false
        if flyout { flyout = false }
    }

    func animateFlyout(open: Bool, originWidth: CGFloat, reduceMotion: Bool, finished: @escaping () -> Void) {
        guard opening != open else { return }
        animation?.invalidate()
        opening = open
        if !flyout {
            motion = FlyoutMotion(progress: 0, spread: 0, originWidth: originWidth)
            flyout = true
        }
        let start = motion
        if reduceMotion {
            motion = start.sample(open: open, elapsed: 1)
            if !open { resetFlyout() }
            return
        }
        let began = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let elapsed = ProcessInfo.processInfo.systemUptime - began
            self.motion = start.sample(open: open, elapsed: elapsed)
            if self.motion.progress == (open ? 1 : 0) {
                timer.invalidate()
                self.animation = nil
                if !open { self.resetFlyout(); finished() }
            }
        }
        animation = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    var displayedProfiles: [ChromeProfile] {
        guard let current = profiles.first(where: { $0.id == active }) else { return profiles }
        return [current] + profiles.filter { $0.id != current.id }
    }
    @Published var rowWidth: CGFloat = 44
    var images: [String: NSImage] = [:]
    var select: ((ChromeProfile) -> Void)?
}

struct ProfileRow: View {
    @ObservedObject var model: SpacesModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var hovered: String?
    private var accent: Color {
        scheme == .dark ? Color(red: 0.33, green: 0.77, blue: 1) : Color(red: 0, green: 0.37, blue: 0.84)
    }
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
                    .frame(maxWidth: .infinity)
                    .mask(alignment: .leading) {
                        RoundedRectangle(cornerRadius: model.flyout ? revealHeight / 2 : 0)
                            .frame(width: revealWidth, height: revealHeight)
                            .offset(x: revealInset)
                    }
            }
        }
        .frame(maxWidth: .infinity)
        .scaleEffect(model.rowWidth < 32 ? model.rowWidth / 36 : 1)
        .frame(height: min(48, model.rowWidth))
        .background {
            if model.rowWidth >= 84 {
                let solid = model.needsBackdrop || reduceTransparency
                let surface = scheme == .dark ? Color(red: 0.188, green: 0.192, blue: 0.204)
                                              : Color(red: 0.95, green: 0.96, blue: 0.97)
                Capsule(style: .circular)
                    .fill(solid ? surface :
                            Color.primary.opacity(scheme == .dark ? 0.075 : 0.055))
                    .overlay(Capsule(style: .circular).strokeBorder(Color.primary.opacity(0.14), lineWidth: 1))
                    .frame(width: revealWidth, height: revealHeight)
                    .offset(x: revealInset)
                    .opacity(model.flyout ? FlyoutMotion.smooth(model.motion.progress * 5) : 1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var revealInset: CGFloat {
        let m = model.motion
        guard model.flyout, m.originWidth >= 32 else { return 0 }
        let center = ProfileRowLayout(width: model.rowWidth, count: model.profiles.count).firstCenter
        return (center - m.originWidth / 2) * (1 - m.spread)
    }

    private var revealWidth: CGFloat {
        let m = model.motion
        return model.flyout ? m.originWidth + (model.rowWidth - m.originWidth) * m.spread : model.rowWidth
    }

    private var revealHeight: CGFloat {
        let m = model.motion
        return model.flyout ? m.originWidth + (46 - m.originWidth) * m.spread : 46
    }

    private func movingAvatar(_ profile: ChromeProfile, index: Int, layout: ProfileRowLayout) -> some View {
        let m = model.motion
        let k = model.flyout ? m.reveal(index) : 1
        let remaining = pow(1 - k, 4)
        let tiny = model.flyout && index == 0 && m.originWidth < 32
        let shift = tiny ? m.originWidth / 2 - layout.firstCenter : -13 * remaining
        let scale = tiny ? m.originWidth / 36 : 1 - 0.36 * remaining + 0.045 * sin(.pi * k)
        return avatar(profile)
            .scaleEffect(min(1, layout.cellWidth / 34) * scale)
            .offset(x: shift)
            .opacity(FlyoutMotion.smooth(k * 1.75))
    }

    @ViewBuilder private var profileList: some View {
        let layout = ProfileRowLayout(width: model.rowWidth, count: model.profiles.count)
        let profiles = model.displayedProfiles
        let pinned = layout.scrolls && model.active != nil && profiles.first?.id == model.active ? 1 : 0
        HStack(spacing: 0) {
            if pinned == 1, let first = profiles.first {
                profileButton(first, index: 0, layout: layout)
            }
            let row = HStack(spacing: 0) {
                ForEach(Array(profiles.enumerated().dropFirst(pinned)), id: \.element.id) { index, profile in
                    profileButton(profile, index: index, layout: layout)
                }
            }
            if layout.scrolls {
                Group {
                    if #available(macOS 14, *) {
                        ScrollView(.horizontal, showsIndicators: false) { row.scrollTargetLayout() }
                            .scrollTargetBehavior(.viewAligned)
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) { row }
                    }
                }
                .frame(width: layout.cellWidth * CGFloat(layout.visibleCount - pinned), height: 40)
                .id(layout.visibleCount)
            } else {
                row
            }
        }
    }

    private func profileButton(_ profile: ChromeProfile, index: Int, layout: ProfileRowLayout) -> some View {
        Button { ProfileTooltip.shared.hide(); model.select?(profile) } label: {
            movingAvatar(profile, index: index, layout: layout)
                .frame(width: layout.cellWidth, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(ProfileButtonStyle()).disabled(model.busy)
        .allowsHitTesting(!model.flyout || model.motion.reveal(index) > 0.45)
        .onHover { inside in
            if inside { hovered = profile.id }
            else if hovered == profile.id { hovered = nil }
        }
        .background(ProfileHoverTarget(name: profile.menuName))
        .accessibilityLabel("Switch to \(profile.menuName)")
        .accessibilityValue(model.active == profile.id ? "Active profile" : "")
        .id(profile.id)
    }

    private func avatar(_ profile: ChromeProfile) -> some View {
        let active = model.active == profile.id
        let highlighted = hovered == profile.id
        return ZStack {
            if let image = model.images[profile.id] {
                Image(nsImage: image).resizable().interpolation(.high).scaledToFill()
            } else {
                Circle().fill(color(profile.id).gradient)
                Text(String(profile.name.prefix(2)).uppercased())
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
            }
        }
        .frame(width: 26, height: 26).clipShape(Circle())
        .overlay(Circle().strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
        .frame(width: 32, height: 32)
        .overlay(Circle().strokeBorder(active ? accent : highlighted ? Color.primary.opacity(0.35) : .clear,
                                       lineWidth: active ? 1.75 : 1))
        .frame(width: 34, height: 40)
        .overlay(alignment: .bottom) {
            if active && model.rowWidth >= 84 {
                Capsule(style: .circular).fill(accent).frame(width: 9, height: 2)
                    .opacity(model.flyout ? FlyoutMotion.smooth(model.motion.progress * 2) : 1)
            }
        }
    }

    private func color(_ id: String) -> Color {
        let hash = id.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xffff }
        return Color(hue: Double((hash * 137) % 360) / 360, saturation: 0.68, brightness: 0.51)
    }
}

private struct ProfileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.92 : 1)
    }
}

enum OverlayTheme: String, CaseIterable {
    case system = "Follow macOS", light = "Light", dark = "Dark"

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

final class OverlayPanel: NSPanel {
    func applyTheme(_ theme: OverlayTheme) {
        let desired = theme.appearance
        guard appearance?.name != desired?.name else { return }
        ProfileTooltip.shared.hide()
        appearance = desired
    }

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
        panel.appearance = parent.appearance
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
