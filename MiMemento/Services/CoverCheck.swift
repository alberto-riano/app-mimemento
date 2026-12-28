import Foundation
import ImageIO
import Vision

/// Descarta las imágenes de Open Library que no son portadas. Las suben voluntarios, y a veces son capturas de pantalla.
enum CoverCheck {
    static func isCover(_ data: Data, title: String) async -> Bool {
        await Task.detached(priority: .utility) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  hasCoverShape(width: image.width, height: image.height)
            else { return false }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["es-ES", "en-US"]
            // Si no se puede leer el texto, la forma ya es válida.
            try? VNImageRequestHandler(cgImage: image).perform([request])
            let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
            return !looksLikeScreenshot(lines, title: title)
        }.value
    }

    /// Más alta que ancha, sin llegar a la proporción de una pantalla de móvil, y con un tamaño que se pueda ver.
    static func hasCoverShape(width: Int, height: Int) -> Bool {
        guard width >= 100, height > 0 else { return false }
        return (0.52...1.02).contains(Double(width) / Double(height))
    }

    /// Texto de navegador o de buscador que no pinta nada en una portada.
    static func looksLikeScreenshot(_ lines: [String], title: String) -> Bool {
        let text = LibraryService.normalize(lines.joined(separator: "\n"))
        let title = LibraryService.normalize(title)
        return ["google", "http", "www."].contains { text.contains($0) && !title.contains($0) }
    }
}
