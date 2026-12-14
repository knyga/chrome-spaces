import Foundation

/// Remembers the last normal Chrome window frame while allowing free movement/resizing.
public final class WindowPlacement<Window> {
    private var previousWindow: Window?
    private var frame: CGRect?
    private let same: (Window, Window) -> Bool
    public init(sameWindow: @escaping (Window, Window) -> Bool) { same = sameWindow }

    /// Returns a frame only when switching to a different window. Same-window events update the memory.
    public func destination(for window: Window, currentFrame: CGRect, fullscreen: Bool) -> CGRect? {
        guard !fullscreen else { previousWindow = nil; frame = nil; return nil }
        defer { previousWindow = window }
        guard let previousWindow, let frame, !same(previousWindow, window) else {
            frame = currentFrame
            return nil
        }
        return frame
    }
    public func record(_ window: Window, frame: CGRect, fullscreen: Bool) {
        if fullscreen { previousWindow = nil; self.frame = nil }
        else { previousWindow = window; self.frame = frame }
    }
    public func reset() { previousWindow = nil; frame = nil }
}

public enum ProfileLink {
    public static func url(profileID: String) -> URL {
        var components = URLComponents()
        components.scheme = "chromespaces"; components.host = "switch"
        components.queryItems = [URLQueryItem(name: "profile", value: profileID)]
        return components.url!
    }
    public static func profileID(from url: URL) -> String? {
        guard url.scheme == "chromespaces", url.host == "switch", url.path.isEmpty,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              items.count == 1, items[0].name == "profile", let id = items[0].value,
              ProfileDiscovery.isSafeComponent(id) else { return nil }
        return id
    }
}
