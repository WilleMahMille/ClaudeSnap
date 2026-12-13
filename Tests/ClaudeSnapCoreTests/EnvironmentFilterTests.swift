import Testing
@testable import ClaudeSnapCore

@Suite("Turning environments off")
struct EnvironmentFilterTests {
    private let app = SnapEnvironment(name: "app", kind: .desktop, folder: "/code/app")
    private let site = SnapEnvironment(name: "site", kind: .desktop, folder: "/code/site")
    private let tools = SnapEnvironment(name: "tools", kind: .terminal, folder: "/code/tools")

    @Test("Turned-off folders are dropped and the order is kept")
    func dropsDisabled() {
        let active = EnvironmentFilter.active([app, site, tools], disabledFolders: ["/code/site"])
        #expect(active == [app, tools])
    }

    @Test("Nothing turned off keeps every environment")
    func nothingDisabled() {
        #expect(EnvironmentFilter.active([app, site], disabledFolders: []) == [app, site])
    }

    @Test("Turning off every environment keeps them all, so the composer is never empty")
    func neverEmpty() {
        let all: Set<String> = ["/code/app", "/code/site"]
        #expect(EnvironmentFilter.active([app, site], disabledFolders: all) == [app, site])
    }

    @Test("Unknown folders in the setting are ignored")
    func unknownFolders() {
        #expect(EnvironmentFilter.active([app], disabledFolders: ["/gone"]) == [app])
    }

    @Test("An environment can be turned off only while another stays on")
    func canDisable() {
        let environments = [app, site]
        #expect(EnvironmentFilter.canDisable(app, in: environments, disabledFolders: []))
        #expect(EnvironmentFilter.canDisable(app, in: environments, disabledFolders: ["/code/site"]) == false)
    }
}
