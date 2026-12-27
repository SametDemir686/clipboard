import SwiftUI
import AppKit
import ImageIO

enum ImageTool: String, CaseIterable {
    case crop = "Kırp", arrow = "Ok", rectangle = "Dikdörtgen", text = "Yazı ekle", cover = "Kapat"
}

enum ImageLineWidth: String, CaseIterable {
    case thin = "İnce", medium = "Orta", thick = "Kalın"
    var fraction: CGFloat {
        switch self {
        case .thin: return 0.003
        case .medium: return 0.006
        case .thick: return 0.012
        }
    }
}

struct ImageMark {
    let tool: ImageTool
    let start: CGPoint
    let end: CGPoint
    let text: String
    var color: Color = .red
    var lineWidth: ImageLineWidth = .medium
}

struct ImageEditState {
    var marks: [ImageMark] = []
    var crop: CGRect?
}

enum ImageEditCommand {
    case undo, redo, copyAndClose
}

// All coordinates are relative to the original image, independent of preview size.
func imageEditRect(_ a: CGPoint, _ b: CGPoint) -> CGRect {
    CGRect(x:min(a.x,b.x),y:min(a.y,b.y),width:abs(a.x-b.x),height:abs(a.y-b.y))
}

struct ImageArtwork: View {
    let image: NSImage
    let marks: [ImageMark]
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment:.topLeading) {
                Image(nsImage:image).resizable().frame(width:size.width,height:size.height)
                Canvas { context, _ in
                    for mark in marks {
                        let a = CGPoint(x:mark.start.x * size.width,y:mark.start.y * size.height)
                        let b = CGPoint(x:mark.end.x * size.width,y:mark.end.y * size.height)
                        let rect = imageEditRect(a,b)
                        let width = min(size.width,size.height) * mark.lineWidth.fraction
                        switch mark.tool {
                        case .rectangle:
                            context.stroke(Path(rect),with:.color(mark.color),lineWidth:width)
                        case .cover:
                            context.fill(Path(rect),with:.color(.black))
                        case .arrow:
                            let angle = atan2(b.y-a.y,b.x-a.x)
                            let head = max(width * 4,min(size.width,size.height) * 0.035)
                            var path = Path()
                            path.move(to:a); path.addLine(to:b)
                            path.move(to:CGPoint(x:b.x-head*cos(angle-0.5),y:b.y-head*sin(angle-0.5)))
                            path.addLine(to:b)
                            path.addLine(to:CGPoint(x:b.x-head*cos(angle+0.5),y:b.y-head*sin(angle+0.5)))
                            context.stroke(path,with:.color(mark.color),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round))
                        case .text:
                            let label = Text(mark.text).font(.system(size:max(14,min(size.width,size.height)*0.045),weight:.bold)).foregroundColor(mark.color)
                            context.draw(label,at:a,anchor:.topLeading)
                        case .crop: break
                        }
                    }
                }
            }
        }
    }
}

// Consume image gestures in AppKit so dragging an annotation cannot move the panel.
struct ImageDrawingSurface: NSViewRepresentable {
    let changed: (CGPoint, CGPoint) -> Void
    let ended: (CGPoint, CGPoint) -> Void

    func makeNSView(context: Context) -> DrawingView { DrawingView() }
    func updateNSView(_ view: DrawingView, context: Context) {
        view.changed = changed
        view.ended = ended
    }

    final class DrawingView: NSView {
        var changed: (CGPoint, CGPoint) -> Void = { _,_ in }
        var ended: (CGPoint, CGPoint) -> Void = { _,_ in }
        private var start = CGPoint.zero
        override var isFlipped: Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        private func point(_ event: NSEvent) -> CGPoint {
            let p = convert(event.locationInWindow,from:nil)
            return CGPoint(x:min(1,max(0,p.x / max(1,bounds.width))),
                           y:min(1,max(0,p.y / max(1,bounds.height))))
        }
        override func mouseDown(with event: NSEvent) {
            if (window?.firstResponder as? NSTextView)?.isFieldEditor == true {
                window?.makeFirstResponder(nil)
            }
            start = point(event)
            changed(start,start)
        }
        override func mouseDragged(with event: NSEvent) { changed(start,point(event)) }
        override func mouseUp(with event: NSEvent) { ended(start,point(event)) }
    }
}

private struct ImagePalette: View {
    @Binding var color: Color
    @State private var customizing = false
    @State private var hue = 0.0
    @State private var saturation = 1.0
    @State private var brightness = 1.0

    private static let swatches: [(name: String, color: Color)] = [
        ("Kırmızı",.red), ("Turuncu",.orange), ("Sarı",.yellow), ("Yeşil",.green),
        ("Turkuaz",.teal), ("Mavi",.blue), ("Mor",.purple), ("Pembe",.pink),
        ("Siyah",.black), ("Beyaz",.white)
    ]

    private func component(_ value: Binding<Double>) -> Binding<Double> {
        Binding(get:{ value.wrappedValue },set:{ newValue in
            value.wrappedValue = newValue
            color = Color(hue:hue,saturation:saturation,brightness:brightness)
        })
    }

    var body: some View {
        HStack(spacing:4) {
            if customizing {
                Image(systemName:"paintpalette")
                Slider(value:component($hue)) { Text("Ton") }
                    .tint(Color(hue:hue,saturation:1,brightness:1)).help("Ton")
                Image(systemName:"drop.halffull")
                Slider(value:component($saturation)) { Text("Doygunluk") }.help("Doygunluk")
                Image(systemName:"sun.max")
                Slider(value:component($brightness)) { Text("Parlaklık") }.help("Parlaklık")
            } else {
                ForEach(Self.swatches,id:\.name) { swatch in
                    let selected = swatch.color == color
                    Button { color = swatch.color } label: {
                        Circle().fill(swatch.color)
                            .overlay(Circle().strokeBorder(.primary.opacity(0.25)))
                            .padding(3)
                            .overlay(Circle().strokeBorder(.primary,lineWidth:selected ? 2 : 0))
                            .frame(width:26,height:26).contentShape(Rectangle())
                    }.help(swatch.name).accessibilityLabel(swatch.name)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Button {
                if !customizing, let rgb = NSColor(color).usingColorSpace(.sRGB) {
                    hue = rgb.hueComponent
                    saturation = rgb.saturationComponent
                    brightness = rgb.brightnessComponent
                }
                customizing.toggle()
            } label: {
                Circle().fill(AngularGradient(colors:[.red,.yellow,.green,.cyan,.blue,.purple,.red],center:.center))
                    .overlay {
                        if customizing || !Self.swatches.contains(where:{ $0.color == color }) {
                            Circle().fill(color).overlay(Circle().strokeBorder(.white)).padding(3)
                        }
                        if customizing {
                            Image(systemName:"checkmark").font(.caption.bold()).foregroundStyle(.white).shadow(radius:1)
                        }
                    }
                    .frame(width:24,height:24).padding(.horizontal,4).contentShape(Rectangle())
            }.help(customizing ? "Palete dön" : "Özel renk")
                .accessibilityLabel(customizing ? "Palete dön" : "Özel renk")
        }.buttonStyle(.plain).labelsHidden().frame(width:332)
    }
}

struct ImageEditor: View {
    let clip: Clip
    @ObservedObject var model: Model
    let close: () -> Void
    @State private var tool: ImageTool = .rectangle
    @State private var state = ImageEditState()
    @State private var undo: [ImageEditState] = []
    @State private var redo: [ImageEditState] = []
    @State private var start: CGPoint?
    @State private var end: CGPoint?
    @State private var text = "Metin"
    @State private var color: Color = .red
    @State private var lineWidth: ImageLineWidth = .medium
    @State private var error: String?

    private var original: CGImage? {
        guard let data = clip.png, let source = CGImageSourceCreateWithData(data as CFData,nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source,0,nil)
    }
    private func commit(_ next: ImageEditState) {
        undo.append(state); state = next; redo.removeAll()
    }
    private func finish(_ a: CGPoint, _ b: CGPoint) {
        var next = state
        if tool == .crop {
            let rect = imageEditRect(a,b)
            guard rect.width > 0.005, rect.height > 0.005 else { return }
            next.crop = rect
        } else {
            if tool == .text && text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { return }
            if tool != .text && hypot(a.x-b.x,a.y-b.y) < 0.005 { return }
            next.marks.append(ImageMark(tool:tool,start:a,end:b,text:text,color:color,lineWidth:lineWidth))
        }
        commit(next)
    }
    private func output() throws -> Data {
        guard let original else { throw Problem("Görsel okunamadı.") }
        let size = CGSize(width:original.width,height:original.height)
        let image = NSImage(cgImage:original,size:size)
        let renderer = ImageRenderer(content:ImageArtwork(image:image,marks:state.marks).frame(width:size.width,height:size.height))
        renderer.scale = 1
        guard var result = renderer.cgImage else { throw Problem("Görsel oluşturulamadı.") }
        if let crop = state.crop {
            let bounds = CGRect(x:floor(crop.minX*size.width),y:floor(crop.minY*size.height),
                                width:ceil(crop.maxX*size.width)-floor(crop.minX*size.width),
                                height:ceil(crop.maxY*size.height)-floor(crop.minY*size.height))
                .intersection(CGRect(origin:.zero,size:size))
            guard let cropped = result.cropping(to:bounds) else { throw Problem("Görsel kırpılamadı.") }
            result = cropped
        }
        guard let data = NSBitmapImageRep(cgImage:result).representation(using:.png,properties:[:]) else {
            throw Problem("Görsel PNG olarak oluşturulamadı.")
        }
        return data
    }
    private func handle(_ command: ImageEditCommand) {
        switch command {
        case .undo:
            guard let previous = undo.popLast() else { return }
            redo.append(state)
            state = previous
        case .redo:
            guard let next = redo.popLast() else { return }
            undo.append(state)
            state = next
        case .copyAndClose:
            perform(saveOnly:false)
        }
    }
    private func perform(saveOnly: Bool) {
        do {
            var edited = Clip(source:"Pano")
            if !saveOnly && state.marks.isEmpty && state.crop == nil {
                // Preserve the exact PNG so copying an unchanged image deduplicates.
                edited.png = clip.png
            } else {
                edited.png = try output()
            }
            if saveOnly {
                guard edited.png != clip.png else { throw Problem("Kaydetmeden önce görseli düzenle.") }
            } else {
                try model.board.put(edited)
            }
            // Board skips its own writes, so record the same output explicitly.
            do {
                try model.history.insert(edited)
                try model.reload()
            } catch {
                if saveOnly { throw error }
                throw Problem("Görsel kopyalandı ancak geçmişe kaydedilemedi.")
            }
            if saveOnly {
                model.query = ""
                model.selected = edited.id
                model.tell("Görsel geçmişe kaydedildi")
                close()
            } else {
                model.onClose()
            }
        } catch { self.error = error.localizedDescription }
    }
    var body: some View {
        // Keep the draft and undo stack alive while selecting text on the original.
        if model.imageEditing { editor.onReceive(model.imageCommands,perform:handle) }
    }
    private var editor: some View {
        VStack(spacing:CaptureLayout.gap) {
            HStack {
                Picker("Araç",selection:$tool) {
                    ForEach(ImageTool.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(maxWidth:480)
                if tool == .text { TextField("Eklenecek metin",text:$text).frame(width:160) }
                Spacer()
                Button("Geri al") { handle(.undo) }.disabled(undo.isEmpty).help("Geri al (⌘Z)")
                Button("Yinele") { handle(.redo) }.disabled(redo.isEmpty).help("Yinele (⇧⌘Z)")
            }.frame(height:CaptureLayout.toolbar)
            HStack(spacing:12) {
                ImagePalette(color:$color).disabled(tool == .crop || tool == .cover)
                Picker("Çizgi kalınlığı",selection:$lineWidth) {
                    ForEach(ImageLineWidth.allCases,id:\.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width:180)
                    .disabled(tool != .arrow && tool != .rectangle)
                Spacer()
            }.frame(height:CaptureLayout.toolbar)
            Text(tool == .text ? "Metni yaz ve görselde yerleştirmek istediğin noktaya tıkla." :
                 tool == .crop ? "Korunacak alanı sürükleyerek seç." : "Görselin üzerinde sürükleyerek çiz.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading)
                .frame(height:CaptureLayout.hint)
            if let original {
                GeometryReader { geometry in
                    let layout = model.captureLayout
                    let available = layout?.imageSize ?? geometry.size
                    let ratio = min(min(available.width,geometry.size.width) / CGFloat(original.width),
                                    min(available.height,geometry.size.height) / CGFloat(original.height))
                    let size = CGSize(width:CGFloat(original.width)*ratio,height:CGFloat(original.height)*ratio)
                    let image = NSImage(cgImage:original,size:NSSize(width:original.width,height:original.height))
                    ZStack(alignment:.topLeading) {
                        ImageArtwork(image:image,marks:state.marks + ((start != nil && end != nil && tool != .crop && tool != .text) ? [ImageMark(tool:tool,start:start!,end:end!,text:text,color:color,lineWidth:lineWidth)] : []))
                        if let crop = (tool == .crop && start != nil && end != nil ? imageEditRect(start!,end!) : state.crop) {
                            Rectangle().stroke(.yellow,style:StrokeStyle(lineWidth:2,dash:[6,4]))
                                .frame(width:crop.width*size.width,height:crop.height*size.height)
                                .position(x:crop.midX*size.width,y:crop.midY*size.height)
                        }
                        ImageDrawingSurface(changed: { a,b in
                            start = a; end = b
                        },ended: { a,b in
                            finish(a,b)
                            start = nil; end = nil
                        })
                    }.frame(width:size.width,height:size.height)
                    .position(layout?.imageCenter ?? CGPoint(x:geometry.size.width/2,y:geometry.size.height/2))
                }.background(.black.opacity(0.08))
            } else { Text("Görsel okunamadı.").frame(maxWidth:.infinity,maxHeight:.infinity) }
            HStack {
                if let error { Text(error).foregroundStyle(.red).font(.caption) }
                Spacer()
                Button("Geçmişe kaydet") { perform(saveOnly:true) }.disabled(original == nil)
                Button("Görseli kopyala") { handle(.copyAndClose) }.keyboardShortcut(.defaultAction).disabled(original == nil)
                    .help("Görseli kopyala, geçmişe kaydet ve Pano’yu kapat (⌘C veya Enter)")
            }.frame(height:CaptureLayout.toolbar)
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}
