import SwiftUI

/// Los libros, o las cajas de pelis y series, de canto en sus estantes. Al tocar uno sale del estante, gira y enseña la portada.
/// Al pasar el dedo de lado por los lomos, van asomando.
struct BookshelfView: View {
    let sections: [(status: WatchStatus, entries: [Entry])]
    var sortsByColor = false
    @AppStorage(ShelfStyle.defaultsKey) private var style = ShelfStyle.automatic
    private let palette = CoverPalette.shared
    @State private var frames = SpineFrames()
    @State private var swipe = SpineSwipe()
    @State private var selectedID: UUID?

    private static let space = "bookshelf"
    private static let margin: CGFloat = 18

    private var selected: Entry? {
        guard let selectedID else { return nil }
        return sections.lazy.flatMap(\.entries).first { $0.id == selectedID }
    }

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width - Self.margin * 2
            ZStack {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(sections, id: \.status) { section in
                            header(section.status, count: section.entries.count)
                            ForEach(ShelfRow.rows(arranged(section.entries), width: width)) { shelf($0) }
                        }
                    }
                    .padding(.bottom, 24)
                    .contentShape(.rect)
                    .gesture(SpineSwipeGesture(space: Self.space) {
                        if selectedID == nil { swipe.move(to: $0, frames: frames.byID) }
                    } onEnd: {
                        swipe.end()
                    })
                }
                .modifier(SpineSwipeFeedback(swipe: swipe))
                .accessibilityHidden(selected != nil)

                if let entry = selected {
                    let book = SpineBook(entry)
                    OpenBookView(book: book, entry: entry, color: palette.color(for: book), origin: frames.byID[book.id], palette: palette) {
                        selectedID = nil
                    }
                    .id(book.id)
                }
            }
            .coordinateSpace(.named(Self.space))
        }
        .background { Theme.shelf(style).back.ignoresSafeArea() }
        .animation(.easeInOut(duration: 0.3), value: style)
        .animation(.default, value: isSorted)
        // Los colores de los estantes de más abajo, para que ya estén al llegar y para ordenar por ellos.
        .task(id: covers) {
            while !Task.isCancelled, !covers.allSatisfy(palette.isReady) {
                await palette.load(all: covers)
                // Lo que se estuviera cargando a la vez por otro lado.
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: selectedID)
        .onChange(of: selected == nil) { _, isGone in
            // El libro abierto se ha borrado o ya no entra en la búsqueda.
            if isGone { selectedID = nil }
        }
    }

    private var covers: Set<URL> { Set(sections.flatMap(\.entries).compactMap(\.coverURL)) }

    /// Se ordena por color cuando ya se saben todos, para que los lomos no vayan saltando de sitio.
    private var isSorted: Bool { sortsByColor && covers.allSatisfy(palette.isReady) }

    private func arranged(_ entries: [Entry]) -> [SpineBook] {
        let books = entries.map(SpineBook.init)
        guard isSorted else { return books }
        return books.map { (book: $0, order: palette.color(for: $0).shelfOrder) }.sorted { $0.order < $1.order }.map(\.book)
    }

    private func header(_ status: WatchStatus, count: Int) -> some View {
        HStack {
            Text(status.sectionTitle).font(.system(.headline, design: .serif))
            Spacer()
            Text("\(count)").font(.subheadline).monospacedDigit()
        }
        .foregroundStyle(Theme.shelf(style).text)
        .padding(.horizontal, Self.margin)
        .padding(.top, 18)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }

    private func shelf(_ row: ShelfRow) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: ShelfRow.spacing) {
                ForEach(row.books) { spine($0) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Self.margin)
            .padding(.top, 14)
            .background(alignment: .bottom) {
                // Sombra de los libros en el fondo del mueble.
                LinearGradient(colors: [.clear, .black.opacity(0.22)], startPoint: .top, endPoint: .bottom).frame(height: 60)
            }
            ShelfBoard(colors: Theme.shelf(style))
        }
    }

    private func spine(_ book: SpineBook) -> some View {
        let isReady = palette.isReady(book)
        return Button {
            // Soltar el dedo tras recorrer los lomos no abre ninguno.
            if selectedID == nil, swipe.finger == nil { selectedID = book.id }
        } label: {
            SpineFace(book: book, color: palette.color(for: book))
        }
        .buttonStyle(.plain)
        .modifier(SpineLift(swipe: swipe) { frames.byID[book.id] })
        .opacity(selectedID == book.id ? 0 : 1)
        // El lomo no se enseña hasta saber su color, para que no cambie a la vista.
        .opacity(isReady ? 1 : 0)
        .animation(.easeIn(duration: 0.2), value: isReady)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frames.byID[book.id] = $0 }
        .onDisappear { frames.byID[book.id] = nil }
        .task(id: book.coverURL) { await palette.load(book.coverURL) }
        .accessibilityLabel(book.author.isEmpty ? book.title : "\(book.title), de \(book.author)")
        .accessibilityHint(book.isCase ? "Saca la caja del estante" : "Saca el libro del estante")
    }
}

/// Dónde está cada lomo. No es observable a propósito: cambia en cada paso del scroll y solo se lee al sacar o guardar un libro.
private final class SpineFrames {
    var byID: [UUID: CGRect] = [:]
}

struct ShelfBoard: View {
    let colors: Theme.ShelfColors
    static let height: CGFloat = 13

    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [colors.top, colors.edge], startPoint: .top, endPoint: .bottom))
            .frame(height: Self.height)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.25)).frame(height: 1) }
            .shadow(color: .black.opacity(0.35), radius: 5, y: 5)
    }
}

/// El libro fuera del estante: sube desde su hueco, viene al centro girando y al cerrar hace el camino inverso.
private struct OpenBookView: View {
    let book: SpineBook
    let entry: Entry
    let color: SpineColor
    /// Hueco del libro en el estante.
    let origin: CGRect?
    let palette: CoverPalette
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.topBarHeight) private var topBarHeight
    @State private var stage = Stage.shelved
    @State private var isClosing = false
    @State private var image: UIImage?

    private static let captionHeight: CGFloat = 196

    private enum Stage { case shelved, pulled, open }

    /// Dónde va la arista entre el lomo y la portada, y a qué tamaño.
    private struct Placement {
        var hinge: CGPoint
        var scale: CGFloat
    }

    var body: some View {
        GeometryReader { proxy in
            // Debajo de la portada queda sitio para el título, la nota, las fechas y los botones.
            let coverArea = proxy.size.height - topBarHeight - Self.captionHeight
            let coverHeight = max(min(coverArea - 24, proxy.size.width * 0.62 * 1.5), 1)
            let coverSize = CGSize(width: coverHeight / 1.5, height: coverHeight)
            let scale = coverHeight / book.height
            let spineWidth = book.thickness * scale
            let place = placement(in: CGSize(width: proxy.size.width, height: coverArea), coverSize: coverSize, scale: scale)
            let isOpen = stage == .open

            ZStack {
                Color.black.opacity(isOpen ? 0.75 : 0)
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)

                TurningBook(book: book, color: color, image: image, scale: scale, coverSize: coverSize, turn: isOpen || reduceMotion ? 1 : 0)
                    .shadow(color: .black.opacity(stage == .shelved ? 0 : 0.45), radius: 14, y: 10)
                    .modifier(HingePlacement(hinge: place.hinge, scale: place.scale, spineWidth: spineWidth, coverWidth: coverSize.width))
                    .opacity(reduceMotion && !isOpen ? 0 : 1)
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)

                caption
                    .padding(.horizontal, 24)
                    .frame(width: proxy.size.width, height: Self.captionHeight, alignment: .top)
                    .position(x: proxy.size.width / 2, y: topBarHeight + coverArea + Self.captionHeight / 2)
                    .opacity(isOpen ? 1 : 0)
                    .disabled(!isOpen)
            }
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear(perform: open)
        .task(id: book.coverURL) {
            guard let url = book.coverURL, let data = await palette.cover(url) else { return }
            image = await UIImage(data: data)?.byPreparingForDisplay()
        }
    }

    private var caption: some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(book.title).font(.system(.title3, design: book.isCase ? .default : .serif, weight: .semibold)).lineLimit(2)
                if !book.author.isEmpty {
                    Text(book.author).font(.subheadline).opacity(0.8).lineLimit(1)
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            if book.rating != nil || book.period != nil { reading }
            HStack(spacing: 12) {
                NavigationLink("Ver ficha", value: entry).buttonStyle(.borderedProminent)
                Button("Guardar en el estante", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .tint(.white)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// Tu nota y de cuándo a cuándo lo leíste.
    private var reading: some View {
        HStack(spacing: 14) {
            if let rating = book.rating { ScoreBadge(score: rating) }
            if let period = book.period {
                VStack(alignment: .leading, spacing: 1) {
                    Text(period.summary(for: book.kind)).font(.subheadline.weight(.semibold))
                    if let days = period.days(), days > 1 {
                        Text(period.isOngoing ? "Llevas \(days) días" : "\(days) días").font(.caption).opacity(0.8)
                    }
                }
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background {
            // Desenfocado para que no se lean detrás los títulos de los lomos.
            RoundedRectangle(cornerRadius: 14).fill(.regularMaterial).environment(\.colorScheme, .dark)
        }
        .accessibilityElement(children: .combine)
    }

    private func placement(in size: CGSize, coverSize: CGSize, scale: CGFloat) -> Placement {
        let centered = Placement(hinge: CGPoint(x: (size.width - coverSize.width) / 2, y: topBarHeight + size.height / 2), scale: 1)
        guard let origin, !reduceMotion else { return centered }
        switch stage {
        case .shelved: return Placement(hinge: CGPoint(x: origin.maxX, y: origin.midY), scale: 1 / scale)
        case .pulled: return Placement(hinge: CGPoint(x: origin.maxX + 3, y: origin.midY - book.height * 0.4), scale: 1.12 / scale)
        case .open: return centered
        }
    }

    private func open() {
        // También se llama al volver de la ficha, con el libro ya abierto.
        guard stage == .shelved, !isClosing else { return }
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.2)) { stage = .open }
            return
        }
        withAnimation(.spring(duration: 0.32)) {
            stage = .pulled
        } completion: {
            guard !isClosing else { return }
            withAnimation(.spring(duration: 0.7, bounce: 0.18)) { stage = .open }
        }
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        if reduceMotion {
            withAnimation(.easeOut(duration: 0.2)) { stage = .shelved } completion: { onClose() }
            return
        }
        withAnimation(.spring(duration: 0.5)) {
            stage = .pulled
        } completion: {
            withAnimation(.easeInOut(duration: 0.25)) { stage = .shelved } completion: { onClose() }
        }
    }
}

#Preview {
    NavigationStack {
        BookshelfView(sections: [(.finished, Entry.sampleBooks)])
            .navigationDestination(for: Entry.self) { EntryDetailView(entry: $0) }
    }
    .modelContainer(AppDatabase.preview)
}
