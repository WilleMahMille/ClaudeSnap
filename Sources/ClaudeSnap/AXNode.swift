import ApplicationServices

/// Thin, read-mostly wrapper around an Accessibility element.
struct AXNode {
    let element: AXUIElement

    static func application(pid: pid_t) -> AXNode {
        AXNode(element: AXUIElementCreateApplication(pid))
    }

    func string(_ attribute: String) -> String? {
        value(attribute) as? String
    }

    func number(_ attribute: String) -> Int? {
        (value(attribute) as? NSNumber)?.intValue
    }

    var role: String { string(kAXRoleAttribute) ?? "" }

    /// What a person would call it: description, else title.
    var label: String {
        [string(kAXDescriptionAttribute), string(kAXTitleAttribute)]
            .compactMap { $0 }
            .first { !$0.isEmpty } ?? ""
    }

    /// An attribute holding a list of elements, such as AXWindows.
    func nodes(_ attribute: String) -> [AXNode] {
        (value(attribute) as? [AXUIElement])?.map(AXNode.init) ?? []
    }

    var children: [AXNode] {
        (value(kAXChildrenAttribute) as? [AXUIElement])?.map(AXNode.init) ?? []
    }

    var parent: AXNode? {
        guard let raw = value(kAXParentAttribute), CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        return AXNode(element: raw as! AXUIElement)
    }

    func ancestor(levels: Int) -> AXNode {
        var current = self
        for _ in 0..<levels { current = current.parent ?? current }
        return current
    }

    /// Breadth-first, bounded so a huge tree cannot stall the caller.
    func descendants(limit: Int = 8000) -> [AXNode] {
        var result: [AXNode] = []
        var queue = [self]
        var index = 0
        while index < queue.count, result.count < limit {
            let node = queue[index]
            index += 1
            result.append(node)
            queue.append(contentsOf: node.children)
        }
        return result
    }

    @discardableResult
    func press() -> Bool {
        AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }

    @discardableResult
    func set(_ attribute: String, to newValue: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, attribute as CFString, newValue) == .success
    }

    private func value(_ attribute: String) -> CFTypeRef? {
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &raw) == .success else { return nil }
        return raw
    }
}
