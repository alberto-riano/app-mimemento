import CoreGraphics
import Foundation
import ImageIO
import Observation

/// Color dominante de cada portada, para pintar los lomos. Los colores se guardan entre arranques, y las portadas solo en memoria, para que al sacar un libro ya esté la suya.
@MainActor
@Observable
final class CoverPalette {
    static let shared = CoverPalette()

    private var colors: [String: SpineColor]
    /// Portadas que tardan o fallan: su lomo ya se enseña con el color de tela y no cambia hasta el próximo arranque.
    private var usesFallback: Set<String> = []
    @ObservationIgnored private var saved: [String: SpineColor]
    @ObservationIgnored private var loading: Set<URL> = []
    @ObservationIgnored private let covers = NSCache<NSURL, NSData>()
    @ObservationIgnored private let defaults: UserDefaults

    private static let key = "coverColors"
    private static let patience = Duration.seconds(1.5)

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([String: SpineColor].self, from: $0) } ?? [:]
        saved = stored
        colors = stored
    }

    func color(for book: SpineBook) -> SpineColor {
        book.coverURL.flatMap { colors[$0.absoluteString] } ?? book.fallbackColor
    }

    /// Si ya se sabe con qué color se queda el lomo.
    func isReady(_ book: SpineBook) -> Bool { book.coverURL.map(isReady) ?? true }

    func isReady(_ url: URL) -> Bool {
        let key = url.absoluteString
        return colors[key] != nil || usesFallback.contains(key)
    }

    /// Calcula el color si aún no se conoce. Si la descarga falla, se reintenta la próxima vez que aparezca el lomo.
    func load(_ url: URL?) async {
        guard let url, saved[url.absoluteString] == nil, loading.insert(url).inserted else { return }
        defer { loading.remove(url) }
        let key = url.absoluteString
        let timeout = Task {
            try await Task.sleep(for: Self.patience)
            usesFallback.insert(key)
        }
        defer { timeout.cancel() }
        let data = await cover(url)
        // El lomo ha salido de la pantalla antes de terminar: se vuelve a pedir cuando aparezca.
        if data == nil, Task.isCancelled { return }
        let color = if let data { await Task.detached(priority: .utility) { Self.dominantColor(of: data) }.value } else { SpineColor?.none }
        guard let color else {
            usesFallback.insert(key)
            return
        }
        store(color, for: key)
    }

    func store(_ color: SpineColor, for key: String) {
        saved[key] = color
        if !usesFallback.contains(key) { colors[key] = color }
        defaults.set(try? JSONEncoder().encode(saved), forKey: Self.key)
    }

    /// Calcula los que falten, de seis en seis.
    func load(all urls: Set<URL>) async {
        var pending = urls.filter { !isReady($0) }.makeIterator()
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<6 {
                if let url = pending.next() { group.addTask { await self.load(url) } }
            }
            while await group.next() != nil {
                if !Task.isCancelled, let url = pending.next() { group.addTask { await self.load(url) } }
            }
        }
    }

    /// Imagen de la portada, de memoria si ya se ha descargado.
    func cover(_ url: URL) async -> Data? {
        if let data = covers.object(forKey: url as NSURL) { return data as Data }
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        covers.setObject(data as NSData, forKey: url as NSURL)
        return data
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
