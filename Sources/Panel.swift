import SwiftUI

struct CaptureLayout {
    // Mirror Detail's padding/header and the three toolbar rows above the canvas.
    static let padding: CGFloat = 19, header: CGFloat = 32, headerGap: CGFloat = 9
    static let toolbar: CGFloat = 26, hint: CGFloat = 16, gap: CGFloat = 12
    static let top = padding + header + headerGap + 2 * toolbar + hint + 3 * gap
    static let bottom = padding + toolbar + gap
    let frame: CGRect
    let imageSize: CGSize
    let imageCenter: CGPoint

    init(selection: CGRect, visible: CGRect) {
        let limit = CGSize(width:floor(visible.width * 0.9),height:floor(visible.height * 0.9))
        let scale = min(1,max(1,limit.width - 2 * Self.padding) / selection.width,
                          max(1,limit.height - Self.top - Self.bottom) / selection.height)
        imageSize = CGSize(width:selection.width * scale,height:selection.height * scale)
        let width = min(limit.width,max(706,ceil(imageSize.width) + 2 * Self.padding))
        let height = min(limit.height,max(96,ceil(imageSize.height)) + Self.top + Self.bottom)
        let x = floor(selection.midX - width / 2)
        let y = floor(selection.midY - (height - Self.top + Self.bottom) / 2)
        frame = CGRect(x:min(max(x,visible.minX),visible.maxX - width),
                       y:min(max(y,visible.minY),visible.maxY - height),width:width,height:height)

        // Keep small images over their source even if the wider toolbar hits an edge.
        let canvasWidth = width - 2 * Self.padding, canvasHeight = height - Self.top - Self.bottom
        let cx = selection.midX - frame.minX - Self.padding
        let cy = frame.maxY - Self.top - selection.midY
        imageCenter = CGPoint(x:max(imageSize.width/2,min(cx,canvasWidth - imageSize.width/2)),
                              y:max(imageSize.height/2,min(cy,canvasHeight - imageSize.height/2)))
    }
}

final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    private var compactFrame: NSRect?

    func install(_ model: Model) {
        let host = NSHostingView(rootView:Panel(m:model))
        host.sizingOptions = []
        contentView = host
        model.resizeForImage = { [weak self] expanded, capture in
            guard let self else { return }
            if expanded, let capture {
                compactFrame = frame
                setFrame(capture.frame,display:true)
            } else if expanded, let area = (screen ?? NSScreen.main)?.visibleFrame {
                compactFrame = frame
                let size = NSSize(width:max(frame.width,floor(area.width * 0.9)),
                                  height:max(frame.height,floor(area.height * 0.9)))
                setFrame(NSRect(x:floor(area.midX - size.width/2),y:floor(area.midY - size.height/2),
                                width:size.width,height:size.height),display:true)
            } else if let compactFrame {
                setFrame(compactFrame,display:true)
                self.compactFrame = nil
            }
        }
    }
}

struct Glass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

struct Panel: View {
    @ObservedObject var m: Model
    @FocusState private var searching: Bool
    @State private var deletion: UUID?
    @Environment(\.colorScheme) var scheme
    var body: some View {
        VStack(spacing:0) {
            switch m.page {
            case .welcome: welcome
            case .preferences: Preferences(m:m)
            case .edit: EditEntry(m:m)
            default:
                if !m.imageExpanded {
                    header
                    Divider()
                }
                if m.page == .vault && m.vault == nil { locked }
                else if !m.imageExpanded && m.ids.isEmpty { empty }
                else {
                    HStack(spacing:0) {
                        if !m.imageExpanded {
                            list.frame(width:365)
                            Divider()
                        }
                        detail.frame(maxWidth:.infinity,maxHeight:.infinity)
                            .background(.primary.opacity(0.035))
                    }
                }
                if !m.imageExpanded {
                    Divider()
                    footer
                }
            }
        }
        .frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(LinearGradient(colors:[.blue.opacity(0.085),.clear,.purple.opacity(0.07)],startPoint:.topLeading,endPoint:.bottomTrailing))
        .background(Glass())
        .clipShape(RoundedRectangle(cornerRadius:22,style:.continuous))
        .overlay(RoundedRectangle(cornerRadius:22,style:.continuous).strokeBorder(.primary.opacity(0.15)))
        .onChange(of:m.focusID,initial:true) { _,_ in
            deletion = nil
            DispatchQueue.main.async { searching = m.page == .history || (m.page == .vault && m.vault != nil) }
        }
        .alert("Kasadaki giriş silinsin mi?",isPresented:Binding(get:{deletion != nil},set:{ if !$0 { deletion = nil } }),presenting:deletion) { id in
            Button("Sil",role:.destructive) { m.remove(id) }
            Button("İptal",role:.cancel) {}
        }
    }
    var welcome: some View {
        VStack(spacing:16) {
            Image(systemName:"list.clipboard.fill").font(.system(size:47)).foregroundStyle(.blue.gradient)
            Text("Pano’ya hoş geldin").font(.title.bold())
            Text("Kopyaladığın son 100 öğeyi bu Mac’te sakla.\n⌘⇧V ile geçmişi aç, aradığın kaydı seç ve ↵ ile yapıştır.")
                .multilineTextAlignment(.center)
            VStack(alignment:.leading,spacing:13) {
                Label("Kaydı menü çubuğundan duraklatabilirsin.",systemImage:"pause.circle")
                Label("İşaretlenmemiş şifreler geçmişe girebilir. Şifrelerini doğrudan kasaya yaz.",systemImage:"lock.shield")
                Label("iCloud Drive eşitlemesi sen açana kadar kapalı.",systemImage:"icloud.slash")
            }.foregroundStyle(.secondary).frame(width:420,alignment:.leading).padding(.vertical,6)
            Button("Pano kaydını başlat") { m.start() }.buttonStyle(.borderedProminent).controlSize(.large)
            Button("Şimdilik kapat") { m.onClose() }.buttonStyle(.plain).foregroundStyle(.secondary)
        }.padding(28)
    }
    private var searchText: Binding<String> {
        // AppKit commits the same value again when the search field loses focus.
        // Only a real edit should move selection to the first search result.
        Binding(get:{ m.query },set:{ value in
            if value != m.query { m.query = value }
        })
    }
    var header: some View {
        HStack(spacing:12) {
            Image(systemName:"magnifyingglass").font(.system(size:20,weight:.medium)).foregroundStyle(.secondary)
            TextField(m.page == .history ? "Pano geçmişinde ara…" : m.vault == nil ? "Kasa kilitli" : "Kasada ara…", text:searchText)
                .textFieldStyle(.plain).font(.system(size:18)).focused($searching)
                .disabled(m.page == .vault && m.vault == nil)
            HStack(spacing:2) {
                tab(.history,"Pano","list.clipboard")
                tab(.vault,"Kasa","lock")
            }.padding(3).background(.primary.opacity(0.07),in:RoundedRectangle(cornerRadius:10))
        }.padding(.horizontal,19).frame(height:63)
    }
    func tab(_ page: Model.Page, _ title: String, _ symbol: String) -> some View {
        Button { if m.page != page { m.show(page) } } label: {
            HStack(spacing:6) { Image(systemName:symbol); Text(title) }
                .font(.system(size:12,weight:.medium)).frame(width:72,height:27)
                .foregroundStyle(m.page == page ? Color.primary : .secondary)
                .background(RoundedRectangle(cornerRadius:7).fill(m.page == page ? (scheme == .dark ? Color.white.opacity(0.17) : Color.white) : Color.clear).shadow(color:.black.opacity(0.12),radius:2,y:1))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    var locked: some View {
        VStack(spacing:12) {
            Image(systemName:"touchid").font(.system(size:54)).foregroundStyle(.pink)
                .padding(15).background(.ultraThinMaterial,in:RoundedRectangle(cornerRadius:20))
            Text("Kasa kilitli").font(.title2.bold())
            Text("Şifrelerine erişmek için Touch ID veya Mac parolanı kullan.").foregroundStyle(.secondary)
            Button(m.auth == nil ? "Kilidi aç" : "Doğrulanıyor…") { m.unlock() }
                .buttonStyle(.borderedProminent).controlSize(.large).disabled(m.auth != nil)
            if let error = m.vaultError {
                Text(error).foregroundStyle(.red).multilineTextAlignment(.center).frame(maxWidth:480)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    var empty: some View {
        VStack(spacing:10) {
            Image(systemName:m.page == .vault ? "lock.shield" : "doc.on.clipboard").font(.largeTitle).foregroundStyle(.secondary)
            if !m.query.isEmpty {
                if m.page == .history && m.hasPendingScans {
                    ProgressView().controlSize(.small)
                    Text("Görsellerdeki metinler taranıyor…").font(.headline)
                } else {
                    Text("Sonuç bulunamadı").font(.headline)
                }
                Button("Aramayı temizle") { m.query = "" }
            } else if m.page == .vault {
                Text("Kasan boş").font(.headline)
                Text("İlk girişini eklemek için Yeni giriş’e tıkla.").foregroundStyle(.secondary)
            } else {
                Text(m.denied ? "Pano erişimi gerekiyor" : m.paused ? "Kayıt duraklatıldı" : "Geçmişin boş").font(.headline)
                Text(m.denied ? "Sistem Ayarları’nda Pano için yapıştırma erişimine izin ver." : "Yeni kopyaladığın içerikler burada görünecek.").foregroundStyle(.secondary)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment:.leading,spacing:0) {
                    if m.page == .vault {
                        group("Şifreler")
                        ForEach(m.accounts) { entry in
                            Record(m:m,id:entry.id,title:entry.title,row:nil).id(entry.id)
                                .contextMenu { Button("Sil",role:.destructive) { deletion = entry.id } }
                        }
                    } else {
                        let records = m.filtered
                        ForEach(Array(records.enumerated()),id:\.element.id) { i,row in
                            if i == 0 || (m.query.isEmpty && !Calendar.current.isDate(row.date,inSameDayAs:records[i-1].date)) {
                                group(m.query.isEmpty ? day(row.date) : "Sonuçlar")
                            }
                            Record(m:m,id:row.id,title:row.title,row:row).id(row.id)
                                .contextMenu { Button("Geçmişten sil",role:.destructive) { m.remove(row.id) } }
                        }
                    }
                }.padding(.horizontal,9).padding(.top,5).padding(.bottom,12)
            }.onChange(of:m.selected,initial:true) { _,id in if let id { proxy.scrollTo(id) } }
        }
    }
    func day(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Bugün" }
        if Calendar.current.isDateInYesterday(date) { return "Dün" }
        return date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier:"tr_TR")))
    }
    func group(_ name: String) -> some View {
        Text(name).font(.system(size:12,weight:.medium)).foregroundStyle(.secondary).padding(.leading,10).frame(height:33)
    }
    @ViewBuilder var detail: some View {
        if m.page == .vault, let account = m.accounts.first(where:{ $0.id == m.selected }) {
            VStack(spacing:13) {
                Image(systemName:"key.fill").font(.largeTitle).foregroundStyle(.blue)
                Text(account.title).font(.title2.bold()).lineLimit(2)
                Text(account.user).foregroundStyle(.secondary).lineLimit(2)
                Text("••••••••").font(.title3).tracking(3)
                HStack {
                    Button("Düzenle") { m.draft = account; m.show(.edit) }
                    Button("Sil",role:.destructive) { deletion = account.id }
                }
            }.padding()
        } else if let clip = m.current {
            Detail(m:m,clip:clip).id(clip.id).id(m.focusID)
        }
    }
    var footer: some View {
        HStack(spacing:10) {
            Button { m.show(.preferences) } label: { Image(systemName:"gearshape").frame(width:22,height:26) }
                .buttonStyle(.plain).help("Ayarlar")
            if !m.message.isEmpty { Text(m.message).lineLimit(2) }
            else if m.page == .vault { Label("Yalnızca bu Mac",systemImage:"lock.shield") }
            else if !m.pasteAllowed {
                Button { m.openPasteSettings() } label: {
                    Label("Otomatik yapıştırma için izin ver",systemImage:"exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }.buttonStyle(.plain).help("Erişilebilirlik ayarlarını aç")
            }
            else if m.paused || m.denied { Text(m.paused ? "Kayıt duraklatıldı" : "Pano erişimi kapalı") }
            else if m.current?.canSync == false || m.folder == nil { Label("Bu Mac’te",systemImage:"laptopcomputer") }
            else { Label(m.syncStatus,systemImage:"icloud") }
            Spacer()
            if m.page == .history {
                Button { m.pasteHistory(m.selected) } label: {
                    HStack { Text(m.previewSelection.isEmpty ? "Yapıştır" : "Seçimi yapıştır").foregroundStyle(.blue)
                        Image(systemName:"return").frame(width:25,height:20).foregroundStyle(.white).background(.blue,in:RoundedRectangle(cornerRadius:5))
                    }
                }.buttonStyle(.plain).disabled(m.selected == nil)
            } else if m.vault != nil {
                Button("Yeni giriş") { m.draft = Credential(); m.show(.edit) }
                Button("Kilitle") { m.lock() }
            }
        }.font(.system(size:12)).foregroundStyle(.secondary).padding(.horizontal,16).frame(height:49)
    }
}

struct Record: View {
    @ObservedObject var m: Model
    let id: UUID
    let title: String
    let row: Row?
    @State private var hovered = false
    @State private var destination: URL?
    private var chosen: Bool { m.selected == id }
    private var symbol: (String,Color) {
        switch row?.kind {
        case .image: return ("photo",.cyan)
        case .text: return ("textformat",.orange)
        case .rich: return ("text.alignleft",.mint)
        case .files: return ("doc.text",.red)
        case .link: return ("link",.blue)
        case nil: return ("key",.purple)
        }
    }
    var body: some View {
        HStack(spacing:4) {
            HStack(spacing:10) {
                Group {
                    if row?.kind == .image,let thumb = m.thumbnail(id) {
                        Image(nsImage:thumb).resizable().scaledToFill()
                    } else {
                        Image(systemName:symbol.0).foregroundStyle(symbol.1)
                    }
                }.frame(width:27,height:27).background(symbol.1.opacity(0.14)).clipShape(RoundedRectangle(cornerRadius:7))
                VStack(alignment:.leading,spacing:1) {
                    Text(title).font(.system(size:13,weight:chosen ? .medium : .regular)).lineLimit(1)
                    if let line = row?.matchingLine(m.query) {
                        Text(verbatim:line)
                            .font(.system(size:11)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength:0)
                if let row { Text(time(row.date)).font(.system(size:11)).foregroundStyle(.secondary).fixedSize() }
            }.padding(.leading,10).frame(height:46).contentShape(Rectangle()).help(title)
                .onTapGesture { m.selected = id }
                .simultaneousGesture(TapGesture(count:2).onEnded {
                    if row != nil { m.pasteHistory(id,wholeRecord:true) }
                    else { m.pasteVault(id) }
                })
            if let destination {
                Button { m.openLink(destination) } label: {
                    Image(systemName:"arrow.up.right.square")
                        .foregroundStyle(chosen ? Color.blue : .secondary)
                        .frame(width:30,height:30).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .help("Tarayıcıda aç · " + destination.absoluteString)
                    .accessibilityLabel("Tarayıcıda aç · " + (destination.host ?? title))
            }
            Button { m.perform(id) } label: {
                Image(systemName:m.copied == id ? "checkmark" : "doc.on.doc")
                    .foregroundStyle(m.copied == id ? Color.green : chosen ? .blue : .secondary)
                    .frame(width:30,height:30).contentShape(Rectangle())
            }.buttonStyle(.plain).help(row == nil ? "Şifreyi kopyala" : "Kopyala")
                .accessibilityLabel("Kopyala · " + title)
        }.padding(.trailing,4).background(chosen ? Color.blue.opacity(0.21) : Color.primary.opacity(hovered ? 0.06 : 0),in:RoundedRectangle(cornerRadius:10))
            .onChange(of:id,initial:true) { _,_ in destination = row.flatMap { m.linkDestination(for:$0) } }
            .onHover { hovered = $0 }
    }
    func time(_ date: Date) -> String {
        let minutes = Int(-date.timeIntervalSinceNow / 60)
        if minutes < 1 { return "Şimdi" }
        if minutes < 60 { return "\(minutes) dk" }
        return date.formatted(.dateTime.hour().minute().locale(Locale(identifier:"tr_TR")))
    }
}

struct Detail: View {
    @ObservedObject var m: Model
    let clip: Clip
    @State private var showingText: Bool
    init(m: Model, clip: Clip) {
        self.m = m
        self.clip = clip
        _showingText = State(initialValue:clip.cellText != nil)
    }
    private var recognized: String? { m.previewRow(clip.id)?.recognizedText }
    private var isImage: Bool { clip.kind == .image }
    private func linkBar(_ url: URL) -> some View {
        HStack(spacing:7) {
            Image(systemName:"globe").foregroundStyle(.blue)
            Text(verbatim:url.host ?? "").font(.system(size:13,weight:.semibold))
                .lineLimit(1).truncationMode(.middle).help(url.absoluteString)
            Spacer(minLength:0)
            Button { m.openLink(url) } label: {
                Label("Tarayıcıda aç",systemImage:"arrow.up.right.square")
                    .font(.system(size:12,weight:.medium))
                    .foregroundStyle(.blue).padding(.horizontal,10).padding(.vertical,6)
                    .background(.blue.opacity(0.14),in:RoundedRectangle(cornerRadius:7))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain).fixedSize().help("Tarayıcıda aç (⌘O)")
        }.frame(height:28)
    }
    @ViewBuilder private var copyText: some View {
        if !m.previewSelection.isEmpty || recognized?.isEmpty == false {
            Button { m.copyPreviewText(clip.id) } label: {
                Label(m.previewSelection.isEmpty ? "Metni kopyala" : "Seçimi kopyala",systemImage:"doc.on.doc")
            }
        } else if m.failedScans.contains(clip.id) {
            Button("Tekrar tara") { m.retryScan(clip.id) }
        } else if recognized == nil {
            ProgressView().controlSize(.small)
            Text("Taranıyor…").font(.caption).foregroundStyle(.secondary)
        } else {
            Text("Metin bulunamadı").font(.caption).foregroundStyle(.secondary)
        }
    }
    private var imageHeader: some View {
        HStack(spacing:10) {
            Button { m.setImageExpanded(false) } label: {
                Label("Geri",systemImage:"chevron.left")
            }.keyboardShortcut(.cancelAction).help("Geçmişe dön (Esc)")
            Picker("Görsel modu",selection:Binding(get:{ m.imageEditing },set:m.setImageEditing)) {
                Text("Çizim").tag(true)
                Text("Metin seç").tag(false)
            }.labelsHidden().pickerStyle(.segmented).frame(width:210)
            Spacer()
            if !m.message.isEmpty {
                Text(m.message).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            copyText.fixedSize().help("Özgün görseldeki metni kopyala")
        }.frame(height:CaptureLayout.header)
    }
    private var zoomBar: some View {
        HStack(spacing:10) {
            Button { m.zoomImage(to:m.imageZoom / 1.25) } label: {
                Image(systemName:"minus.magnifyingglass")
            }.disabled(m.imageZoom <= 1).help("Uzaklaştır (⌘−)").accessibilityLabel("Uzaklaştır")
            Text(Double(m.imageZoom).formatted(.number.precision(.fractionLength(0...2))) + "×")
                .monospacedDigit().frame(width:50)
            Button { m.zoomImage(to:m.imageZoom * 1.25) } label: {
                Image(systemName:"plus.magnifyingglass")
            }.disabled(m.imageZoom >= Model.maxZoom).help("Yakınlaştır (⌘+)").accessibilityLabel("Yakınlaştır")
            Button("Sığdır") { m.zoomImage(to:1) }.help("Pencereye sığdır (⌘0)")
        }
    }
    var body: some View {
        let destination = clip.browserURL
        let previewText = destination == nil ? (clip.text ?? clip.url) : (clip.url ?? clip.text)
        VStack(spacing:CaptureLayout.headerGap) {
            if m.imageExpanded {
                imageHeader
                if !m.imageEditing {
                    HStack {
                        Button(showingText ? "Görsele dön" : "Metni göster") {
                            m.clearPreviewSelection()
                            showingText.toggle()
                        }
                        Text(showingText ? "Metni seçip ⌘C ile kopyala." :
                             "Özgün görselde yazının üzerinde sürükle ve ⌘C ile kopyala.")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        if !showingText { zoomBar }
                    }
                }
            } else if let destination {
                linkBar(destination)
            } else if isImage {
                HStack(spacing:5) {
                    Picker("Önizleme",selection:Binding(get:{ showingText },set:{ value in
                        if value != showingText { m.clearPreviewSelection() }
                        showingText = value
                    })) {
                        Text("Görsel").tag(false)
                        Text("Metin").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:128)
                    if !showingText {
                        Button { m.setImageExpanded(true) } label: {
                            Image(systemName:"arrow.up.left.and.arrow.down.right")
                                .frame(width:25,height:25).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("Görseli büyüt").accessibilityLabel("Görseli büyüt")
                    }
                    Spacer(minLength:0)
                    copyText.controlSize(.small)
                }.frame(height:26)
            }
            Group {
                if isImage && showingText {
                    if let recognized, !recognized.isEmpty {
                        SelectablePreviewText(text:recognized,model:m,id:clip.id)
                    } else {
                        Text(m.failedScans.contains(clip.id) ? "Metin okunamadı." :
                             recognized == nil ? "Metin tanınıyor…" : "Bu görselde metin bulunamadı.")
                            .foregroundStyle(.secondary)
                    }
                } else if isImage {
                    SelectableImage(clip:clip,model:m)
                } else if !clip.files.isEmpty {
                    ScrollView {
                        ForEach(clip.files,id:\.self) { url in
                            Label(url.lastPathComponent,systemImage:"doc")
                            if !FileManager.default.fileExists(atPath:url.path) { Text("Dosyaya erişilemiyor").foregroundStyle(.red) }
                        }
                    }.padding()
                } else if let text = previewText {
                    SelectablePreviewText(text:text,model:m,id:clip.id)
                } else {
                    Text(clip.title).foregroundStyle(.secondary)
                }
            }.frame(maxWidth:.infinity,maxHeight:m.imageExpanded ? .infinity : nil)
                .frame(height:m.imageExpanded ? nil : isImage ? 182 : destination == nil ? 205 : 168)
                .background(.primary.opacity(0.045),in:RoundedRectangle(cornerRadius:11))
                .clipShape(RoundedRectangle(cornerRadius:11))
                .opacity(m.imageEditing ? 0 : 1)
                .allowsHitTesting(!m.imageEditing)
                .accessibilityHidden(m.imageEditing)
                .overlay {
                    if m.imageExpanded {
                        ImageEditor(clip:clip,model:m) { m.setImageExpanded(false) }
                    }
                }
            if !m.imageExpanded {
                if !isImage && !m.previewSelection.isEmpty {
                    copyText.controlSize(.small).frame(maxWidth:.infinity,alignment:.trailing)
                }
                Spacer()
                meta("Kaynak",clip.source)
                meta("Tür",clip.kind.rawValue)
                if let size = clip.resolution { meta("Çözünürlük",size) }
                if clip.files.isEmpty { meta("Boyut",clip.size) }
                else { meta("Konum","Bu Mac") }
            }
        }.padding(CaptureLayout.padding)
        .onChange(of:m.imageEditing,initial:true) { _,editing in
            if editing { showingText = false }
        }
    }
    func meta(_ name: String,_ value: String) -> some View {
        HStack { Text(name).foregroundStyle(.secondary); Spacer(); Text(value).lineLimit(1) }.font(.system(size:12))
    }
}
