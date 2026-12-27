import Carbon.HIToolbox
import SwiftUI

enum PanelShortcut: UInt32, CaseIterable {
    case history = 1, vault = 2, imageEditor = 3, screenshot = 4, screenText = 5

    private static let signature: OSType = 0x50414e4f
    var hotKeyID: EventHotKeyID { EventHotKeyID(signature:Self.signature,id:rawValue) }
    private var key: (label: String, code: Int) {
        switch self {
        case .screenText: return ("T",kVK_ANSI_T)
        case .history: return ("V",kVK_ANSI_V)
        case .vault: return ("K",kVK_ANSI_K)
        case .imageEditor, .screenshot: return ("G",kVK_ANSI_G)
        }
    }
    var keyCode: UInt32 { UInt32(key.code) }
    var preference: String {
        switch self {
        case .history: return "shortcut"
        case .vault: return "vaultShortcut"
        case .imageEditor: return "imageEditorShortcut"
        case .screenshot: return "screenshotShortcut"
        case .screenText: return "screenTextShortcut"
        }
    }
    var title: String {
        switch self {
        case .history: return "Panel kısayolu"
        case .vault: return "Kasa kısayolu"
        case .imageEditor: return "Görsel düzenleme kısayolu"
        case .screenshot: return "Ekran görüntüsü kısayolu"
        case .screenText: return "Ekrandan metin kopyala"
        }
    }
    var canDisable: Bool { self != .history }
    var defaultChoice: Int { self == .vault ? 3 : 0 }
    var options: [(label: String, modifiers: Int)] {
        if self == .screenText { return [("⌥ ⇧ T",optionKey | shiftKey),("⌃ ⌥ T",controlKey | optionKey)] }
        if self == .screenshot { return [("⌥ ⇧ G",optionKey | shiftKey)] }
        // Indices are saved in UserDefaults. Append new choices to preserve existing bindings.
        var result = [("⌘ ⇧ " + key.label, cmdKey | shiftKey),
                      ("⌘ ⌥ " + key.label, cmdKey | optionKey),
                      ("⌃ ⌥ " + key.label, controlKey | optionKey)]
        if self == .vault { result.append(("⌥ ⇧ K", optionKey | shiftKey)) }
        return result
    }

    static func action(for event: EventRef?) -> PanelShortcut? {
        var key = EventHotKeyID()
        guard GetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                nil,MemoryLayout<EventHotKeyID>.size,nil,&key) == noErr,
              key.signature == signature else { return nil }
        return PanelShortcut(rawValue:key.id)
    }
}

@MainActor
final class GlobalShortcuts: ObservableObject {
    private var tokens: [PanelShortcut:EventHotKeyRef] = [:]
    @Published private(set) var choices = Dictionary(uniqueKeysWithValues:PanelShortcut.allCases.map {
        ($0,UserDefaults.standard.object(forKey:$0.preference) as? Int ?? $0.defaultChoice)
    })
    @Published private(set) var unavailable = Set<PanelShortcut>()

    func registerAll() {
        for action in PanelShortcut.allCases {
            if !register(action,choice:choices[action] ?? action.defaultChoice) { unavailable.insert(action) }
        }
    }

    func register(_ action: PanelShortcut, choice: Int) -> Bool {
        if choice == choices[action], tokens[action] != nil { return true }
        var token: EventHotKeyRef?
        if !action.canDisable || choice != -1 {
            let options = action.options
            guard options.indices.contains(choice),
                  RegisterEventHotKey(action.keyCode,UInt32(options[choice].modifiers),action.hotKeyID,
                                      GetApplicationEventTarget(),0,&token) == noErr else { return false }
        }
        // Keep the previous binding if the replacement cannot be registered.
        if let old = tokens[action] { UnregisterEventHotKey(old) }
        tokens[action] = token
        unavailable.remove(action)
        if choices[action] != choice {
            choices[action] = choice
            UserDefaults.standard.set(choice,forKey:action.preference)
        }
        return true
    }
}
