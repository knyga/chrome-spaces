import AppKit
import Carbon

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var label: String
}

final class HotKeys {
    var onPress: ((String) -> Void)?
    private var handler: EventHandlerRef?
    private var refs: [EventHotKeyRef] = []
    private var ids: [UInt32: String] = [:]
    init() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let profile = owner.ids[id.id] { owner.onPress?(profile) }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }
    func register(_ shortcuts: [String: Shortcut]) -> [String] {
        refs.forEach { UnregisterEventHotKey($0) }; refs = []; ids = [:]
        var failed: [String] = []
        for (offset, pair) in shortcuts.sorted(by: { $0.key < $1.key }).enumerated() {
            let id = UInt32(offset + 1)
            var ref: EventHotKeyRef?
            let result = RegisterEventHotKey(pair.value.keyCode, pair.value.modifiers, EventHotKeyID(signature: 0x43535043, id: id), GetApplicationEventTarget(), 0, &ref)
            if result == noErr, let ref { refs.append(ref); ids[id] = pair.key } else { failed.append(pair.key) }
        }
        return failed
    }
    deinit { refs.forEach { UnregisterEventHotKey($0) }; if let handler { RemoveEventHandler(handler) } }
}
