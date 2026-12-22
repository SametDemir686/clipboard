import Foundation
import Vision

enum ImageText {
    static func recognize(_ png: Data) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.preferBackgroundProcessing = true
        let supported = try request.supportedRecognitionLanguages()
        let languages = ["tr-TR", "en-US"].filter { supported.contains($0) }
        if !languages.isEmpty { request.recognitionLanguages = languages }
        try VNImageRequestHandler(data:png,options:[:]).perform([request])
        return (request.results ?? []).compactMap {
            $0.topCandidates(1).first?.string
        }.joined(separator:"\n").trimmingCharacters(in:.whitespacesAndNewlines)
    }

    // Open a separate connection on the background executor and release each
    // image before the next one. Never hold a transaction while Vision runs.
    static func index(_ row: Row, directory: URL) async throws -> String {
        try await Task.detached(priority:.utility) {
            try autoreleasepool {
                let history = try History(at:directory)
                guard let png = try history.clip(row.id).png else { throw Problem("Görsel okunamadı.") }
                let text = try recognize(png)
                try history.saveRecognizedText(text,for:row)
                return text
            }
        }.value
    }
}
