import SwiftUI
import CryptoKit

struct EditEntry: View {
    @ObservedObject var m: Model
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            Text("Kasa girişi").font(.title2.bold())
            TextField("Başlık",text:$m.draft.title)
            TextField("Kullanıcı adı",text:$m.draft.user)
            SecureField("Şifre",text:$m.draft.password)
            Text("Şifreni doğrudan yaz. Başka bir yerden kopyalanan metin geçmişte kalabilir. Kasa yalnızca bu Mac’te saklanır. Şifreyi kopyaladığında panoya erişebilen uygulamalar 15 saniye boyunca okuyabilir.").foregroundStyle(.secondary)
            Text(m.message).foregroundStyle(.red)
            HStack {
                Spacer()
                Button("İptal") { m.show(.vault) }
                Button("Kaydet") { m.save() }.buttonStyle(.borderedProminent)
                    .disabled(m.draft.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || m.draft.password.isEmpty)
            }
        }.controlSize(.large).frame(width:445)
    }
}

private struct ShortcutSettings: View {
    @ObservedObject var shortcuts: GlobalShortcuts
    @State private var failed: PanelShortcut?

    var body: some View {
        ForEach(PanelShortcut.allCases,id:\.self) { action in
            Picker(action.title,selection:Binding(get:{ shortcuts.choices[action] ?? action.defaultChoice },set:{ choice in
                failed = shortcuts.register(action,choice:choice) ? nil : action
            })) {
                ForEach(action.options.indices,id:\.self) { index in
                    Text(action.options[index].label).tag(index)
                }
                if action.canDisable { Text("Kapalı").tag(-1) }
            }.frame(width:310)
            if shortcuts.unavailable.contains(action) || failed == action {
                Text("Kısayol kullanılamıyor. Başka bir tane seç.").foregroundStyle(.red)
            }
        }
    }
}

struct Preferences: View {
    @ObservedObject var m: Model
    @State private var folder: URL?
    @State private var create = true
    @State private var code = ""
    @State private var error = ""
    @State private var confirmClear = false
    var body: some View {
        VStack(spacing:12) {
            HStack {
                Button { m.board.skipCurrent(); m.show(.history) } label: { Label("Pano",systemImage:"chevron.left") }
                Spacer()
                Text("Ayarlar").font(.headline)
                Spacer()
                Button(m.paused ? "Sürdür" : "Duraklat") { m.pause() }
            }
            Divider()
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    LoginItemSetting()
                    ShortcutSettings(shortcuts:m.shortcuts)
                    Text("Hariç tutulan uygulamalar").font(.headline)
                    TextField("Virgülle ayrılmış uygulama kimlikleri",text:$m.excluded)
                        .onChange(of:m.excluded) { _,value in UserDefaults.standard.set(value,forKey:"excluded") }
                    Menu("Açık uygulama ekle") {
                        ForEach(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil },id:\.processIdentifier) { app in
                            Button(app.localizedName ?? "Uygulama") {
                                if let id = app.bundleIdentifier { m.excluded += (m.excluded.isEmpty ? "" : ", ") + id }
                            }
                        }
                    }.frame(width:175)
                    if m.pasteAllowed {
                        Label("Otomatik yapıştırma izni açık",systemImage:"checkmark.circle").foregroundStyle(.green)
                    } else {
                        Text("Erişilebilirlik ayarlarında Pano’yu etkinleştir. İzin zaten açık görünüyorsa eski Pano kaydını kaldırıp güncel Pano.app’i yeniden ekle.").font(.callout).foregroundStyle(.secondary)
                        Button("Erişilebilirlik ayarlarını aç") { m.openPasteSettings() }
                    }
                    Divider()
                    Text("iCloud Drive").font(.headline)
                    if let active = m.folder {
                        Text(active.path).lineLimit(1).truncationMode(.middle)
                        Text(m.syncStatus).foregroundStyle(.secondary)
                        HStack {
                            Button("Şimdi eşitle") { m.sync() }
                            Button("Eşitlemeyi kapat") { m.disconnect() }
                        }
                    } else {
                        Text("Metin, bağlantı ve görseller şifreli aktarılır. Dosyalar ve kasa bu Mac’te kalır. Her Mac’te iCloud Drive içindeki aynı özel klasörü seç. Bu ekran açıkken pano kaydı duraklar.").foregroundStyle(.secondary)
                        HStack {
                            Button("Klasör seç…") { chooseFolder() }
                            Text(folder?.lastPathComponent ?? "Seçilmedi")
                        }
                        if let folder {
                            if create {
                                Text("Yeni eşitleme anahtarını güvenli bir yere kaydet. Diğer Mac’te aynı anahtarı gir.").font(.callout)
                                Text(code).font(.system(.body,design:.monospaced))
                                Button("Anahtarı 15 saniyeliğine kopyala") {
                                    do { try m.board.putSecret(code); error = "" }
                                    catch { self.error = "Anahtar kopyalanamadı." }
                                }
                            } else {
                                SecureField("Diğer Mac’teki eşitleme anahtarı",text:$code)
                            }
                            DisclosureGroup("Aktarılacak kayıtlar (\(m.rows.filter(\.shared).count))") {
                                ForEach(m.rows.filter(\.shared)) { row in Text(row.title).lineLimit(1) }
                            }
                            Button("Eşitlemeyi etkinleştir") {
                                do { try m.configure(folder:folder,code:code,create:create); code = ""; error = ""; self.folder = nil }
                                catch { self.error = (error as? Problem)?.errorDescription ?? "Klasör veya anahtar doğrulanamadı." }
                            }.buttonStyle(.borderedProminent)
                        }
                    }
                    if !error.isEmpty { Text(error).foregroundStyle(.red) }
                    Divider()
                    Button("Geçmişi temizle…",role:.destructive) { confirmClear = true }
                }.padding(4).frame(maxWidth:.infinity,alignment:.leading)
            }
        }.padding(22)
        .alert("Geçmiş temizlensin mi?",isPresented:$confirmClear) {
            Button("Temizle",role:.destructive) { m.clear() }
            Button("İptal",role:.cancel) {}
        } message: { Text("Bu Mac’teki tüm pano kayıtları ve eşitlenen ortak kayıtlar silinecek. Kasa ve özgün dosyalar korunacak.") }
    }
    func chooseFolder() {
        let chooser = NSOpenPanel()
        chooser.canChooseDirectories = true
        chooser.canChooseFiles = false
        chooser.canCreateDirectories = true
        chooser.allowsMultipleSelection = false
        guard let window = NSApp.keyWindow else { return }
        chooser.beginSheetModal(for:window) { result in
            guard result == .OK,let path = chooser.url else { return }
            folder = path
            create = !FileManager.default.fileExists(atPath:path.appendingPathComponent("Pano-v1.keycheck").path)
            code = create ? SymmetricKey(size:.bits256).withUnsafeBytes { Data($0).base64EncodedString() } : ""
            error = ""
        }
    }
}
