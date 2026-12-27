import AppKit
import ImageIO

struct CapturedRegion {
    let png: Data
    let bounds: CGRect

    // Use the PNG dimensions for accuracy even if the first drag sample was late.
    static func bounds(pixels: CGSize, scale: CGFloat, start: CGPoint?, end: CGPoint) -> CGRect {
        let size = CGSize(width:pixels.width / scale,height:pixels.height / scale)
        let leftward = start.map { $0.x > end.x } ?? false
        let upward = start.map { $0.y < end.y } ?? false
        return CGRect(x:leftward ? end.x : end.x - size.width,
                      y:upward ? end.y - size.height : end.y,width:size.width,height:size.height)
    }
}

// Let macOS handle the selection crosshair, multiple displays and Esc.
@MainActor
final class RegionCapture {
    private let process = Process()
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var timer: Timer?
    private var startPoint: CGPoint?
    private var endPoint: CGPoint?

    // screencapture returns a PNG, but no drag direction. Only sample the two
    // endpoints while the native picker is active, without an input event tap.
    private func sampleDrag() {
        if NSEvent.pressedMouseButtons & 1 != 0 {
            if startPoint == nil || endPoint != nil {
                startPoint = NSEvent.mouseLocation
                endPoint = nil
            }
        } else if startPoint != nil && endPoint == nil {
            endPoint = NSEvent.mouseLocation
        }
    }

    private func region(for image: (png: Data, pixels: CGSize)?) -> CapturedRegion? {
        guard let image else { return nil }
        let end = endPoint ?? NSEvent.mouseLocation
        let point = startPoint ?? end
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main
        let rect = CapturedRegion.bounds(pixels:image.pixels,scale:screen?.backingScaleFactor ?? 1,
                                         start:startPoint,end:end)
        return CapturedRegion(png:image.png,bounds:rect)
    }

    func start(completion: @escaping @MainActor (Result<CapturedRegion?,Error>) -> Void) throws {
        let file = directory.appendingPathComponent("selection.png")
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,
                                                attributes:[.posixPermissions:0o700])
        process.executableURL = URL(fileURLWithPath:"/usr/sbin/screencapture")
        process.arguments = ["-i","-s","-x","-d","-t","png",file.path]
        process.terminationHandler = { [weak self,directory] task in
            let result = Result { try Self.readSelection(at:file,status:task.terminationStatus) }
            try? FileManager.default.removeItem(at:directory)
            DispatchQueue.main.async {
                guard let self else { return }
                self.timer?.invalidate()
                completion(result.map(self.region))
            }
        }
        do { try process.run() }
        catch {
            try? FileManager.default.removeItem(at:directory)
            throw error
        }
        let timer = Timer(timeInterval:1.0/60,repeats:true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sampleDrag() }
        }
        self.timer = timer
        RunLoop.main.add(timer,forMode:.common)
    }

    nonisolated static func readSelection(at file: URL, status: Int32) throws -> (png: Data, pixels: CGSize)? {
        // Escape produces no file. The -d flag lets macOS display capture errors.
        guard FileManager.default.fileExists(atPath:file.path) else { return nil }
        let data = try Data(contentsOf:file)
        guard status == 0, let source = CGImageSourceCreateWithData(data as CFData,nil),
              CGImageSourceGetStatusAtIndex(source,0) == .statusComplete,
              let info = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int,
              let height = info[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0 else {
            throw Problem("Ekran görüntüsü okunamadı.")
        }
        return (data,CGSize(width:width,height:height))
    }

    func cancel() {
        timer?.invalidate()
        if process.isRunning { process.terminate() }
        try? FileManager.default.removeItem(at:directory)
    }
}
