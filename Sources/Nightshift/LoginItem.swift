import AppKit
import ServiceManagement

/// Opening Nightshift when the Mac starts. macOS keeps the setting (System Settings → General → Login Items), so it
/// is read from there each time and never stored here.
@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    static func toggle() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()   // Turned off there, so only there can it be turned on
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            if service.status == .requiresApproval { return SMAppService.openSystemSettingsLoginItems() }
            let alert = NSAlert()
            alert.messageText = "Launch at Login couldn’t be changed"
            alert.informativeText = error.localizedDescription
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }
}
