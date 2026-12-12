import Carbon.HIToolbox
import ClaudeSnapCore

/// One system-wide hotkey via Carbon's RegisterEventHotKey, which needs no
/// Accessibility permission.
@MainActor
final class HotKeyCenter {
    enum HotKeyError: Error, CustomStringConvertible {
        case handlerInstall(OSStatus)
        case register(OSStatus)

        var description: String {
            switch self {
            case .handlerInstall(let status):
                return "Could not install the hotkey handler (OSStatus \(status))."
            case .register(let status) where status == eventHotKeyExistsErr:
                return "That hotkey is already taken by another app."
            case .register(let status):
                return "Could not register the hotkey (OSStatus \(status))."
            }
        }
    }

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var action: (() -> Void)?

    func register(_ spec: HotkeySpec, action: @escaping () -> Void) throws {
        unregister()
        self.action = action

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return OSStatus(eventNotHandledErr) }
                let center = Unmanaged<HotKeyCenter>.fromOpaque(userData).takeUnretainedValue()
                // Carbon delivers application events on the main thread.
                MainActor.assumeIsolated { center.action?() }
                return noErr
            },
            1, &eventType, context, &handlerRef
        )
        guard installStatus == noErr else { throw HotKeyError.handlerInstall(installStatus) }

        let hotKeyID = EventHotKeyID(signature: OSType(0x434C_534E), id: 1) // "CLSN"
        let registerStatus = RegisterEventHotKey(
            spec.keyCode, spec.carbonModifiers, hotKeyID,
            GetApplicationEventTarget(), 0, &hotKeyRef
        )
        guard registerStatus == noErr else {
            unregister()
            throw HotKeyError.register(registerStatus)
        }
    }

    func unregister() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
        hotKeyRef = nil
        handlerRef = nil
        action = nil
    }
}
