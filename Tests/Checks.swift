import AppKit
import Carbon.HIToolbox
import CryptoKit
import SwiftUI
import VisionKit
import SQLite3

func check(_ condition: Bool, _ label: String) {
    guard condition else { fatalError("FAILED: " + label) }
    print("OK " + label)
}

@main
struct Checks {
    @MainActor static func click(_ point: NSPoint, in window: NSWindow) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],
                                           timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                                           context:nil,eventNumber:1,clickCount:1,pressure:1)!
            NSApp.sendEvent(event)
        }
    }
    @MainActor static func findView<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let match = view as? T { return match }
        for child in view.subviews {
            if let match = findView(type,in:child) { return match }
        }
        return nil
    }
    @MainActor static func screenshot(_ lines: [String]) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1250,pixelsHigh:500,
                                    bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,
                                    colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        NSColor.white.setFill()
        NSRect(x:0,y:0,width:1250,height:500).fill()
        for (i,line) in lines.enumerated() {
            (line as NSString).draw(at:NSPoint(x:64,y:340-i*120),withAttributes:[
                .font:NSFont.systemFont(ofSize:64,weight:.medium),.foregroundColor:NSColor.black
            ])
        }
        return rep.representation(using:.png,properties:[:])!
    }
    @MainActor static func waitForScans(_ model: Model) async throws {
        for _ in 0..<300 {
            if !model.hasPendingScans { return }
            try await Task.sleep(for:.milliseconds(100))
        }
        fatalError("OCR timed out")
    }
    @MainActor static func checkSpreadsheet(at directory: URL, board: Board) throws {
        let cells = "1\t4\r\n2\t5\r\n2\t7\r\n3\t6"
        var sample = Clip(source:"Microsoft Excel")
        sample.text = cells
        sample.png = screenshot(["1     4","2     5","2     7","3     6"])
        sample.html = Data("<table><tr><td>1</td><td>4</td></tr></table>".utf8)
        sample.rtf = Data("{\\rtf1 1\\tab 4}".utf8)
        let pb = board.board
        let receiver = Board(pb)
        try board.put(sample)
        guard let clip = receiver.take(source:sample.source,excluded:false) else { fatalError("Excel clipboard capture") }
        let history = try History(at:directory)
        try history.insert(clip)
        let row = try history.rows()[0]
        check(row.recognizedText == cells && row.kind == .image,"use exact Excel cells with image preview")
        try history.saveRecognizedText("INNG",for:row)
        var db: OpaquePointer?
        guard sqlite3_open(directory.appendingPathComponent("history.sqlite").path,&db) == SQLITE_OK,
              sqlite3_exec(db,"PRAGMA user_version = 0",nil,nil,nil) == SQLITE_OK else { fatalError("legacy history fixture") }
        sqlite3_close(db)
        let model = try Model(directory:directory,board:board)
        model.show(.history)
        check(!model.hasPendingScans && model.rows.first?.recognizedText == cells,"restore original Excel cells over stale OCR")
        check(model.rows.first?.matches("INNG") == false && model.rows.first?.matches("2\t7") == true,"search restored spreadsheet text")
        check(try history.clip(clip.id).fingerprint == clip.fingerprint,"migration preserves original formats")
        let panel = FloatingPanel(contentRect:NSRect(x:0,y:0,width:706,height:476),styleMask:.borderless,backing:.buffered,defer:false)
        panel.install(model)
        panel.layoutIfNeeded()
        guard let host = panel.contentView, let view = findView(PreviewTextView.self,in:host) else { fatalError("Excel transcript") }
        check(view.string == cells,"Excel opens with original text")
        if CommandLine.arguments.contains("--preview"), let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
            host.cacheDisplay(in:host.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/excel.png"))
        }
        model.copyPreviewText(clip.id)
        check(pb.string(forType:.string) == cells && pb.data(forType:.png) == nil,"copy cells with tabs and line endings")
        view.setSelectedRange((cells as NSString).range(of:"2\t7"))
        model.copyShortcut()
        check(pb.string(forType:.string) == "2\t7","copy selected Excel row")
        var requests = 0
        model.onPaste = { requests += 1 }
        model.pasteHistory(model.selected)
        check(requests == 1 && pb.string(forType:.string) == "2\t7" && pb.data(forType:.png) == nil && pb.data(forType:.html) == nil,"Enter pastes only selected cells")
        model.perform(clip.id)
        check(pb.data(forType:.png) == sample.png && pb.data(forType:.html) == sample.html && pb.string(forType:.string) == cells,"restore Excel formats on row copy")
        try history.saveRecognizedText("INNG",for:row)
        guard let duplicate = receiver.take(source:sample.source,excluded:false) else { fatalError("Excel recapture") }
        try history.insert(duplicate)
        let latest = try history.rows()
        check(latest.count == 1 && latest[0].id == duplicate.id && latest[0].recognizedText == cells,"duplicate OCR cache never overrides cells")
        sample.text = "00013"
        check(Row(sample).recognizedText == "00013","preserve single-cell leading zeros")
        sample.text = "\tİzmir\t\n0\t\t"
        check(Row(sample).recognizedText == sample.text,"preserve empty cells")
        sample.text = nil
        check(Row(sample).recognizedText == nil,"image-only Excel clips still use OCR")
    }
    @MainActor static func checkLinks(at directory: URL, board: Board) async throws {
        var sample = Clip(source:"Notlar")
        for text in ["not https://example.com","file:///tmp/test","mailto:test@example.com",
                     "javascript:alert(1)","https://name@example.org","https:///path","https://a.test\nhttps://b.test"] {
            sample.text = text
            check(sample.browserURL == nil,"ignore unsupported or ambiguous link")
        }
        sample.text = "  http://example.com/path?q=1#part\n"
        check(sample.browserURL?.absoluteString == "http://example.com/path?q=1#part","plain web address keeps query and fragment")
        var link = Clip(source:"Safari")
        link.url = "https://github.com/SametDemir686/clipboard"
        check(link.size == ByteCountFormatter.string(fromByteCount:Int64(link.url!.utf8.count),countStyle:.file),"URL-only clip displays address size")
        let m = try Model(directory:directory,board:board)
        var note = Clip(source:"Notlar",date:link.date.addingTimeInterval(-180))
        note.text = "Toplantı notları"
        var richLink = Clip(source:"Mail",date:link.date.addingTimeInterval(-90))
        richLink.text = "Swift belgeleri"
        richLink.url = "https://www.swift.org/documentation/"
        richLink.html = Data("<b>Swift belgeleri</b>".utf8)
        try m.history.insert(note)
        try m.history.insert(richLink)
        try m.history.insert(link)
        try m.reload()
        m.show(.history)
        m.selected = link.id
        check(m.linkDestination(for:Row(note)) == nil && m.linkDestination(for:Row(richLink))?.absoluteString == richLink.url,"row icon follows actual web address")
        let change = board.board.changeCount
        var opened: [URL] = []
        var closed = 0
        m.openURL = { opened.append($0); return true }
        m.onClose = { closed += 1 }
        let panel = FloatingPanel(contentRect:NSRect(x:0,y:0,width:706,height:476),styleMask:.borderless,backing:.buffered,defer:false)
        panel.install(m)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        defer { panel.orderOut(nil) }
        let host = panel.contentView!
        try await Task.sleep(for:.milliseconds(150))
        host.layoutSubtreeIfNeeded()
        check(opened.isEmpty,"no automatic browser launch")
        if CommandLine.arguments.contains("--preview"), let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
            host.cacheDisplay(in:host.bounds,to:rep)
            try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/link.png"))
        }
        m.selectPreviewText("clipboard",for:link.id)
        click(NSPoint(x:630,y:380),in:panel)
        try await Task.sleep(for:.milliseconds(100))
        check(opened.count == 1 && opened.first?.absoluteString == link.url && closed == 1,"browser button opens complete address once and requests close")
        check(board.board.changeCount == change,"open link preserves clipboard")
        let unselected = m.rows[1]
        guard let destination = m.linkDestination(for:unselected) else { fatalError("Missing second test link") }
        click(NSPoint(x:303,y:305),in:panel)
        try await Task.sleep(for:.milliseconds(100))
        check(opened.count == 2 && opened.last == destination && closed == 2,"row icon opens its own unselected URL")
        check(m.selected == link.id && board.board.changeCount == change,"row open preserves selection and clipboard")
        click(NSPoint(x:337,y:305),in:panel)
        try await Task.sleep(for:.milliseconds(100))
        check(opened.count == 2 && m.copied == unselected.id,"adjacent copy button still copies without opening")
        m.openURL = { _ in false }
        m.openLink(destination)
        check(closed == 2 && m.message == "Bağlantı açılamadı","failed launch keeps panel open")
        m.openURL = { _ in fatalError("vault must not launch links") }
        m.show(.vault)
        m.openLink(destination)
    }
    @MainActor static func checkPreviewSelection(at directory: URL, board: Board) async throws {
        let model = try Model(directory:directory,board:board)
        let pb = board.board
        var plain = Clip(source:"Notlar")
        plain.text = "Toplantı notları\nSalı günü saat 14.30’da Kadıköy’de buluşalım.\nGündem ve katılımcılar ekte."
        var link = Clip(source:"Safari")
        link.url = "https://example.com/docs?tab=clipboard"
        var rich = Clip(source:"TextEdit")
        rich.text = "Başlık 📋\nİkinci satır"
        rich.rtf = try NSAttributedString(string:rich.text!).data(from:NSRange(location:0,length:rich.text!.utf16.count),documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf])
        var long = Clip(source:"Notlar")
        long.text = String(repeating:"Uzun metin\n",count:1700) + "son bölüm"
        for clip in [plain,link,rich,long] { try model.history.insert(clip) }
        try model.reload()
        model.show(.history)
        let panel = FloatingPanel(contentRect:NSRect(x:0,y:0,width:706,height:476),styleMask:.borderless,backing:.buffered,defer:false)
        panel.isMovableByWindowBackground = true
        panel.install(model)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        defer { panel.orderOut(nil) }
        let host = panel.contentView!
        var requests = 0
        model.onPaste = { requests += 1 }
        for (clip,part) in [(plain,"14.30’da Kadıköy’de"),(link,"docs?tab"),(rich,"📋\nİkinci"),(long,"son bölüm")] {
            model.selected = clip.id
            try await Task.sleep(for:.milliseconds(80))
            host.layoutSubtreeIfNeeded()
            guard let view = findView(PreviewTextView.self,in:host) else { fatalError("Missing text preview") }
            check(model.previewSelection.isEmpty && !view.isEditable && view.isSelectable,"fresh read-only preview " + clip.kind.rawValue)
            let range = (view.string as NSString).range(of:part)
            check(range.location != NSNotFound,"preview contains requested portion")
            panel.makeFirstResponder(view)
            view.setSelectedRange(range)
            view.scrollRangeToVisible(range)
            try await Task.sleep(for:.milliseconds(80))
            host.layoutSubtreeIfNeeded()
            check(model.previewSelection == part && view.selectedRange() == range,"selection survives panel refresh")
            if clip.id == long.id { check(view.visibleRect.minY > 0,"scroll beyond old preview limit") }
            if CommandLine.arguments.contains("--preview"), clip.id == plain.id,
               let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
                host.cacheDisplay(in:host.bounds,to:rep)
                try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/partial.png"))
            }
            click(NSPoint(x:625,y:168),in:panel)
            try await Task.sleep(for:.milliseconds(80))
            check(pb.string(forType:.string) == part && model.previewSelection == part,"selection button copies highlighted portion")
            model.copyShortcut()
            check(pb.string(forType:.string) == part && pb.data(forType:.rtf) == nil && pb.string(forType:.URL) == nil,"copy only selected plain text")
            check(board.take(source:"Test",excluded:false) == nil,"do not capture preview copies")
            model.perform(clip.id)
            check(pb.string(forType:.string) == (clip.text ?? clip.url) && pb.data(forType:.rtf) == clip.rtf && pb.string(forType:.URL) == clip.url,"row copy preserves full record")
            let before = requests
            model.pasteHistory(model.selected)
            check(requests == before + 1 && pb.string(forType:.string) == part && pb.data(forType:.rtf) == nil && pb.string(forType:.URL) == nil,"Enter pastes only the highlighted text once")
            check(board.take(source:"Test",excluded:false) == nil,"partial paste does not add another record")
            model.pasteHistory(clip.id,wholeRecord:true)
            check(requests == before + 2 && pb.string(forType:.string) == (clip.text ?? clip.url) && pb.data(forType:.rtf) == clip.rtf,"double-click pastes full record despite selection")
            view.copy(nil)
            check(pb.string(forType:.string) == part,"native preview copy")
            view.setSelectedRange(NSRange(location:0,length:0))
            model.copyShortcut()
            check(pb.string(forType:.string) == (clip.text ?? clip.url),"no selection restores original copy")
            view.setSelectedRange(range)
        }
        let before = requests
        model.onPaste = { [weak model, weak panel] in
            requests += 1
            model?.dismiss()
            panel?.orderOut(nil)
        }
        try await Task.sleep(for:.milliseconds(100))
        host.layoutSubtreeIfNeeded()
        click(NSPoint(x:675,y:24),in:panel)
        try await Task.sleep(for:.milliseconds(100))
        check(requests == before + 1 && !panel.isVisible && pb.string(forType:.string) == "son bölüm","footer pastes selection then dismisses panel")
        check(model.previewSelection.isEmpty,"dismissal clears preview selection")
    }
    @MainActor static func checkVaultShortcut(at directory: URL, board: Board) throws {
        var event: EventRef?
        guard CreateEvent(nil,OSType(kEventClassKeyboard),UInt32(kEventHotKeyPressed),0,0,&event) == noErr,
              let event else { fatalError("Cannot create shortcut event") }
        defer { ReleaseEvent(event) }
        func route(_ hotKey: EventHotKeyID) -> PanelShortcut? {
            var id = hotKey
            guard SetEventParameter(event,EventParamName(kEventParamDirectObject),EventParamType(typeEventHotKeyID),
                                    MemoryLayout<EventHotKeyID>.size,&id) == noErr else { fatalError("Cannot set shortcut ID") }
            return PanelShortcut.action(for:event)
        }
        check(route(PanelShortcut.history.hotKeyID) == .history && route(PanelShortcut.vault.hotKeyID) == .vault &&
              route(PanelShortcut.imageEditor.hotKeyID) == .imageEditor &&
              route(PanelShortcut.screenshot.hotKeyID) == .screenshot &&
              route(PanelShortcut.screenText.hotKeyID) == .screenText &&
              route(EventHotKeyID(signature:0,id:2)) == nil,"route panel, vault, image editor and screenshot hotkeys independently")
        let text = PanelShortcut.screenText
        check(text.keyCode == UInt32(kVK_ANSI_T) && text.options[text.defaultChoice].modifiers == optionKey | shiftKey &&
              text.canDisable && text.preference != PanelShortcut.screenshot.preference,"independent Option Shift T shortcut")
        let capture = PanelShortcut.screenshot
        check(capture.keyCode == UInt32(kVK_ANSI_G) && capture.options[capture.defaultChoice].modifiers == optionKey | shiftKey &&
              capture.preference != PanelShortcut.imageEditor.preference &&
              !PanelShortcut.imageEditor.options.contains { $0.modifiers == optionKey | shiftKey },
              "Option Shift G is independent of existing image shortcuts")

        let model = try Model(directory:directory,board:board)
        model.show(.history)
        var presentations = 0
        model.openVaultFromShortcut {
            check(model.page == .vault && model.auth == nil,"present the locked vault before authentication")
            presentations += 1
        }
        let request = model.auth
        model.openVaultFromShortcut { presentations += 1 }
        check(request != nil && model.auth === request && presentations == 1,"vault shortcut starts one authentication without another click")
        // Cancel synchronously, before the queued task can bring up real system UI.
        model.dismiss()
        check(model.auth == nil && model.vault == nil,"dismissal cancels the pending shortcut request")
        model.show(.edit)
        model.draft.title = "Draft"
        model.openVaultFromShortcut { presentations += 1 }
        check(model.page == .edit && model.draft.title == "Draft" && presentations == 1,"vault shortcut preserves a draft")
    }
    @MainActor static func checkImageShortcuts(at directory: URL, board: Board) async throws {
        var clip = Clip(source:"Older",date:Date(timeIntervalSince1970:1))
        clip.png = screenshot([])
        let history = try History(at:directory)
        var text = Clip(source:"Test")
        text.text = "Newest text"
        try history.insert(text)
        let model = try Model(directory:directory,board:board)
        model.show(.history)
        model.openImageFromShortcut()
        check(!model.imageExpanded && !model.message.isEmpty,"report missing image without expanding the panel")
        var recent = Clip(source:"Recent",date:Date(timeIntervalSince1970:2))
        recent.png = screenshot(["Recent"])
        for image in [clip,recent] {
            try history.insert(image)
            try history.saveRecognizedText("",for:Row(image))
        }
        try model.reload()
        model.openImageFromShortcut()
        check(model.imageEditing && model.selected == recent.id,"skip newer text to edit the latest image")
        model.setImageExpanded(false)
        model.query = "Older"
        model.selectPreviewText("Selection",for:clip.id)
        let panel = FloatingPanel(contentRect:NSRect(x:0,y:0,width:706,height:476),styleMask:.borderless,backing:.buffered,defer:false)
        panel.install(model)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        model.onClose = { [weak model,weak panel] in model?.dismiss(); panel?.orderOut(nil) }
        func shortcut(_ key: String, shift: Bool = false) -> Bool {
            let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:shift ? [.command,.shift] : .command,
                                        timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber,
                                        context:nil,characters:key,charactersIgnoringModifiers:key,isARepeat:false,keyCode:key == "c" ? 8 : 6)!
            return model.handleImageShortcut(event)
        }
        model.openImageFromShortcut()
        check(model.imageEditing && model.selected == clip.id && model.query == "Older" && model.previewSelection.isEmpty,
              "edit the selected image directly and preserve its filter")
        try await Task.sleep(for:.milliseconds(150))
        panel.layoutIfNeeded()
        guard let surface = findView(ImageDrawingSurface.DrawingView.self,in:panel.contentView!) else { fatalError("Missing drawing surface") }
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x:x * surface.bounds.width,y:y * surface.bounds.height) }
        for x: CGFloat in [0.2,0.6] {
            for (type,position) in [(NSEvent.EventType.leftMouseDown,point(x,0.2)),(.leftMouseUp,point(x+0.2,0.8))] {
                let event = NSEvent.mouseEvent(with:type,location:surface.convert(position,to:nil),modifierFlags:[],
                                                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber,
                                                context:nil,eventNumber:1,clickCount:1,pressure:1)!
                if type == .leftMouseDown { surface.mouseDown(with:event) } else { surface.mouseUp(with:event) }
            }
        }
        check(shortcut("z") && shortcut("z") && shortcut("Z",shift:true),"undo twice and redo once in drawing mode")
        model.setImageEditing(false)
        try await Task.sleep(for:.milliseconds(100))
        check(!shortcut("c") && panel.isVisible,"text mode leaves copy to text selection")
        model.openImageFromShortcut()
        model.openImageFromShortcut()
        try await Task.sleep(for:.milliseconds(100))
        check(shortcut("c") && !panel.isVisible && !model.imageExpanded,"image copy closes the whole panel")
        guard let png = board.board.data(forType:.png), let rep = NSBitmapImageRep(data:png) else { fatalError("Missing edited PNG") }
        let first = rep.colorAt(x:250,y:250)!.usingColorSpace(.sRGB)!
        let second = rep.colorAt(x:750,y:250)!.usingColorSpace(.sRGB)!
        check(first.redComponent > 0.8 && first.greenComponent < 0.5 && second.greenComponent > 0.9,"copy contains only the restored rectangle")
        let savedID = model.rows[0].id
        check(try model.rows.count == 4 && history.clip(savedID).png == png && history.clip(clip.id).png == clip.png,
              "Command C saves the edited PNG at the top and preserves the original")
        check(board.take(source:"Test",excluded:false) == nil,"polling cannot record a second copy of the edited image")

        model.show(.history)
        panel.orderFrontRegardless()
        model.openImageFromShortcut()
        try await Task.sleep(for:.milliseconds(150))
        panel.layoutIfNeeded()
        let previous = board.board.changeCount
        click(NSPoint(x:panel.frame.width - 80,y:31),in:panel)
        try await Task.sleep(for:.milliseconds(100))
        check(board.board.changeCount != previous && board.board.data(forType:.png) != nil &&
              !panel.isVisible && !model.imageExpanded,"image copy button writes a PNG and closes the whole panel")
        check(try model.rows.count == 4 && model.rows[0].id != savedID && history.clip(model.rows[0].id).png == png &&
              board.board.data(forType:.png) == png,"copy button refreshes the same image without duplicate history entries")
        try await waitForScans(model)
    }
    static func checkCaptureLayout() {
        let visible = CGRect(x:-1920,y:60,width:1920,height:1050)
        let selection = CGRect(x:-1640,y:320,width:800,height:400)
        for dx: CGFloat in [-1,1] {
            for dy: CGFloat in [-1,1] {
                let start = CGPoint(x:selection.midX - dx*385,y:selection.midY - dy*190)
                let end = CGPoint(x:selection.midX + dx*400,y:selection.midY + dy*200)
                check(CapturedRegion.bounds(pixels:CGSize(width:1600,height:800),scale:2,start:start,end:end) == selection,
                      "recover Retina selection in any drag direction")
            }
        }
        let layout = CaptureLayout(selection:selection,visible:visible)
        check(layout.imageSize == selection.size && layout.frame.minX + CaptureLayout.padding == selection.minX &&
              layout.frame.maxY - CaptureLayout.top == selection.maxY,"keep source location on a secondary display")
        let tiny = CGRect(x:-1890,y:400,width:100,height:40)
        let small = CaptureLayout(selection:tiny,visible:visible)
        check(small.frame.width == 706 && small.imageSize == tiny.size && visible.contains(small.frame) &&
              small.frame.minX + CaptureLayout.padding + small.imageCenter.x == tiny.midX,
              "shift toolbar onscreen without moving or enlarging a small selection")
        let huge = CaptureLayout(selection:visible,visible:visible)
        check(visible.contains(huge.frame) && huge.frame.width <= visible.width * 0.9 &&
              huge.frame.height <= visible.height * 0.9 &&
              abs(huge.imageSize.width/huge.imageSize.height - visible.width/visible.height) < 0.001,
              "fit a large capture within 90 percent without distortion")
        for x in [visible.minX,visible.maxX-280] {
            for y in [visible.minY,visible.maxY-130] {
                let corner = CaptureLayout(selection:CGRect(x:x,y:y,width:280,height:130),visible:visible)
                check(visible.contains(corner.frame),"keep capture editor inside visible corners")
            }
        }
    }
    @MainActor static func checkRegionCapture(at directory: URL, board: Board) async throws {
        checkCaptureLayout()
        let model = try Model(directory:directory,board:board)
        model.show(.history)
        model.paused = true
        let panel = FloatingPanel(contentRect:NSRect(x:0,y:0,width:706,height:476),styleMask:.borderless,backing:.buffered,defer:false)
        panel.install(model)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        defer { panel.orderOut(nil) }
        let file = directory.appendingPathComponent("selection.png")
        let change = board.board.changeCount
        check(try RegionCapture.readSelection(at:file,status:1) == nil,"Esc cancels capture without a fallback image")
        try Data("broken".utf8).write(to:file)
        do {
            _ = try RegionCapture.readSelection(at:file,status:0)
            fatalError("accepted invalid screenshot")
        } catch is Problem { print("OK reject unreadable capture") }
        let png = screenshot(["Capture"])
        try png.write(to:file)
        guard let data = try RegionCapture.readSelection(at:file,status:0) else { fatalError("Missing selection") }
        let compact = panel.frame
        let visible = NSScreen.main!.visibleFrame
        let selection = CGRect(x:floor(visible.midX-340),y:floor(visible.midY-160),width:625,height:250)
        let region = CapturedRegion(png:data.png,bounds:selection)
        check(data.pixels == CGSize(width:1250,height:500),"read native capture pixel size")
        model.openScreenshot(region,visibleFrame:visible)
        let id = model.selected!
        try await Task.sleep(for:.milliseconds(200))
        panel.layoutIfNeeded()
        check(model.imageEditing && model.current?.png == png && model.rows.isEmpty &&
              findView(ImageDrawingSurface.DrawingView.self,in:panel.contentView!) != nil,
              "edit captured pixels with empty history and recording paused")
        let surface = findView(ImageDrawingSurface.DrawingView.self,in:panel.contentView!)!
        let actual = panel.convertToScreen(surface.convert(surface.bounds,to:nil))
        let layout = CaptureLayout(selection:selection,visible:visible)
        check(panel.frame == layout.frame && abs(actual.midX - (panel.frame.minX + CaptureLayout.padding + layout.imageCenter.x)) < 1 &&
              abs(actual.midY - (panel.frame.maxY - CaptureLayout.top - layout.imageCenter.y)) < 1 &&
              abs(actual.width - layout.imageSize.width) < 1 && abs(actual.height - layout.imageSize.height) < 1,
              "drawing surface aligns with selection in screen coordinates")
        var other = Clip(source:"Test")
        other.text = "Unrelated"
        try model.history.insert(other)
        try model.reload()
        try await waitForScans(model)
        check(model.selected == id && model.imageEditing && model.previewRow(id)?.recognizedText?.contains("Capture") == true,
              "history refresh and local text recognition preserve capture")
        check(try model.history.rows().map(\.id) == [other.id] && board.board.changeCount == change,
              "capture leaves the pasteboard and persistent history alone")
        model.setImageExpanded(false)
        check(model.current?.id == other.id && model.previewRow(id) == nil,"back discards the temporary capture")
        check(panel.frame == compact,"restore original clipboard panel after capture")
        model.openScreenshot(region,visibleFrame:visible)
        try await Task.sleep(for:.milliseconds(150))
        panel.layoutIfNeeded()
        model.onClose = { [weak model] in model?.dismiss() }
        let enter = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:[],timestamp:ProcessInfo.processInfo.systemUptime,
                                     windowNumber:panel.windowNumber,context:nil,characters:"\r",charactersIgnoringModifiers:"\r",
                                     isARepeat:false,keyCode:36)!
        check(panel.performKeyEquivalent(with:enter),"Enter triggers the image copy button")
        try await Task.sleep(for:.milliseconds(150))
        check(!model.imageExpanded && board.board.changeCount != change &&
              board.board.data(forType:.png).flatMap { NSBitmapImageRep(data:$0) }?.pixelsWide == 1250,
              "copy the capture at its original resolution and dismiss")
        let persisted = try History(at:directory)
        check(try persisted.rows().count == 2 && model.rows.first?.kind == .image &&
              persisted.clip(model.rows[0].id).png == png && board.board.data(forType:.png) == png,
              "Enter saves the same capture to persistent history while background recording is paused")
        try await waitForScans(model)
        let copied = try await model.copyScreenText(png)
        check(copied && board.board.string(forType:.string)?.contains("Capture") == true &&
              board.board.data(forType:.png) == nil && !model.imageExpanded &&
              board.take(source:"Test",excluded:false) == nil,"copy only screen text without opening editor or recording")
        let beforeBlank = board.board.changeCount
        let blank = try await model.copyScreenText(screenshot([]))
        check(!blank && board.board.changeCount == beforeBlank,"blank selection preserves clipboard")
    }
    @MainActor static func main() async throws {
        var checks = 0
        try await Model.waitForVaultFocus(isCurrent:{ true }, focused:{
            checks += 1
            return checks == 1 || checks >= 4
        }, restore:{})
        check(checks == 5,"wait for focus to settle after authentication")
        var activated = false
        try await Model.waitForVaultFocus(isCurrent:{ true }, focused:{ activated }, restore:{ activated = true })
        check(activated,"reactivate inactive accessory panel after authentication")
        do {
            try await Model.waitForVaultFocus(isCurrent:{ false }, focused:{ true }, restore:{ fatalError("restored cancelled panel") })
            fatalError("dismissed vault accepted")
        } catch is CancellationError { print("OK dismissing cancels pending unlock") }
        do {
            try await Model.waitForVaultFocus(isCurrent:{ true }, focused:{ false }, restore:{})
            fatalError("unfocused vault accepted")
        } catch is Problem { print("OK background vault remains locked") }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:base) }
        let dir = base.appendingPathComponent("a")
        let h = try History(at:dir)
        func text(_ value: String) -> Clip {
            var c = Clip(source:"Test")
            c.text = value
            return c
        }
        for i in 0...100 { try h.insert(text("example \(i)")) }
        try h.insert(text("example 46"))
        let rows = try History(at:dir).rows()
        check(rows.count == 100 && rows.first?.title == "example 46" && !rows.contains { $0.title == "example 0" },"100 entries, deduplication, persistence")
        try h.clear()
        check(try h.rows().isEmpty,"clear")

        let sync = base.appendingPathComponent("Drive")
        try FileManager.default.createDirectory(at:sync,withIntermediateDirectories:true)
        let key = SymmetricKey(size:.bits256)
        var d1 = try Drive(folder:sync,key:key,create:true)
        var d2 = try Drive(folder:sync,key:key,create:false)
        do { _ = try Drive(folder:sync,key:SymmetricKey(size:.bits256),create:false); fatalError("incorrect key accepted") }
        catch { print("OK wrong key rejected") }
        let other = try History(at:base.appendingPathComponent("b"))
        let test = text("private-sample-string-54321")
        var local = Clip(source:"Finder")
        let sampleFile = base.appendingPathComponent("test.pdf")
        try Data([1,2]).write(to:sampleFile)
        local.files = [sampleFile]
        let local2 = base.appendingPathComponent("second.png")
        try Data([3]).write(to:local2)
        local.files.append(local2)
        try h.insert(test)
        try h.insert(local)
        try d1.reconcile(h)
        try d2.reconcile(other)
        check(try other.rows().map(\.id) == [test.id],"Finder files stay local")
        let file = sync.appendingPathComponent(test.id.uuidString+".pano")
        let cipher = try Data(contentsOf:file)
        check(cipher.range(of:Data(test.text!.utf8)) == nil,"no visible payload")
        var corrupt = cipher
        corrupt[0] ^= 1
        do { let _: Clip = try Sealed.decode(corrupt,key:key,domain:file.lastPathComponent); fatalError("tampering accepted") }
        catch { print("OK tampered data rejected") }
        try other.remove(test.id)
        try h.insert(text("from A"))
        try other.insert(text("from B"))
        try d2.reconcile(other)
        try d1.reconcile(h)
        try d2.reconcile(other)
        check(try Set(other.rows().map(\.title)) == ["from A","from B"],"offline merge")
        try cipher.write(to:file)
        try d1.reconcile(h)
        check(try !h.rows().contains(where:{ $0.id == test.id }),"deletion wins over stale arrival")
        try h.clear()
        try d1.reconcile(h)
        try d2.reconcile(other)
        check(try other.rows().isEmpty && FileManager.default.fileExists(atPath:sampleFile.path),"clear sync without removing originals")
        for i in 0...100 { try h.insert(text("shared \(i)")) }
        try d1.reconcile(h)
        try d2.reconcile(other)
        try h.insert(local)
        try d1.reconcile(h)
        try d2.reconcile(other)
        check(try h.rows().count == 100 && other.rows().count == 100,"local eviction leaves shared history intact")
        try h.clear()
        try d1.reconcile(h)
        try d2.reconcile(other)
        check(try other.rows().isEmpty,"clear includes locally evicted shared entries")
        if CommandLine.arguments.contains("--storage-only") { return }

        _ = NSApplication.shared
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        // A failed write keeps the editor open, masking a missing pasteboard service.
        pb.clearContents()
        guard pb.setString("Pano",forType:.string), pb.string(forType:.string) == "Pano" else {
            throw Problem("Test panosuna erişilemiyor. make test komutunu pano erişimi olan bir macOS oturumunda çalıştır.")
        }
        pb.clearContents()
        let a = Board(pb), b = Board(pb)
        try checkVaultShortcut(at:base.appendingPathComponent("vault-shortcut"),board:a)
        try await checkImageShortcuts(at:base.appendingPathComponent("editor"),board:a)
        try await checkRegionCapture(at:base.appendingPathComponent("capture"),board:a)
        try checkSpreadsheet(at:base.appendingPathComponent("excel"),board:a)
        try await checkLinks(at:base.appendingPathComponent("links"),board:a)
        try await checkPreviewSelection(at:base.appendingPathComponent("preview"),board:a)
        var link = text("https://example.com")
        link.url = link.text
        var rich = text("notes")
        rich.rtf = Data("{\\rtf1 notes}".utf8)
        var image = Clip(source:"Test")
        image.png = Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")
        for clip in [test,local,rich,link,image] {
            try a.put(clip)
            check(a.take(source:"Test",excluded:false) == nil,"ignore own write")
            let read = b.take(source:"Test",excluded:false)
            check(read?.kind == clip.kind && read?.files == clip.files,"round trip "+clip.kind.rawValue)
        }
        try a.putSecret("test-only")
        check(b.take(source:"Test",excluded:false) == nil,"concealed ignored")
        a.expire()
        check(pb.string(forType:.string) == nil,"secret removed")
        try a.putSecret("test-only")
        try b.put(link)
        a.expire()
        check(pb.string(forType:.string) == link.text,"preserve newer clipboard")
        check(a.take(source:"Test",excluded:true) == nil && a.take(source:"Test",excluded:false) == nil,"excluded source")
        let model = try Model(directory:dir,board:a)
        for c in [local,rich,image,link,test] { try h.insert(c) }
        try model.reload()
        model.show(.history)
        model.query = "notes"
        check(model.filtered.count == 1,"search")
        model.query = ""
        let selection = model.selected
        var pasteRequests = 0
        model.onPaste = { pasteRequests += 1 }
        model.perform(link.id)
        check(pasteRequests == 0 && model.selected == selection && model.copied == link.id && pb.string(forType:.string) == link.text,"row copy independent of selection")
        model.pasteHistory(rich.id,wholeRecord:true)
        check(pasteRequests == 1 && model.selected == rich.id && pb.string(forType:.string) == rich.text,"double click uses the clicked row")
        model.selected = link.id
        model.pasteHistory(model.selected)
        check(pasteRequests == 2 && pb.string(forType:.string) == link.text,"Enter pastes selection once")
        model.query = "no matching records"
        model.pasteHistory(model.selected)
        model.show(.vault)
        model.pasteHistory(test.id)
        check(pasteRequests == 2 && pb.string(forType:.string) == link.text,"no paste for empty selection or vault")
        model.show(.history)
        try await waitForScans(model)
        let ocrDir = base.appendingPathComponent("ocr")
        let localHistory = try History(at:ocrDir)
        var legacy = Clip(source:"Ekran görüntüsü")
        legacy.png = screenshot(["İstanbul toplantısı","Çalışma günlüğü","NullPointerException"])
        try localHistory.insert(legacy)
        let images = try Model(directory:ocrDir,board:a)
        images.show(.history)
        images.query = "toplantı"
        try await waitForScans(images)
        let recognized = images.rows.first?.recognizedText ?? ""
        print("Synthetic OCR:",recognized)
        check(images.selected == legacy.id && images.filtered.count == 1,"backfill Turkish text during active search")
        check(images.filtered.first?.matchingLine("toplantı") == "İstanbul toplantısı","show matching line with context")
        images.query = "nullpointerexception"
        check(images.filtered.first?.id == legacy.id,"case insensitive English search")
        images.copyPreviewText(legacy.id)
        check(pb.string(forType:.string) == recognized && pb.data(forType:.png) == nil,"copy OCR only")
        check(a.take(source:"Test",excluded:false) == nil && images.rows.count == 1,"OCR copy does not duplicate history")
        let transcript = PreviewTextView(text:recognized,model:images,id:legacy.id)
        let excerpt = "toplantısı\nÇalışma"
        let range = (recognized as NSString).range(of:excerpt)
        check(range.location != NSNotFound && transcript.string == recognized,"selectable transcript contains OCR text")
        transcript.setSelectedRange(range)
        check(images.previewSelection == excerpt,"select across Turkish lines")
        images.copyShortcut()
        check(pb.string(forType:.string) == excerpt && pb.data(forType:.png) == nil,"shortcut copies only selected text")
        check(a.take(source:"Test",excluded:false) == nil,"selection copy does not duplicate history")
        images.perform(legacy.id)
        check(pb.data(forType:.png) == legacy.png && pb.string(forType:.string) == nil,"image action still copies original")
        transcript.copy(nil)
        check(pb.string(forType:.string) == excerpt,"native copy uses transcript selection")
        transcript.setSelectedRange((recognized as NSString).range(of:"Pointer"))
        images.copyPreviewText(legacy.id)
        check(pb.string(forType:.string) == "Pointer","copy part of a word from transcript")
        transcript.setSelectedRange(NSRange(location:0,length:0))
        images.copyPreviewText(legacy.id)
        check(pb.string(forType:.string) == recognized,"clearing selection restores full text copy")
        images.copyShortcut()
        check(pb.data(forType:.png) == legacy.png,"shortcut without selection copies original")
        if ImageAnalyzer.isSupported {
            let window = FloatingPanel(contentRect:NSRect(x:0,y:0,width:706,height:476),styleMask:.borderless,backing:.buffered,defer:false)
            window.isMovableByWindowBackground = true
            window.install(images)
            let host = window.contentView!
            window.layoutIfNeeded()
            guard let live = findView(LiveImageView.self,in:host) else { fatalError("Missing image preview") }
            let overlay = live.overlay
            for _ in 0..<100 {
                if !overlay.text.isEmpty { break }
                try await Task.sleep(for:.milliseconds(100))
            }
            guard let part = overlay.text.range(of:"toplantısı") else { fatalError("Live Text: " + overlay.text) }
            overlay.selectedRanges = [part]
            try await Task.sleep(for:.milliseconds(100))
            check(overlay.selectedText == "toplantısı" && images.previewSelection == "toplantısı","select one word on image")
            if CommandLine.arguments.contains("--preview"), let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
                host.cacheDisplay(in:host.bounds,to:rep)
                try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/selection.png"))
            }
            images.copyPreviewText(legacy.id)
            check(pb.string(forType:.string) == "toplantısı","button copies Live Text selection")
            let compact = window.frame
            images.setImageExpanded(true)
            try await Task.sleep(for:.milliseconds(150))
            host.layoutSubtreeIfNeeded()
            guard let scroll = findView(ImageScrollView.self,in:host) else { fatalError("Missing image scroll view") }
            check(window.frame.width > compact.width && scroll.frame.width > 650 && scroll.preview === live,"enlarge same preview")
            check(live.image?.representations.first?.pixelsWide == 1250,"large preview uses original pixels")
            check(images.previewSelection == "toplantısı","preserve selection while enlarging")
            images.zoomImage(to:2)
            try await Task.sleep(for:.milliseconds(150))
            host.layoutSubtreeIfNeeded()
            check(abs(scroll.magnification - 2) < 0.001 && abs(overlay.frame.width-live.bounds.width) < 1 && abs(overlay.frame.height-live.bounds.height) < 1,"magnify image and selection together")
            scroll.contentView.scroll(to:NSPoint(x:0,y:scroll.contentView.bounds.minY))
            check(abs(scroll.contentView.bounds.minX) < 1,"scroll to left edge")
            if CommandLine.arguments.contains("--preview"), let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
                host.cacheDisplay(in:host.bounds,to:rep)
                try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/zoom.png"))
            }
            guard let otherPart = overlay.text.range(of:"İstanbul") else { fatalError("Missing text") }
            overlay.selectedRanges = [otherPart]
            try await Task.sleep(for:.milliseconds(100))
            images.copyShortcut()
            check(pb.string(forType:.string) == "İstanbul","copy selection after zoom and scroll")
            var imagePastes = 0
            images.onPaste = { imagePastes += 1 }
            images.pasteHistory(images.selected)
            check(imagePastes == 1 && pb.string(forType:.string) == "İstanbul" && pb.data(forType:.png) == nil,"Enter pastes selected Live Text without the image")
            images.zoomImage(to:20)
            check(images.imageZoom == Model.maxZoom,"zoom limit")
            images.zoomImage(to:1)
            try await Task.sleep(for:.milliseconds(100))
            check(scroll.magnification == 1 && images.previewSelection == "İstanbul","fit retains selection")
            check(scroll.contentView.bounds.width >= live.frame.width - 1 && scroll.contentView.bounds.height >= live.frame.height - 1,"fit shows entire image")
            images.setImageExpanded(false)
            try await Task.sleep(for:.milliseconds(150))
            host.layoutSubtreeIfNeeded()
            check(window.frame == compact && images.selected == legacy.id && scroll.frame.width < 310,"return to compact preview")
            overlay.resetSelection()
            try await Task.sleep(for:.milliseconds(100))
            check(images.previewSelection.isEmpty,"clear Live Text selection")
            images.setImageExpanded(true)
            try await Task.sleep(for:.milliseconds(150))
            check(images.imageEditing && findView(ImageDrawingSurface.DrawingView.self,in:host) != nil,"expand into drawing mode by default")
            images.setImageEditing(false)
            try await Task.sleep(for:.milliseconds(150))
            check(findView(ImageDrawingSurface.DrawingView.self,in:host) == nil && findView(LiveImageView.self,in:host) === live,"text mode exposes the original Live Text overlay")
            overlay.selectedRanges = [part]
            try await Task.sleep(for:.milliseconds(100))
            images.copyPreviewText(legacy.id)
            check(pb.string(forType:.string) == "toplantısı" && pb.data(forType:.png) == nil,"copy selected text from expanded editor")
            images.setImageEditing(true)
            try await Task.sleep(for:.milliseconds(150))
            check(images.previewSelection.isEmpty && overlay.selectedText.isEmpty,"drawing clears the hidden text selection")
            images.setImageExpanded(false)
            try await Task.sleep(for:.milliseconds(150))
            if let picker = findView(NSSegmentedControl.self,in:host) {
                overlay.selectedRanges = [part]
                picker.selectedSegment = 1
                picker.sendAction(picker.action,to:picker.target)
                try await Task.sleep(for:.milliseconds(200))
                host.layoutSubtreeIfNeeded()
                guard let textView = findView(PreviewTextView.self,in:host) else { fatalError("Missing transcript") }
                check(images.previewSelection.isEmpty && textView.string == recognized,"switch tab clears image selection")
                textView.setSelectedRange(range)
                images.copyShortcut()
                check(pb.string(forType:.string) == excerpt,"copy multiline selection in panel")
                if CommandLine.arguments.contains("--preview"), let rep = host.bitmapImageRepForCachingDisplay(in:host.bounds) {
                    host.cacheDisplay(in:host.bounds,to:rep)
                    try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/transcript.png"))
                }
            }
        }
        transcript.setSelectedRange(range)
        images.query = "no matching records"
        images.selectPreviewText("stale",for:legacy.id)
        check(images.previewSelection.isEmpty,"discard selection after changing record")
        images.show(.history)
        let stored = try History(at:ocrDir)
        check(try stored.rows().first?.recognizedText == recognized,"OCR survives restart")
        let original = try stored.clip(legacy.id)
        check(original.text == nil && original.fingerprint == legacy.fingerprint,"OCR stays out of sync payload")
        var blank = Clip(source:"Boş")
        blank.png = screenshot([])
        try localHistory.insert(blank)
        var fresh = Clip(source:"Yeni")
        fresh.png = screenshot(["Project Notebook","Daily meeting"])
        try localHistory.insert(fresh)
        try images.reload()
        images.query = "notebook"
        try await waitForScans(images)
        check(images.filtered.first?.id == fresh.id,"new images indexed")
        check(images.rows.first(where: { $0.id == blank.id })?.recognizedText == "","blank image cached")
        let stale = Row(fresh)
        try localHistory.remove(fresh.id)
        try localHistory.saveRecognizedText("late result",for:stale)
        check(try !localHistory.rows().contains(where:{ $0.id == fresh.id }),"late OCR cannot restore deleted image")
        for i in 1...12 { try localHistory.insert(text("İstanbul kaydı \(i)")) }
        try images.reload()
        for filter in ["","İstanbul"] {
            images.show(.history)
            images.query = filter
            let window = FloatingPanel(contentRect:NSRect(x:0,y:0,width:706,height:476),styleMask:.borderless,backing:.buffered,defer:false)
            window.isMovableByWindowBackground = true
            window.install(images)
            window.alphaValue = 0
            window.orderFrontRegardless()
            window.makeKey()
            defer { window.orderOut(nil) }
            let host = window.contentView!
            window.layoutIfNeeded()
            try await Task.sleep(for:.milliseconds(150))
            if let field = findView(NSTextField.self,in:host) { window.makeFirstResponder(field) }
            images.selected = legacy.id
            try await Task.sleep(for:.milliseconds(150))
            host.layoutSubtreeIfNeeded()
            check(images.ids.first != legacy.id && images.current?.id == legacy.id,"image below first result")
            check(window.firstResponder is NSTextView,"search field focused before expanding")
            if !filter.isEmpty {
                window.makeFirstResponder(nil)
                check(images.selected == legacy.id,"ending unchanged search keeps lower image selected")
            }
            // Click the expand button in the 706 x 476 panel through AppKit.
            click(NSPoint(x:531,y:383),in:window)
            try await Task.sleep(for:.milliseconds(200))
            host.layoutSubtreeIfNeeded()
            check(images.imageExpanded && images.current?.id == legacy.id && images.query == filter,"expand lower image without changing selection or search")
            check((findView(ImageScrollView.self,in:host)?.frame.width ?? 0) > 650,"expanded image visible below first result")
            images.setImageExpanded(false)
            try await Task.sleep(for:.milliseconds(150))
            check(images.current?.id == legacy.id && images.query == filter,"return to same lower image")
        }
        images.show(.history)
        images.query = "toplantı"
        images.copied = nil
        images.message = ""
        if CommandLine.arguments.contains("--preview") {
            for (name,page) in [("history",Model.Page.history),("vault",.vault),("welcome",.welcome),("settings",.preferences),("ocr",.history)] {
                if name != "ocr" { model.show(page) }
                let view = NSHostingView(rootView:Panel(m:name == "ocr" ? images : model))
                let window = NSWindow(contentRect:NSRect(x:0,y:0,width:706,height:476),styleMask:.borderless,backing:.buffered,defer:false)
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in:view.bounds) else { fatalError("preview") }
                view.cacheDisplay(in:view.bounds,to:rep)
                try rep.representation(using:.png,properties:[:])?.write(to:URL(fileURLWithPath:".build/"+name+".png"))
            }
        }
    }
}
