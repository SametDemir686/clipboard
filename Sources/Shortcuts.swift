import Carbon.HIToolbox
import SwiftUI

enum PanelShortcut: UInt32, CaseIterable {
    case history = 1, vault = 2

    private static let signature: OSType = 0x50414e4f
    var hotKeyID: EventHotKeyID { EventHotKeyID(signature:Self.signature,id:rawValue) }
    var keyCode: UInt32 { UInt32(self == .history ? kVK_ANSI_V : kVK_ANSI_K) }
    var preference: String { self == .history ? "shortcut" : "vaultShortcut" }
    var title: String { self == .history ? "Panel kısayolu" : "Kasa kısayolu" }
    var labels: [String] {
        let key = self == .history ? "V" : "K"
        return ["⌘ ⇧ ","⌘ ⌥ ","⌃ ⌥ "].map { $0 + key }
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
        ($0,UserDefaults.standard.integer(forKey:$0.preference))
    })
    @Published private(set) var unavailable = Set<PanelShortcut>()

    func registerAll() {
        for action in PanelShortcut.allCases {
            if !register(action,choice:choices[action] ?? 0) { unavailable.insert(action) }
        }
    }

    func register(_ action: PanelShortcut, choice: Int) -> Bool {
        if choice == choices[action], tokens[action] != nil { return true }
        var token: EventHotKeyRef?
        if action != .vault || choice != -1 {
            let modifiers = [cmdKey | shiftKey,cmdKey | optionKey,controlKey | optionKey]
            guard modifiers.indices.contains(choice),
                  RegisterEventHotKey(action.keyCode,UInt32(modifiers[choice]),action.hotKeyID,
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
