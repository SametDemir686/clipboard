import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class Delegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private var status: NSStatusItem!
    private var panel: FloatingPanel!
    private var model: Model!
    private var target: NSRunningApplication?
    private var monitor: Any?
    private var polling: Timer?
    private var capture: RegionCapture?
    private var textScan: Task<Void,Never>?
    private var notice: NSPanel?
    private var promptedForPaste = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        let directory = FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("local.sametdemir.Pano",isDirectory:true)
        do { model = try Model(directory:directory,board:Board(.general)) }
        catch { NSAlert(error:error).runModal(); NSApp.terminate(nil); return }
        model.onClose = { [weak self] in self?.close() }
        model.onPaste = { [weak self] in self?.paste() }
        setupMenu()
        panel = FloatingPanel(contentRect:NSRect(x:0,y:0,width:706,height:476),styleMask:[.borderless],backing:.buffered,defer:false)
        panel.level = .floating
        panel.hasShadow = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        panel.delegate = self
        panel.install(model)
        model.restoreVaultFocus = { [weak self] in
            guard let self, self.panel.isVisible, !NSApp.isHidden, self.panel.attachedSheet == nil else { return }
            // An accessory app can stay inactive after the system password dialog.
            // Do not take focus back from an unrelated app the user switched to.
            if let front = NSWorkspace.shared.frontmostApplication,
               front.activationPolicy == .regular, front.processIdentifier != self.target?.processIdentifier,
               front.processIdentifier != getpid() { return }
            self.activatePanel()
        }
        model.vaultPanelFocused = { [weak panel] in
            guard let panel else { return false }
            return panel.isVisible && panel.isKeyWindow && NSApp.isActive && panel.attachedSheet == nil
        }

        var spec = EventTypeSpec(eventClass:OSType(kEventClassKeyboard),eventKind:UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(),{ _,event,_ in
            guard let action = PanelShortcut.action(for:event) else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { (NSApp.delegate as? Delegate)?.handleShortcut(action) }
            return noErr
        },1,&spec,nil,nil)
        model.shortcuts.registerAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.leftMouseDown,.scrollWheel]) { [weak self] event in
            guard let self else { return event }
            return self.key(event)
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification,NSWorkspace.sessionDidResignActiveNotification,NSWorkspace.screensDidSleepNotification] {
            center.addObserver(self,selector:#selector(secure),name:name,object:nil)
        }
        DistributedNotificationCenter.default().addObserver(self,selector:#selector(secure),name:Notification.Name("com.apple.screenIsLocked"),object:nil)
        polling = Timer.scheduledTimer(timeInterval:0.45,target:self,selector:#selector(poll),userInfo:nil,repeats:true)
        Timer.scheduledTimer(timeInterval:12,target:self,selector:#selector(sync),userInfo:nil,repeats:true)
        if !model.ready { show(.welcome) }
        else if !model.shortcuts.unavailable.isEmpty { show(.preferences) }
        if CommandLine.arguments.contains("--request-paste-access") {
            requestPasteAccess()
        }
        sync()
    }
    private func setupMenu() {
        let main = NSMenu()
        let edit = NSMenu()
        for (label,selector,key) in [("Kes","cut:","x"),("Kopyala","copy:","c"),("Yapıştır","paste:","v"),("Tümünü seç","selectAll:","a")] {
            edit.addItem(withTitle:label,action:Selector(selector),keyEquivalent:key)
        }
        main.addItem(withTitle:"Pano",action:nil,keyEquivalent:"")
        main.addItem(withTitle:"Düzen",action:nil,keyEquivalent:"").submenu = edit
        NSApp.mainMenu = main
        status = NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName:"list.clipboard",accessibilityDescription:"Pano")
        let menu = NSMenu()
        menu.delegate = self
        status.menu = menu
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        if !menu.items.isEmpty { menu.removeAllItems() }
        func item(_ title: String,_ action: Selector) {
            menu.addItem(withTitle:title,action:action,keyEquivalent:"").target = self
        }
        item("Pano’yu aç",#selector(openPanel))
        if model.ready {
            if model.denied { menu.addItem(withTitle:"Pano erişimi kapalı",action:nil,keyEquivalent:"") }
            for action in model.shortcuts.unavailable {
                menu.addItem(withTitle:action.title + " kullanılamıyor",action:nil,keyEquivalent:"")
            }
            item(model.paused ? "Kaydı sürdür" : "Kaydı duraklat",#selector(pause))
            item("Ayarlar…",#selector(settings))
        }
        menu.addItem(.separator())
        item("Pano’dan çık",#selector(quit))
    }
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool) -> Bool {
        openPanel()
        return true
    }
    @objc func poll() { model.poll() }
    @objc func sync() { model.sync() }
    @objc func settings() { show(.preferences) }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func pause() {
        model.pause()
        status.button?.image = NSImage(systemSymbolName:model.paused ? "pause.circle" : "list.clipboard",accessibilityDescription:"Pano")
    }
    @objc func openPanel() { show(.history) }
    @objc func secure() {
        textScan?.cancel()
        notice?.orderOut(nil)
        capture?.cancel()
        capture = nil
        model.board.expire()
        close()
    }
    private func handleShortcut(_ action: PanelShortcut) {
        guard panel.attachedSheet == nil, capture == nil else { return }
        switch action {
        case .history:
            if panel.isVisible { close() } else { openPanel() }
        case .vault:
            guard model.ready else { show(.welcome); return }
            model.openVaultFromShortcut { if !self.panel.isVisible { self.presentPanel() } }
        case .imageEditor:
            guard model.ready else { show(.welcome); return }
            if !panel.isVisible {
                // Check the clipboard before activation changes the source app.
                model.poll()
                openPanel()
            }
            model.openImageFromShortcut()
        case .screenshot, .screenText:
            guard model.ready else { show(.welcome); return }
            captureRegion(copyText:action == .screenText)
        }
    }
    private func captureRegion(copyText: Bool) {
        guard model.auth == nil, model.page != .edit else { return }
        textScan?.cancel()
        notice?.orderOut(nil)
        let request = RegionCapture()
        capture = request
        let wasVisible = panel.isVisible
        if wasVisible {
            model.lock()
            panel.orderOut(nil)
        }
        do {
            try request.start { [weak self,weak request] result in
                guard let self, let request, self.capture === request else { return }
                self.capture = nil
                switch result {
                case .success(let region?) where copyText:
                    if wasVisible { self.activatePanel() }
                    self.copyScreenText(region.png)
                case .success(let region?):
                    self.model.show(.history)
                    self.presentPanel(screenshot:region)
                case .success(nil):
                    if wasVisible { self.activatePanel() }
                case .failure:
                    self.openPanel()
                    self.model.tell("Ekran görüntüsü okunamadı.")
                }
            }
        } catch {
            capture = nil
            openPanel()
            model.tell("Ekran görüntüsü alınamadı.")
        }
    }
    private func copyScreenText(_ png: Data) {
        textScan = Task {
            do {
                let copied = try await model.copyScreenText(png)
                showNotice(copied ? "Metin kopyalandı" : "Seçilen alanda metin bulunamadı")
            } catch {
                guard !Task.isCancelled else { return }
                showNotice((error as? Problem)?.localizedDescription ?? "Metin okunamadı")
            }
        }
    }
    private func showNotice(_ message: String) {
        if panel.isVisible { model.tell(message); return }
        guard let screen = NSScreen.screens.first(where:{ $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main else { return }
        let label = NSHostingView(rootView:Text(message).font(.headline).padding()
            .background(.regularMaterial,in:RoundedRectangle(cornerRadius:12)))
        let frame = screen.visibleFrame
        let size = label.fittingSize
        let rect = NSRect(x:frame.midX-size.width/2,y:frame.minY+48,width:size.width,height:size.height)
        let banner = NSPanel(contentRect:rect,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        banner.isOpaque = false
        banner.backgroundColor = .clear
        banner.ignoresMouseEvents = true
        banner.hidesOnDeactivate = false
        banner.level = .floating
        banner.collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        banner.contentView = label
        notice = banner
        banner.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline:.now()+1.5) { [weak banner] in banner?.orderOut(nil) }
    }
    func show(_ page: Model.Page) {
        guard capture == nil else { return }
        model.show(model.ready ? page : .welcome)
        presentPanel()
    }
    private func presentPanel(screenshot: CapturedRegion? = nil) {
        model.checkPasteAccess()
        target = nil
        if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            target = app
        }
        let anchor = screenshot.map { CGPoint(x:$0.bounds.midX,y:$0.bounds.midY) } ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(anchor) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x:frame.midX-panel.frame.width/2,y:frame.midY-panel.frame.height/2))
            if let screenshot { model.openScreenshot(screenshot,visibleFrame:frame) }
        }
        activatePanel()
    }
    private func activatePanel() {
        NSApp.activate(ignoringOtherApps:true)
        panel.makeKeyAndOrderFront(nil)
    }
    func close() {
        model.dismiss()
        panel.orderOut(nil)
        if NSApp.isActive { NSApp.hide(nil) }
    }
    func windowDidResignKey(_ notification: Notification) {
        guard capture == nil, panel.attachedSheet == nil, model.auth == nil, panel.isVisible else { return }
        model.dismiss()
        panel.orderOut(nil)
    }
    func applicationDidResignActive(_ notification: Notification) {
        if model.auth == nil { model.lock() }
    }
    func applicationWillTerminate(_ notification: Notification) {
        textScan?.cancel()
        notice?.orderOut(nil)
        capture?.cancel()
        model?.board.expire()
        model?.lock()
    }
    private func requestPasteAccess() {
        guard !promptedForPaste else { return }
        promptedForPaste = true
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary)
    }
    func paste() {
        let change = model.board.board.changeCount
        let destination = panel.isKeyWindow ? target : nil
        close()
        model.checkPasteAccess()
        guard model.pasteAllowed else {
            fallback()
            requestPasteAccess()
            return
        }
        guard let target = destination, !target.isTerminated else {
            fallback()
            return
        }
        if !target.isActive { _ = target.activate(options:[]) }
        let session = model.focusID
        Task {
            // Activation is asynchronous. Wait for focus to settle, but never follow
            // a switch to a different app or paste a newer clipboard value.
            var focused = false
            for _ in 0..<16 {
                try? await Task.sleep(for:.milliseconds(40))
                guard model.focusID == session, !panel.isVisible, !target.isTerminated,
                      model.board.board.changeCount == change else { return }
                let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
                if front == target.processIdentifier && target.isActive {
                    if focused {
                        sendPaste(to:target)
                        return
                    }
                    focused = true
                } else if focused || (front != nil && front != getpid() && front != target.processIdentifier) {
                    break
                }
            }
            fallback()
        }
    }
    private func sendPaste(to target: NSRunningApplication) {
        guard let down = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_ANSI_V),keyDown:true),
              let up = CGEvent(keyboardEventSource:nil,virtualKey:CGKeyCode(kVK_ANSI_V),keyDown:false) else {
            fallback()
            return
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.postToPid(target.processIdentifier)
        up.postToPid(target.processIdentifier)
    }
    private func fallback() {
        status.button?.toolTip = "Kopyalandı · hedefte ⌘V kullan"
        status.button?.image = NSImage(systemSymbolName:"doc.on.doc",accessibilityDescription:"⌘V kullan")
        DispatchQueue.main.asyncAfter(deadline:.now()+3) { [weak self] in
            self?.status.button?.image = NSImage(systemSymbolName:"list.clipboard",accessibilityDescription:"Pano")
            self?.status.button?.toolTip = nil
        }
    }
    func key(_ event: NSEvent) -> NSEvent? {
        guard panel.isKeyWindow, panel.attachedSheet == nil else { return event }
        model.activity()
        guard event.type == .keyDown else { return event }
        if model.imageEditing { return model.handleImageShortcut(event) ? nil : event }
        if model.imageExpanded {
            if event.keyCode == 53 {
                model.setImageExpanded(false)
                return nil
            }
            if event.modifierFlags.contains(.command) {
                switch event.charactersIgnoringModifiers {
                case "c":
                    if let id = model.selected { model.copyPreviewText(id) }
                    return nil
                case "+", "=": model.zoomImage(to:model.imageZoom * 1.25); return nil
                case "-", "_": model.zoomImage(to:model.imageZoom / 1.25); return nil
                case "0": model.zoomImage(to:1); return nil
                default: break
                }
            }
            if [125,126].contains(event.keyCode) { return event }
        }
        if event.keyCode == 53 {
            switch model.page {
            case .edit: model.show(.vault)
            case .preferences,.vault: model.show(.history)
            default: close()
            }
            return nil
        }
        guard model.page == .history || model.page == .vault else { return event }
        if event.modifierFlags.intersection([.command,.control,.option,.shift]) == .command,
           event.charactersIgnoringModifiers?.lowercased() == "o", let url = model.current?.browserURL {
            if !event.isARepeat { model.openLink(url) }
            return nil
        }
        switch event.keyCode {
        case 125,126:
            if event.modifierFlags.contains(.shift), panel.firstResponder is PreviewTextView { return event }
            model.step(event.keyCode == 125 ? 1 : -1)
        case 36,76:
            guard !event.isARepeat else { return nil }
            if model.page == .history { model.pasteHistory(model.selected) }
            else if model.vault == nil { model.unlock() }
            else { model.perform(model.selected) }
        case 8 where event.modifierFlags.contains(.command):
            if model.previewSelection.isEmpty, let field = panel.firstResponder as? NSTextView, field.isFieldEditor,
               field.selectedRange().length > 0 { return event }
            model.copyShortcut()
        case 43 where event.modifierFlags.contains(.command): model.show(.preferences)
        default: return event
        }
        return nil
    }
}

@main
struct PanoApp {
    @MainActor static func main() {
        let app = NSApplication.shared
        if CommandLine.arguments.contains("--enable-login-item") || CommandLine.arguments.contains("--check-login-item") {
            if CommandLine.arguments.contains("--enable-login-item") {
                do { try LoginItem.setEnabled(true) }
                catch { print("Registration failed: \(error)") }
            }
            print("LoginItem=\(LoginItem.description)")
            return
        }
        // A Launch Services probe must use the app's own identity. Do not start
        // clipboard capture, register shortcuts or open the user's database.
        if CommandLine.arguments.contains("--check-paste-access") {
            print("Accessibility=\(AXIsProcessTrusted()) PostEvent=\(CGPreflightPostEventAccess())")
            return
        }
        let delegate = Delegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
