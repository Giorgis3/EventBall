import SwiftUI
import UIKit

/// Turns the long report page into a file for the share sheet: a one-page PDF or a PNG image.
enum ReportExport {
    enum Format { case pdf, image }

    /// Width of the shared page in points (an iPhone screen), so it reads like the app.
    static let pageWidth: CGFloat = 390

    enum ExportError: LocalizedError {
        case renderFailed
        var errorDescription: String? { "The report could not be drawn." }
    }

    /// Draws `view` and writes it to a temporary file named `name`.pdf / .png.
    static func write<V: View>(_ view: V, as format: Format, name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("EventBallReport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: pageWidth, height: nil)

        switch format {
        case .pdf:
            let url = folder.appendingPathComponent("\(name).pdf")
            var written = false
            renderer.render { size, draw in
                var box = CGRect(origin: .zero, size: size)
                guard let pdf = CGContext(url as CFURL, mediaBox: &box, nil) else { return }
                pdf.beginPDFPage(nil)
                draw(pdf)
                pdf.endPDFPage()
                pdf.closePDF()
                written = true
            }
            guard written else { throw ExportError.renderFailed }
            return url

        case .image:
            renderer.scale = 2
            guard let data = renderer.uiImage?.pngData() else { throw ExportError.renderFailed }
            let url = folder.appendingPathComponent("\(name).png")
            try data.write(to: url, options: .atomic)
            return url
        }
    }
}
