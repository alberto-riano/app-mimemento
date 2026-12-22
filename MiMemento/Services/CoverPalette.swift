import CoreGraphics
import Foundation
import ImageIO
import Observation

/// Color dominante de cada portada, para pintar los lomos. Las descargas pasan por la caché de `URLCache.shared`.
@MainActor
@Observable
final class CoverPalette {
    private var colors: [URL: SpineColor] = [:]
    @ObservationIgnored private var loading: Set<URL> = []

    func color(for book: SpineBook) -> SpineColor {
        book.coverURL.flatMap { colors[$0] } ?? book.fallbackColor
    }

    /// Calcula el color si aún no se conoce. Si la descarga falla, se reintenta la próxima vez que aparezca el lomo.
    func load(_ url: URL?) async {
        guard let url, colors[url] == nil, loading.insert(url).inserted else { return }
        defer { loading.remove(url) }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
        let color = await Task.detached(priority: .utility) { Self.dominantColor(of: data) }.value
        if let color { colors[url] = color }
    }

    nonisolated static func dominantColor(of data: Data) -> SpineColor? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 40,
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let (width, height) = (image.width, image.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? SpineColor.dominant(rgba: pixels) : nil
    }
}
