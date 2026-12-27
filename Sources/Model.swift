import AppKit
import Combine
import CryptoKit
import LocalAuthentication
import SwiftUI

@MainActor
final class Model: ObservableObject {
    enum Page { case history, vault, edit, preferences, welcome }
    @Published var page: Page = .history
    @Published var rows: [Row] = []
    @Published var query = "" { didSet { selectFirst() } }
    @Published var selected: UUID? {
        didSet {
            if selected != oldValue {
                setImageExpanded(false)
                clearPreviewSelection()
            }
        }
    }
    @Published private(set) var previewSelection = ""
    @Published private(set) var imageExpanded = false
    @Published private(set) var imageEditing = false
    // A capture is a draft. Keep the original out of history and iCloud.
    @Published private var screenshot: (clip: Clip, row: Row, layout: CaptureLayout)?
    var captureLayout: CaptureLayout? { screenshot?.layout }
    let imageCommands = PassthroughSubject<ImageEditCommand,Never>()
    @Published private(set) var imageZoom: CGFloat = 1
    var resizeForImage: (Bool,CaptureLayout?) -> Void = { _,_ in }
    static let maxZoom: CGFloat = 8
    @Published var copied: UUID?
    @Published private(set) var failedScans = Set<UUID>()
    private var scanning = false
    @Published var message = ""
    @Published var vault: Vault?
    @Published var draft = Credential()
    @Published private(set) var auth: LAContext?
    @Published private(set) var vaultError: String?
    var restoreVaultFocus: () -> Void = {}
    var vaultPanelFocused: () -> Bool = { false }
    @Published var paused = UserDefaults.standard.bool(forKey:"paused")
    @Published var excluded = UserDefaults.standard.string(forKey:"excluded") ?? "com.apple.Passwords, com.agilebits.onepassword7, com.1password.1password"
    @Published var syncStatus = "Bu Mac’te"
    @Published var folder: URL? = UserDefaults.standard.url(forKey:"drive")
    let shortcuts = GlobalShortcuts()
    @Published var denied = false
    @Published var pasteAllowed = false
    @Published var focusID = UUID()
    private var feedback: Timer?
    private var timeout: Timer?
    private let worker = SyncWorker()
    private var syncing = false
    private var driveKey: SymmetricKey?
    let board: Board
    let history: History
    let directory: URL
    var onPaste: () -> Void = {}
    var onClose: () -> Void = {}
    var openURL: (URL) -> Bool = { NSWorkspace.shared.open($0) }
    var ready: Bool { UserDefaults.standard.bool(forKey:"consent") }
    let thumbnails = NSCache<NSUUID,NSImage>()

    init(directory: URL, board: Board) throws {
        self.directory = directory
        self.board = board
        history = try History(at:directory)
        rows = try history.rows()
        thumbnails.countLimit = 100
        if !ready { page = .welcome }
        if folder != nil { syncStatus = "Eşitleme bekleniyor" }
        selectFirst()
        scheduleScans()
    }
    var filtered: [Row] { query.isEmpty ? rows : rows.filter { $0.matches(query) } }
    func previewRow(_ id: UUID) -> Row? {
        if let screenshot, screenshot.clip.id == id { return screenshot.row }
        return rows.first { $0.id == id }
    }
    private var nextScan: Row? {
        func pending(_ row: Row) -> Bool {
            row.kind == .image && row.recognizedText == nil && !failedScans.contains(row.id)
        }
        if let row = screenshot?.row, pending(row) { return row }
        return rows.first { $0.id == selected && pending($0) } ?? rows.first(where:pending)
    }
    var hasPendingScans: Bool { nextScan != nil }
    private func scheduleScans() {
        guard !scanning, hasPendingScans else { return }
        scanning = true
        Task {
            defer { scanning = false }
            while let row = nextScan {
                do {
                    if let capture = screenshot?.clip, capture.id == row.id, let png = capture.png {
                        let text = try await Task.detached(priority:.utility) { try ImageText.recognize(png) }.value
                        if screenshot?.clip.id == row.id { screenshot?.row.recognizedText = text }
                        continue
                    }
                    let text = try await ImageText.index(row,directory:directory)
                    guard let i = rows.firstIndex(where:{ $0.id == row.id }) else { continue }
                    rows[i].recognizedText = text
                    if page == .history && selected == nil { selectFirst() }
                } catch {
                    if previewRow(row.id) != nil { failedScans.insert(row.id) }
                }
            }
        }
    }
    func retryScan(_ id: UUID) {
        failedScans.remove(id)
        scheduleScans()
    }
    func openScreenshot(_ region: CapturedRegion, visibleFrame: CGRect) {
        if page != .history || imageExpanded { show(.history) }
        clearPreviewSelection()
        var clip = Clip(source:"Ekran görüntüsü")
        clip.png = region.png
        screenshot = (clip,Row(clip),CaptureLayout(selection:region.bounds,visible:visibleFrame))
        selected = clip.id
        setImageExpanded(true)
        scheduleScans()
    }
    func openImageFromShortcut() {
        guard auth == nil, page != .edit, page != .preferences else { return }
        if imageExpanded {
            setImageEditing(true)
            return
        }
        if page != .history { show(.history) }
        let selection = rows.first { $0.id == selected && $0.kind == .image }
        guard let image = selection ?? rows.first(where:{ $0.kind == .image }) else {
            tell("Geçmişte görsel yok. Önce bir görsel kopyala.")
            return
        }
        if !image.matches(query) { query = "" }
        selected = image.id
        clearPreviewSelection()
        setImageExpanded(true)
    }
    func setImageExpanded(_ expanded: Bool) {
        guard expanded != imageExpanded, !expanded || current?.kind == .image else { return }
        imageZoom = 1
        imageEditing = expanded && previewSelection.isEmpty
        imageExpanded = expanded
        if !expanded, let id = screenshot?.clip.id {
            screenshot = nil
            failedScans.remove(id)
            if selected == id { selectFirst() }
        }
        resizeForImage(expanded,captureLayout)
    }
    func setImageEditing(_ editing: Bool) {
        guard imageExpanded, imageEditing != editing else { return }
        clearPreviewSelection()
        imageEditing = editing
    }
    func handleImageShortcut(_ event: NSEvent) -> Bool {
        guard imageEditing, event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection([.command,.shift,.option,.control])
        let field = event.window?.firstResponder as? NSTextView
        switch (event.charactersIgnoringModifiers?.lowercased(),modifiers) {
        case ("z", .command), ("z", [.command,.shift]):
            if field?.isFieldEditor == true { return false }
            imageCommands.send(modifiers.contains(.shift) ? .redo : .undo)
        case ("c", .command):
            if let field, field.isFieldEditor, field.selectedRange().length > 0 { return false }
            if !event.isARepeat { imageCommands.send(.copyAndClose) }
        default: return false
        }
        return true
    }
    func zoomImage(to factor: CGFloat) {
        guard imageExpanded else { return }
        let value = min(Self.maxZoom,max(1,factor))
        if imageZoom != value { imageZoom = value }
    }
    func clearPreviewSelection() {
        if !previewSelection.isEmpty { previewSelection = "" }
    }
    func selectPreviewText(_ text: String, for id: UUID) {
        guard page == .history, selected == id, previewSelection != text else { return }
        previewSelection = text
    }
    func linkDestination(for row: Row) -> URL? {
        guard page == .history, row.kind == .link ||
            ((row.kind == .rich || row.kind == .text) && row.search.localizedCaseInsensitiveContains("http")) else { return nil }
        // Titles may be truncated or differ from the actual pasteboard URL.
        return try? history.clip(row.id).browserURL
    }
    func openLink(_ url: URL) {
        guard page == .history else { return }
        if openURL(url) { onClose() }
        else { tell("Bağlantı açılamadı") }
    }
    func copyShortcut() {
        if let id = selected, page == .history, !previewSelection.isEmpty {
            copyPreviewText(id)
        } else {
            perform(selected)
        }
    }
    func copyPreviewText(_ id: UUID) {
        guard page == .history, selected == id, let row = previewRow(id),
              row.kind != .files else { return }
        let text = previewSelection.isEmpty ? (row.recognizedText ?? "") : previewSelection
        guard !text.isEmpty else { return }
        do {
            try putPlainText(text)
            tell(previewSelection.isEmpty ? "Metin kopyalandı" : "Seçim kopyalandı")
        } catch { tell(error.localizedDescription) }
    }
    func copyScreenText(_ png: Data) async throws -> Bool {
        let change = board.board.changeCount
        let text = try await Task.detached(priority:.userInitiated) {
            try ImageText.recognize(png)
        }.value
        try Task.checkCancellation()
        guard !text.isEmpty else { return false }
        guard board.board.changeCount == change else { throw Problem("Pano değişti, metin kopyalanmadı.") }
        try putPlainText(text)
        return true
    }
    private func putPlainText(_ text: String) throws {
        var content = Clip(source:"Pano")
        content.text = text
        try board.put(content)
    }
    var accounts: [Credential] {
        (vault?.entries ?? []).filter { query.isEmpty || $0.title.localizedStandardContains(query) || $0.user.localizedStandardContains(query) }
    }
    var ids: [UUID] { page == .vault ? accounts.map(\.id) : filtered.map(\.id) }
    private var cached: Clip?
    var current: Clip? {
        guard page == .history, let selected else { return nil }
        if let screenshot, screenshot.clip.id == selected { return screenshot.clip }
        if cached?.id != selected { cached = try? history.clip(selected) }
        return cached
    }
    func thumbnail(_ id: UUID) -> NSImage? {
        if let image = thumbnails.object(forKey:id as NSUUID) { return image }
        guard let image = try? history.clip(id).thumbnail(80) else { return nil }
        thumbnails.setObject(image,forKey:id as NSUUID)
        return image
    }
    func selectFirst() { selected = ids.first }
    func step(_ direction: Int) {
        let all = ids
        guard !all.isEmpty else { return }
        selected = all[((all.firstIndex(where: { $0 == selected }) ?? 0) + direction + all.count) % all.count]
    }
    func reload() throws {
        let latest = try history.rows()
        guard latest.map(\.id) != rows.map(\.id) else { return }
        rows = latest
        failedScans = failedScans.filter { previewRow($0) != nil }
        if let id = cached?.id, !rows.contains(where: { $0.id == id }) { cached = nil }
        if page == .history && screenshot == nil && !ids.contains(where: { $0 == selected }) { selectFirst() }
        scheduleScans()
    }
    func start() {
        board.skipCurrent()
        UserDefaults.standard.set(true,forKey:"consent")
        show(.history)
    }
    func pause() {
        board.skipCurrent()
        paused.toggle()
        UserDefaults.standard.set(paused,forKey:"paused")
    }
    func checkPasteAccess() {
        pasteAllowed = AXIsProcessTrusted()
    }
    func openPasteSettings() {
        checkPasteAccess()
        guard !pasteAllowed else { return }
        if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
           NSWorkspace.shared.open(url) { return }
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
    }
    func poll() {
        guard ready && !paused else { return }
        let blocked = board.blocked
        if denied != blocked { denied = blocked }
        let app = NSWorkspace.shared.frontmostApplication
        let excludedApps = excluded.components(separatedBy:",").map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }
        guard let clip = board.take(source:app?.localizedName ?? "Mac",excluded:blocked || app == nil ||
                                    excludedApps.contains(app?.bundleIdentifier ?? "") || page == .edit || page == .preferences) else { return }
        do { try history.insert(clip); try reload() }
        catch { tell("Geçmiş kaydedilemedi") }
    }
    func tell(_ text: String, id: UUID? = nil) {
        feedback?.invalidate()
        message = text
        copied = id
        feedback = Timer.scheduledTimer(withTimeInterval:2.5,repeats:false) { [weak self] _ in
            Task { @MainActor in self?.copied = nil; self?.message = "" }
        }
    }
    func pasteHistory(_ id: UUID?, wholeRecord: Bool = false) {
        guard page == .history, let id, ids.contains(id) else { return }
        do {
            if !wholeRecord, selected == id, !previewSelection.isEmpty {
                try putPlainText(previewSelection)
            } else {
                selected = id
                try board.put(history.clip(id))
            }
            onPaste()
        } catch { tell(error.localizedDescription) }
    }
    func pasteVault(_ id: UUID) {
        guard page == .vault, let entry = accounts.first(where: { $0.id == id }) else { return }
        do {
            try board.putSecret(entry.password)
            onPaste()
        } catch { tell(error.localizedDescription) }
    }
    func perform(_ id: UUID?) {
        guard let id else { return }
        do {
            if page == .vault, let entry = accounts.first(where:{ $0.id == id }) {
                try board.putSecret(entry.password)
                tell("Şifre kopyalandı · 15 sn",id:id)
            } else if page == .history {
                try board.put(history.clip(id))
                tell("Kopyalandı",id:id)
            }
        } catch { tell(error.localizedDescription) }
    }
    func remove(_ id: UUID) {
        do {
            if page == .vault { try vault?.remove(id); query = "" }
            else if page == .history { try history.remove(id); try reload() }
        } catch { tell("Kayıt silinemedi") }
    }
    func clear() {
        do {
            try history.clear()
            thumbnails.removeAllObjects()
            try reload()
            show(.history)
        } catch { tell("Geçmiş temizlenemedi") }
    }
    func lock() {
        auth?.invalidate()
        auth = nil
        vaultError = nil
        timeout?.invalidate()
        vault = nil
        draft = Credential()
        if page == .edit || page == .vault { page = .vault; query = "" }
    }
    func dismiss() {
        if page == .preferences || page == .edit { board.skipCurrent() }
        show(ready ? .history : .welcome)
    }
    func activity() {
        guard vault != nil else { return }
        timeout?.invalidate()
        timeout = Timer.scheduledTimer(withTimeInterval:60,repeats:false) { [weak self] _ in
            Task { @MainActor in self?.lock() }
        }
    }
    func show(_ next: Page) {
        setImageExpanded(false)
        clearPreviewSelection()
        if page == .preferences || page == .edit { board.skipCurrent() }
        if next != .vault && next != .edit { lock() }
        if next != .edit { draft = Credential() }
        page = next
        query = ""
        message = ""
        copied = nil
        focusID = UUID()
    }
    // LocalAuthentication can finish before AppKit returns focus to our panel.
    // Never reveal a vault for a dismissed panel or a superseded unlock request.
    static func waitForVaultFocus(isCurrent: () -> Bool, focused: () -> Bool, restore: () -> Void) async throws {
        var stable = false
        for attempt in 0..<60 {
            guard isCurrent() else { throw CancellationError() }
            let ready = focused()
            if ready && stable { return }
            if !ready && (attempt == 2 || attempt == 12) { restore() }
            stable = ready
            try await Task.sleep(for:.milliseconds(35))
        }
        throw Problem("Pano yeniden odaklanamadı. Panele tıklayıp tekrar dene.")
    }
    func openVaultFromShortcut(present: () -> Void) {
        // Don't discard an open draft or start a second authentication prompt.
        guard auth == nil, page != .edit, !imageExpanded else { return }
        if page != .vault { show(.vault) }
        present()
        unlock()
    }
    func unlock() {
        guard page == .vault, vault == nil, auth == nil else { return }
        vaultError = nil
        let ctx = LAContext()
        auth = ctx
        ctx.localizedReason = "Pano’daki yerel şifre kasasını aç."
        Task {
            defer { if auth === ctx { auth = nil }; ctx.invalidate() }
            guard auth === ctx, page == .vault else { return }
            do {
                guard try await ctx.evaluatePolicy(.deviceOwnerAuthentication,localizedReason:ctx.localizedReason) else {
                    throw Problem("Mac kimlik doğrulaması tamamlanamadı.")
                }
                guard auth === ctx, page == .vault else { return }
                let opened = try await Task.detached { try Vault(context:ctx) }.value
                try await Self.waitForVaultFocus(
                    isCurrent: { self.auth === ctx && self.page == .vault },
                    focused: vaultPanelFocused,
                    restore: restoreVaultFocus
                )
                guard auth === ctx, page == .vault else { return }
                vault = opened
                show(.vault)
                activity()
            } catch {
                guard auth === ctx, page == .vault else { return }
                if let failure = error as? Problem {
                    vaultError = failure.errorDescription
                } else if let failure = error as? LAError {
                    vaultError = failure.code == .userCancel ? "Doğrulama iptal edildi." :
                        "Mac kimlik doğrulaması tamamlanamadı (\(failure.errorCode))."
                } else if error is DecodingError {
                    vaultError = "Kasa kaydı okunamadı. Mevcut kayıt korunuyor."
                } else {
                    let code = error as NSError
                    vaultError = "Kasa anahtarı kullanılamadı (\(code.domain) \(code.code))."
                }
            }
        }
    }
    func save() {
        guard let vault else { return }
        do { try vault.save(draft); show(.vault) }
        catch { tell("Giriş kaydedilemedi.") }
    }
    func sync() {
        guard ready, let folder, !syncing else { return }
        syncing = true
        Task {
            defer { syncing = false }
            do {
                if driveKey == nil, let data = try Keychain.load("sync."+folder.path), data.count == 32 {
                    driveKey = SymmetricKey(data:data)
                }
                guard let key = driveKey else { throw Problem("Anahtar bulunamadı.") }
                try await worker.update(folder:folder,key:key,local:directory)
                try reload()
                if self.folder == folder { syncStatus = "iCloud Drive" }
            } catch {
                if self.folder == folder { syncStatus = "Eşitleme bekliyor · klasörü ve anahtarı kontrol et" }
            }
        }
    }
    func configure(folder: URL, code: String, create: Bool) throws {
        guard let bytes = Data(base64Encoded:code.trimmingCharacters(in:.whitespacesAndNewlines)), bytes.count == 32 else {
            throw Problem("32 baytlık geçerli bir eşitleme anahtarı gir.")
        }
        let key = SymmetricKey(data:bytes)
        let account = "sync."+folder.path
        let saved = try Keychain.load(account)
        if let saved, saved != bytes { throw Problem("Bu klasör için farklı bir anahtar kayıtlı.") }
        _ = try Drive(folder:folder,key:key,create:create)
        if saved == nil { try Keychain.store(account,bytes) }
        driveKey = key
        self.folder = folder
        UserDefaults.standard.set(folder,forKey:"drive")
        sync()
    }
    func disconnect() {
        folder = nil
        driveKey = nil
        UserDefaults.standard.removeObject(forKey:"drive")
        syncStatus = "Bu Mac’te"
    }
}
