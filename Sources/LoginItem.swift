import ServiceManagement
import SwiftUI

enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            switch status {
            case .enabled, .requiresApproval: return
            default: try SMAppService.mainApp.register()
            }
        } else if status == .enabled || status == .requiresApproval {
            try SMAppService.mainApp.unregister()
        }
    }

    static var description: String {
        switch status {
        case .enabled: return "enabled"
        case .requiresApproval: return "requiresApproval"
        case .notRegistered: return "notRegistered"
        case .notFound: return "notFound"
        @unknown default: return "unknown"
        }
    }
}

struct LoginItemSetting: View {
    @State private var status = LoginItem.status
    @State private var failure: String?

    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            Toggle("Oturum açıldığında Pano’yu başlat",isOn:Binding(
                get: { status == .enabled },
                set: { enabled in
                    failure = nil
                    do { try LoginItem.setEnabled(enabled) }
                    catch { failure = "Başlangıç ayarı değiştirilemedi. " + error.localizedDescription }
                    status = LoginItem.status
                }
            )).toggleStyle(.switch).disabled(status == .requiresApproval)
            if let failure { Text(failure).foregroundStyle(.red) }
            if status == .requiresApproval || status == .notFound || failure != nil {
                Button("Sistem Ayarları’nda giriş öğelerini aç") {
                    SMAppService.openSystemSettingsLoginItems()
                }
            }
        }
        .onAppear { status = LoginItem.status }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            status = LoginItem.status
        }
    }
}
