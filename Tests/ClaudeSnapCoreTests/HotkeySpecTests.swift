import Testing
@testable import ClaudeSnapCore

@Suite("Hotkey parsing")
struct HotkeySpecTests {
    @Test("Default is Cmd+Shift+Space")
    func defaultHotkey() throws {
        let spec = try HotkeySpec.parse(SnapConfig.defaultHotkey)
        #expect(spec.keyCode == 49)
        #expect(spec.carbonModifiers == HotkeySpec.carbonCommand | HotkeySpec.carbonShift)
    }

    @Test("Accepts aliases, spacing and any order")
    func aliases() throws {
        let spec = try HotkeySpec.parse(" Shift + CMD + s ")
        #expect(spec.keyCode == 1)
        #expect(spec.carbonModifiers == HotkeySpec.carbonCommand | HotkeySpec.carbonShift)

        let alt = try HotkeySpec.parse("ctrl+opt+5")
        #expect(alt.keyCode == 23)
        #expect(alt.carbonModifiers == HotkeySpec.carbonControl | HotkeySpec.carbonOption)
    }

    @Test("Rejects invalid specs", arguments: [
        "", "space", "cmd+", "cmd+shift", "cmd+nope", "hyper+space", "cmd+a+b",
    ])
    func rejectsInvalid(spec: String) {
        #expect(throws: HotkeySpec.ParseError.self) { try HotkeySpec.parse(spec) }
    }
}
