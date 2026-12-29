import ServiceManagement

/// Opening Whippet at login. macOS keeps the list, and the owner can change it in System Settings too, so it is read
/// each time.
enum LoginItem {
    enum State { case on, off, needsApproval }

    static var state: State {
        switch SMAppService.mainApp.status {
        case .enabled: .on
        case .requiresApproval: .needsApproval
        default: .off
        }
    }

    static func set(_ isOn: Bool) throws {
        if isOn { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
