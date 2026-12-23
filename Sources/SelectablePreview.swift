import SwiftUI
import VisionKit

// Detail is keyed by clip and panel session. Leave the native views intact
// when SwiftUI refreshes the copy button during a drag.
struct SelectablePreviewText: NSViewRepresentable {
    let text: String
    let model: Model
    let id: UUID

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = PreviewTextView(text:text,model:model,id:id)
        return scroll
    }
    func updateNSView(_ scroll: NSScrollView, context: Context) {}
    static func dismantleNSView(_ scroll: NSScrollView, coordinator: ()) {
        (scroll.documentView as? PreviewTextView)?.delegate = nil
    }
}

final class PreviewTextView: NSTextView, NSTextViewDelegate {
    private weak var model: Model?
    private var clipID: UUID?
    override var mouseDownCanMoveWindow: Bool { false }

    convenience init(text: String, model: Model, id: UUID) {
        self.init(frame:NSRect(x:0,y:0,width:300,height:182))
        self.model = model
        clipID = id
        isEditable = false
        isSelectable = true
        isRichText = false
        allowsUndo = false
        setAccessibilityLabel("Önizleme metni")
        drawsBackground = false
        font = .systemFont(ofSize:14)
        textColor = .labelColor
        textContainerInset = NSSize(width:8,height:10)
        isHorizontallyResizable = false
        isVerticallyResizable = true
        autoresizingMask = [.width]
        maxSize = NSSize(width:CGFloat.greatestFiniteMagnitude,height:CGFloat.greatestFiniteMagnitude)
        textContainer?.containerSize = maxSize
        textContainer?.widthTracksTextView = true
        string = text
        delegate = self
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard let clipID else { return }
        let value = string as NSString
        let parts = selectedRanges.map { value.substring(with:$0.rangeValue) }
        model?.selectPreviewText(parts.joined(separator:"\n"),for:clipID)
    }
    override func copy(_ sender: Any?) {
        guard let clipID, selectedRange().length > 0 else { return }
        model?.copyPreviewText(clipID)
    }
}

struct SelectableImage: NSViewRepresentable {
    let clip: Clip
    @ObservedObject var model: Model

    func makeNSView(context: Context) -> ImageScrollView {
        ImageScrollView(clip:clip,model:model)
    }
    func updateNSView(_ view: ImageScrollView, context: Context) {
        if model.imageEditing && view.preview.overlay.hasActiveTextSelection {
            view.preview.overlay.resetSelection()
        }
        view.update(expanded:model.imageExpanded,zoom:model.imageZoom)
    }
    static func dismantleNSView(_ view: ImageScrollView, coordinator: ()) {
        view.preview.stop()
    }
}

// Keep the short axis centered, even when only one axis needs scrolling.
private final class CenteredImageClip: NSClipView {
    override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
        var rect = super.constrainBoundsRect(proposedBounds)
        guard let doc = documentView else { return rect }
        if rect.width > doc.frame.width { rect.origin.x = doc.frame.midX - rect.width/2 }
        if rect.height > doc.frame.height { rect.origin.y = doc.frame.midY - rect.height/2 }
        return rect
    }
}

final class ImageScrollView: NSScrollView {
    let preview: LiveImageView
    private weak var model: Model?
    private let png: Data?
    private let thumbnail: NSImage?
    private var expanded = false

    init(clip: Clip, model: Model) {
        self.model = model
        png = clip.png
        preview = LiveImageView(clip:clip,model:model)
        thumbnail = preview.image
        super.init(frame:preview.frame)
        contentView = CenteredImageClip(frame:bounds)
        drawsBackground = false
        documentView = preview
        minMagnification = 1
        maxMagnification = Model.maxZoom
        autohidesScrollers = true
        NotificationCenter.default.addObserver(self,selector:#selector(finishZoom),
            name:NSScrollView.didEndLiveMagnifyNotification,object:self)
        fitImage()
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(expanded: Bool, zoom: CGFloat) {
        if self.expanded != expanded {
            self.expanded = expanded
            magnification = 1
            allowsMagnification = expanded
            hasVerticalScroller = expanded
            hasHorizontalScroller = expanded
            // Only decode the original pixels for the large preview.
            preview.image = expanded ? png.flatMap { NSImage(data:$0) } ?? thumbnail : thumbnail
            fitImage()
        }
        if abs(zoom - magnification) > 0.0001 {
            let visible = contentView.bounds
            setMagnification(zoom,centeredAt:NSPoint(x:visible.midX,y:visible.midY))
        }
    }
    override func magnify(with event: NSEvent) {
        super.magnify(with:event)
        finishZoom()
    }
    @objc private func finishZoom() {
        if expanded { model?.zoomImage(to:magnification) }
    }
    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        fitImage()
    }
    private func fitImage() {
        guard let size = preview.image?.size, size.width > 0, size.height > 0,
              bounds.width > 0, bounds.height > 0 else { return }
        let scale = min(bounds.width / size.width,bounds.height / size.height)
        let fit = NSSize(width:size.width * scale,height:size.height * scale)
        guard preview.frame.size != fit else { return }
        preview.setFrameSize(fit)
        preview.overlay.setContentsRectNeedsUpdate()
        let visible = contentView.bounds.size
        contentView.scroll(to:NSPoint(x:(fit.width-visible.width)/2,y:(fit.height-visible.height)/2))
    }
}

final class LiveImageView: NSImageView, ImageAnalysisOverlayViewDelegate {
    let overlay = ImageAnalysisOverlayView(frame:.zero)
    private weak var model: Model?
    private let clipID: UUID
    private var analysisTask: Task<Void,Never>?
    override var mouseDownCanMoveWindow: Bool { false }
    override var intrinsicContentSize: NSSize {
        NSSize(width:NSView.noIntrinsicMetric,height:NSView.noIntrinsicMetric)
    }

    init(clip: Clip, model: Model) {
        self.model = model
        clipID = clip.id
        super.init(frame:NSRect(x:0,y:0,width:300,height:182))
        imageScaling = .scaleProportionallyUpOrDown
        image = clip.thumbnail(700)
        guard ImageAnalyzer.isSupported else { return }
        overlay.frame = bounds
        overlay.autoresizingMask = [.width,.height]
        overlay.trackingImageView = self
        overlay.delegate = self
        overlay.preferredInteractionTypes = .textSelection
        overlay.isSupplementaryInterfaceHidden = true
        addSubview(overlay)

        analysisTask = Task { [weak self] in
            // Skip intermediate previews when navigating quickly with the arrow keys.
            try? await Task.sleep(for:.milliseconds(150))
            guard !Task.isCancelled, let png = clip.png,
                  let source = CGImageSourceCreateWithData(png as CFData,nil),
                  let image = CGImageSourceCreateImageAtIndex(source,0,nil) else { return }
            var config = ImageAnalyzer.Configuration(.text)
            let supported = ImageAnalyzer.supportedTextRecognitionLanguages
            config.locales = ["tr-TR","en-US"].filter { supported.contains($0) }
            let result = try? await ImageAnalyzer().analyze(image,orientation:.up,configuration:config)
            if !Task.isCancelled { self?.overlay.analysis = result }
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    func stop() {
        overlay.delegate = nil
        analysisTask?.cancel()
    }
    func overlayView(_ overlayView: ImageAnalysisOverlayView, shouldBeginAt point: CGPoint,
                     forAnalysisType analysisType: ImageAnalysisOverlayView.InteractionTypes) -> Bool {
        overlayView.hasInteractiveItem(at:point) || overlayView.hasActiveTextSelection
    }
    func textSelectionDidChange(_ overlayView: ImageAnalysisOverlayView) {
        model?.selectPreviewText(overlayView.selectedText,for:clipID)
    }
}
