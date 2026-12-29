import SwiftUI

/// Al terminar una obra: se ve la portada, el libro o la caja se cierra y vuelve a su hueco del estante. Se salta con un toque.
struct CelebrationView: View {
    let party: FinishCelebration.Party
    let onEnd: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(ShelfStyle.defaultsKey) private var style = ShelfStyle.automatic
    private let palette = CoverPalette.shared
    @State private var image: UIImage?
    @State private var stage = Stage.hidden
    /// Cuándo entró en su hueco.
    @State private var shelvedAt: Date?

    private enum Stage { case hidden, cover, closed, shelved }

    private var book: SpineBook { party.book }

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let coverHeight = min(size.height * 0.42, size.width * 0.6 * 1.5)
            let coverSize = CGSize(width: coverHeight / 1.5, height: coverHeight)
            let scale = coverHeight / book.height
            let boardTop = size.height * 0.8
            let gap = CGPoint(x: size.width / 2 + book.thickness / 2, y: boardTop - book.height / 2)
            let turned = stage == .hidden || stage == .cover || reduceMotion

            ZStack {
                Theme.shelf(style).back.ignoresSafeArea()

                shelf(width: size.width).position(x: size.width / 2, y: boardTop - Self.shelfHeight / 2 + ShelfBoard.height)

                TurningBook(book: book, color: palette.color(for: book), image: image, scale: scale, coverSize: coverSize, turn: turned ? 1 : 0)
                    .shadow(color: .black.opacity(stage == .shelved ? 0 : 0.4), radius: 14, y: 10)
                    .modifier(HingePlacement(
                        hinge: turned
                            ? CGPoint(x: (size.width - coverSize.width) / 2, y: size.height * 0.45)
                            : CGPoint(x: gap.x, y: gap.y - (stage == .shelved ? 0 : book.height * 0.75)),
                        scale: turned ? (stage == .hidden && !reduceMotion ? 0.7 : 1) : 1 / scale,
                        spineWidth: book.thickness * scale,
                        coverWidth: coverSize.width
                    ))

                if let shelvedAt {
                    ConfettiBurst(start: shelvedAt, origin: CGPoint(x: size.width / 2, y: boardTop - book.height), color: palette.color(for: book).color)
                }

                caption
                    .padding(.horizontal, 28)
                    .frame(maxWidth: .infinity)
                    .position(x: size.width / 2, y: size.height * 0.12)
            }
        }
        .opacity(stage == .hidden ? 0 : 1)
        .contentShape(.rect)
        .onTapGesture(perform: onEnd)
        .sensoryFeedback(trigger: stage) { _, new in
            switch new {
            case .cover: .success
            case .shelved: .impact(weight: .heavy)
            default: nil
            }
        }
        .task { await run() }
        .task { await palette.load(book.coverURL) }
        .task {
            if let url = book.coverURL, let data = await palette.cover(url) {
                image = await UIImage(data: data)?.byPreparingForDisplay()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(headline) \(book.title)")
        .accessibilityHint("Toca para cerrar")
        .accessibilityAddTraits([.isModal, .isButton])
        .accessibilityAction(.default, onEnd)
        .accessibilityAction(.escape, onEnd)
    }

    private var headline: String { "¡\(WatchStatus.finished.title(for: book.kind))!" }

    private var caption: some View {
        VStack(spacing: 4) {
            Text(headline).font(.system(.largeTitle, design: book.isCase ? .default : .serif, weight: .bold))
            Text(book.title).font(.headline).lineLimit(2).multilineTextAlignment(.center)
            if let days = book.period?.days(), days > 1 {
                Text("En \(days) días").font(.subheadline).monospacedDigit().opacity(0.8)
            }
        }
        .foregroundStyle(Theme.shelf(style).text)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    private static let shelfHeight: CGFloat = 200

    /// El hueco queda en el centro, con los demás a los lados.
    private func shelf(width: CGFloat) -> some View {
        let half = (party.neighbours.count + 1) / 2
        let side = max((width - book.thickness) / 2 - ShelfRow.spacing, 0)
        return VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: ShelfRow.spacing) {
                spines(party.neighbours.prefix(half)).frame(width: side, alignment: .bottomTrailing)
                Color.clear.frame(width: book.thickness, height: 1)
                spines(party.neighbours.dropFirst(half)).frame(width: side, alignment: .bottomLeading)
            }
            .frame(width: width, height: Self.shelfHeight - ShelfBoard.height, alignment: .bottom)
            .clipped()
            ShelfBoard(colors: Theme.shelf(style))
        }
        .frame(width: width, height: Self.shelfHeight)
    }

    private func spines(_ books: ArraySlice<SpineBook>) -> some View {
        HStack(alignment: .bottom, spacing: ShelfRow.spacing) {
            ForEach(books) { book in
                SpineFace(book: book, color: palette.color(for: book)).task { await palette.load(book.coverURL) }
            }
        }
        .fixedSize()
    }

    private func run() async {
        do {
            withAnimation(.spring(duration: 0.45, bounce: 0.25)) { stage = .cover }
            if reduceMotion {
                try await Task.sleep(for: .seconds(2))
            } else {
                try await Task.sleep(for: .seconds(1.1))
                withAnimation(.spring(duration: 0.7, bounce: 0.1)) { stage = .closed }
                try await Task.sleep(for: .seconds(0.75))
                withAnimation(.easeIn(duration: 0.22)) { stage = .shelved }
                try await Task.sleep(for: .seconds(0.2))
                shelvedAt = .now
                try await Task.sleep(for: .seconds(ConfettiBurst.duration + 0.2))
            }
            onEnd()
        } catch {
            // Se ha saltado con un toque.
        }
    }
}

/// Papelitos que saltan del hueco cuando entra el libro.
private struct ConfettiBurst: View {
    let start: Date
    let origin: CGPoint
    let color: Color

    static let duration = 1.4

    var body: some View {
        TimelineView(.animation) { timeline in
            let elapsed = min(max(timeline.date.timeIntervalSince(start) / Self.duration, 0), 1)
            // Salen deprisa y se van frenando.
            burst(1 - (1 - elapsed) * (1 - elapsed))
        }
        .allowsHitTesting(false)
    }

    private static func noise(_ seed: Int) -> Double {
        let value = sin(Double(seed) * 12.9898) * 43758.5453
        return value - value.rounded(.down)
    }

    private func burst(_ progress: Double) -> some View {
        Canvas { context, _ in
            for index in 0..<36 {
                // Reparto en abanico, siempre el mismo pero sin que se vea regular.
                let spread = Self.noise(index)
                let speed = 130 + 220 * Self.noise(index + 100)
                let angle = Double.pi * (1.12 + 0.76 * spread)
                let x = origin.x + cos(angle) * speed * progress
                let y = origin.y + sin(angle) * speed * progress * 1.3 + 260 * progress * progress
                var piece = context
                piece.opacity = min((1 - progress) * 2, 1)
                piece.translateBy(x: x, y: y)
                piece.rotate(by: .degrees(Double(index * 47) + progress * 540))
                let paint: Color = [color, Color(.sRGB, red: 0.9, green: 0.7, blue: 0.27), .white][index % 3]
                piece.fill(Path(CGRect(x: -4, y: -2.5, width: 8, height: 5)), with: .color(paint))
            }
        }
    }
}

#Preview {
    let books = Entry.sampleBooks.map(SpineBook.init)
    CelebrationView(party: .init(book: books[2], neighbours: Array(books.dropFirst(3)))) {}
}
