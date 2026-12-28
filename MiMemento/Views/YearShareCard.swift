import CoreTransferable
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// La imagen del año, en vertical (1080 × 1920) para historias y WhatsApp: las portadas mejor puntuadas de pie en los estantes.
struct YearShareCard: View {
    static let size = CGSize(width: 360, height: 640)
    static let maxCovers = 6

    let title: String
    let counts: String
    let covers: [Cover]
    let figures: [Figure]

    struct Cover: Identifiable {
        let book: SpineBook
        let image: UIImage?
        var id: UUID { book.id }
    }

    struct Figure: Identifiable {
        let value: String
        let name: String
        var id: String { name }
    }

    private var rows: [[Cover]] {
        // Cuatro quedan mejor en dos estantes de dos que en tres y uno.
        let perRow = covers.count == 4 ? 2 : 3
        return stride(from: 0, to: covers.count, by: perRow).map { Array(covers[$0..<min($0 + perRow, covers.count)]) }
    }

    /// Con pocas portadas, más grandes.
    private var coverWidth: CGFloat {
        switch covers.count {
        case 1: 190
        case 2: 140
        case 4: 104
        default: 94
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Text(title)
                .font(.system(size: 50, weight: .bold, design: .serif))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(counts)
                .font(.system(size: 15, weight: .medium))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .opacity(0.85)
                .padding(.top, 4)
            Spacer(minLength: 12)
            VStack(spacing: 28) {
                ForEach(rows, id: \.first?.id) { shelf($0) }
            }
            Spacer(minLength: 12)
            HStack(alignment: .top, spacing: 8) {
                ForEach(figures) { figure in
                    VStack(spacing: 2) {
                        Text(figure.value).font(.system(size: 21, weight: .bold)).monospacedDigit()
                        Text(figure.name).font(.system(size: 11, weight: .medium)).opacity(0.75)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                }
            }
            // El dorado del logo solo se lee sobre fondo oscuro, como el nogal.
            Image("Wordmark")
                .resizable()
                .scaledToFit()
                .frame(width: 124)
                .padding(.top, 12)
        }
        .padding(.horizontal, 24)
        .padding(.top, 36)
        .padding(.bottom, 22)
        .frame(width: Self.size.width, height: Self.size.height)
        .foregroundStyle(Theme.shelfText)
        .background(Theme.shelfBack)
        // La imagen es siempre la de nogal y con el mismo tamaño de letra, sin depender de los ajustes del iPhone.
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    private func shelf(_ covers: [Cover]) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(covers) { cover in
                    CoverFace(book: cover.book, color: cover.book.fallbackColor, image: cover.image, size: CGSize(width: coverWidth, height: coverWidth * 1.5))
                        // En el canto del estante, como una etiqueta: encima de la portada taparía el título.
                        .overlay(alignment: .bottom) {
                            if let rating = cover.book.rating { ScoreBadge(score: rating).offset(y: 21) }
                        }
                }
            }
            .zIndex(1)
            Rectangle().fill(Theme.shelfTop).frame(height: 5)
            Rectangle().fill(Theme.shelfEdge).frame(height: 7)
        }
        .frame(maxWidth: .infinity)
    }
}

extension YearShareCard {
    /// Descarga las portadas y prepara la imagen. Las que fallen salen como tapas de tela con su título.
    @MainActor
    static func render(_ summary: YearSummary) async -> YearImage? {
        let title = summary.scope == .all ? "Mi \(summary.year)" : "\(summary.scope.title) \(summary.year)"
        let (counts, figures) = (summary.countsText, figures(summary))
        let books = summary.highlights(limit: maxCovers).map { SpineBook($0) }
        // Todas a la vez: esperar de una en una alargaría la pantalla con la red lenta.
        let images = await withTaskGroup(of: (UUID, CGImage?).self) { group in
            for book in books {
                guard let url = book.coverURL else { continue }
                let id = book.id
                group.addTask { (id, await loadCover(url)) }
            }
            return await group.reduce(into: [UUID: CGImage]()) { $0[$1.0] = $1.1 }
        }
        guard !Task.isCancelled else { return nil }

        let covers = books.map { Cover(book: $0, image: images[$0.id].map { UIImage(cgImage: $0) }) }
        let renderer = ImageRenderer(content: YearShareCard(title: title, counts: counts, covers: covers, figures: figures))
        renderer.scale = 3
        renderer.isOpaque = true
        guard let image = renderer.uiImage, let png = image.pngData() else { return nil }
        return YearImage(title: title, image: image, png: png)
    }

    private static func figures(_ summary: YearSummary) -> [Figure] {
        let stats = summary.stats
        var figures: [Figure] = []
        if stats.pagesRead > 0 { figures.append(Figure(value: Format.count(stats.pagesRead), name: "páginas")) }
        if stats.movieMinutes > 0 { figures.append(Figure(value: Format.duration(minutes: stats.movieMinutes), name: "de películas")) }
        if let average = stats.averageRating() { figures.append(Figure(value: Format.score(average), name: "nota media")) }
        return figures
    }

    private nonisolated static func loadCover(_ url: URL) async -> CGImage? {
        guard let (data, _) = try? await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 15)) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 900,
        ] as CFDictionary
        return CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, options) }
    }
}

/// La imagen lista para compartir, como PNG.
struct YearImage: Transferable {
    let title: String
    let image: UIImage
    let png: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.png }
            .suggestedFileName { "\($0.title).png" }
    }
}

#Preview {
    YearShareCard(
        title: "Mi 2026", counts: "6 libros",
        covers: Entry.sampleBooks.prefix(6).map { .init(book: SpineBook($0), image: nil) },
        figures: [.init(value: "3.017", name: "páginas"), .init(value: "7,8", name: "nota media")]
    )
}
