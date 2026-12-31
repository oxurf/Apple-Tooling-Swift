import CoreGraphics
import Foundation
import PDFKit
import Vision

struct PdfPageText {
    /// Path of the PDF relative to the scanned folder.
    let document: String
    /// 1-based.
    let page: Int
    let text: String
    let viaOCR: Bool
}

struct PdfCorpus {
    /// Pages with text, in document then page order.
    var pages: [PdfPageText] = []
    var documents = 0
    var skippedDocuments = 0
    var emptyPages = 0

    var ocrPages: Int { pages.filter(\.viaOCR).count }
}

/// Reads the text of every PDF under a folder, using on-device OCR for pages without it.
enum PdfReader {
    /// A page whose text layer has fewer non-blank characters than this is also run through OCR
    /// (scans often carry a small stamp or page number as real text).
    static let minTextLayerCharacters = 50
    private static let renderScale: CGFloat = 300.0 / 72.0
    private static let maxPixels: CGFloat = 4000

    static func load(folder: String, ocrLanguage: String? = nil) throws -> PdfCorpus {
        let files = try PdfFolder.files(in: folder)
        guard !files.isEmpty else { throw PdfError.message("no PDF files under \(folder)") }

        var corpus = PdfCorpus()
        for (position, file) in files.enumerated() {
            Log.info("[\(position + 1)/\(files.count)] \(file.relativePath)")
            read(file, ocrLanguage: ocrLanguage, into: &corpus)
        }
        guard !corpus.pages.isEmpty else {
            throw PdfError.message("no text found in the PDFs under \(folder)")
        }
        return corpus
    }

    private static func read(_ file: PdfFile, ocrLanguage: String?, into corpus: inout PdfCorpus) {
        guard let document = PDFDocument(url: file.url) else {
            Log.info("warning: skipping \(file.relativePath): not a readable PDF")
            corpus.skippedDocuments += 1
            return
        }
        guard !document.isLocked else {
            Log.info("warning: skipping \(file.relativePath): password-protected")
            corpus.skippedDocuments += 1
            return
        }
        corpus.documents += 1

        for index in 0..<document.pageCount {
            // Rendering pages for OCR allocates large images: release them page by page.
            let result: (text: String, viaOCR: Bool) = autoreleasepool {
                guard let page = document.page(at: index) else { return ("", false) }
                let layer = TextCleaner.tidy(page.string ?? "")
                if layer.filter({ !$0.isWhitespace }).count >= minTextLayerCharacters {
                    return (layer, false)
                }
                do {
                    let recognised = TextCleaner.tidy(
                        try recognizeText(on: page, language: ocrLanguage))
                    return recognised.count > layer.count ? (recognised, true) : (layer, false)
                } catch {
                    Log.info(
                        "warning: OCR failed for \(file.relativePath) page \(index + 1): \(error.localizedDescription)"
                    )
                    return (layer, false)
                }
            }
            if result.text.isEmpty {
                corpus.emptyPages += 1
            } else {
                corpus.pages.append(
                    PdfPageText(
                        document: file.relativePath, page: index + 1, text: result.text,
                        viaOCR: result.viaOCR))
            }
        }
    }

    private static func recognizeText(on page: PDFPage, language: String?) throws -> String {
        guard let image = render(page) else {
            throw PdfError.message("could not render the page")
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        if let language {
            let wanted = language.lowercased()
            let supported = try request.supportedRecognitionLanguages()
            if let match = supported.first(where: {
                $0.lowercased() == wanted || $0.lowercased().hasPrefix(wanted + "-")
            }) {
                request.recognitionLanguages = [match]
                request.automaticallyDetectsLanguage = false
            }
        }
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
    }

    /// The page on a white background, at up to 300 dpi.
    private static func render(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .cropBox)
        let sideways = abs(page.rotation) % 180 == 90
        let width = sideways ? bounds.height : bounds.width
        let height = sideways ? bounds.width : bounds.height
        guard width > 0, height > 0 else { return nil }
        let scale = min(renderScale, maxPixels / max(width, height))

        guard
            let context = CGContext(
                data: nil, width: Int(width * scale), height: Int(height * scale),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .cropBox, to: context)
        return context.makeImage()
    }
}
