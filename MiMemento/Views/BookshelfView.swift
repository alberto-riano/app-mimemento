import SwiftUI

/// Los libros de canto en sus estantes. Al tocar uno sale del estante, gira y enseña la portada.
struct BookshelfView: View {
    let sections: [(status: WatchStatus, entries: [Entry])]
    @State private var palette = CoverPalette()
    @State private var frames = SpineFrames()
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
                            ForEach(ShelfRow.rows(section.entries.map(SpineBook.init), width: width)) { shelf($0) }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .accessibilityHidden(selected != nil)

                if let entry = selected {
                    let book = SpineBook(entry)
                    OpenBookView(book: book, entry: entry, color: palette.color(for: book), origin: frames.byID[book.id]) {
                        selectedID = nil
                    }
                    .id(book.id)
                }
            }
            .coordinateSpace(.named(Self.space))
        }
        .background { Theme.shelfBack.ignoresSafeArea() }
        .sensoryFeedback(.impact(weight: .light), trigger: selectedID)
        .onChange(of: selected == nil) { _, isGone in
            // El libro abierto se ha borrado o ya no entra en la búsqueda.
            if isGone { selectedID = nil }
        }
    }

    private func header(_ status: WatchStatus, count: Int) -> some View {
        HStack {
            Text(status.sectionTitle).font(.system(.headline, design: .serif))
            Spacer()
            Text("\(count)").font(.subheadline).monospacedDigit()
        }
        .foregroundStyle(Theme.shelfText)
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
            ShelfBoard()
        }
    }

    private func spine(_ book: SpineBook) -> some View {
        let color = palette.color(for: book)
        return Button {
            if selectedID == nil { selectedID = book.id }
        } label: {
            SpineFace(book: book, color: color).animation(.easeIn(duration: 0.3), value: color)
        }
        .buttonStyle(.plain)
        .opacity(selectedID == book.id ? 0 : 1)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.space)) } action: { frames.byID[book.id] = $0 }
        .task(id: book.coverURL) { await palette.load(book.coverURL) }
        .accessibilityLabel(book.author.isEmpty ? book.title : "\(book.title), de \(book.author)")
        .accessibilityHint("Saca el libro del estante")
    }
}

/// Dónde está cada lomo. No es observable a propósito: cambia en cada paso del scroll y solo se lee al sacar o guardar un libro.
private final class SpineFrames {
    var byID: [UUID: CGRect] = [:]
}

private struct ShelfBoard: View {
    var body: some View {
        Rectangle()
            .fill(LinearGradient(colors: [Theme.shelfTop, Theme.shelfEdge], startPoint: .top, endPoint: .bottom))
            .frame(height: 13)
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
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var stage = Stage.shelved
    @State private var isClosing = false
    @State private var image: UIImage?

    private enum Stage { case shelved, pulled, open }

    /// Dónde va la arista entre el lomo y la portada, y a qué tamaño.
    private struct Placement {
        var hinge: CGPoint
        var scale: CGFloat
    }

    var body: some View {
        GeometryReader { proxy in
            let coverHeight = max(min(proxy.size.height * 0.6, proxy.size.width * 0.62 * 1.5), 1)
            let coverSize = CGSize(width: coverHeight / 1.5, height: coverHeight)
            let scale = coverHeight / book.height
            let spineWidth = book.thickness * scale
            let place = placement(in: proxy.size, coverSize: coverSize, scale: scale)
            let isOpen = stage == .open

            ZStack {
                Color.black.opacity(isOpen ? 0.65 : 0)
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)

                TurningBook(book: book, color: color, image: image, scale: scale, coverSize: coverSize, turn: isOpen || reduceMotion ? 1 : 0)
                    .shadow(color: .black.opacity(stage == .shelved ? 0 : 0.45), radius: 14, y: 10)
                    .scaleEffect(place.scale, anchor: UnitPoint(x: spineWidth / (spineWidth + coverSize.width), y: 0.5))
                    .position(x: place.hinge.x + (coverSize.width - spineWidth) / 2, y: place.hinge.y)
                    .opacity(reduceMotion && !isOpen ? 0 : 1)
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)

                caption
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 24)
                    .position(x: proxy.size.width / 2, y: proxy.size.height * 0.85)
                    .opacity(isOpen ? 1 : 0)
                    .disabled(!isOpen)
            }
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear(perform: open)
        .task(id: book.coverURL) {
            guard let url = book.coverURL, let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            image = await UIImage(data: data)?.byPreparingForDisplay()
        }
    }

    private var caption: some View {
        VStack(spacing: 10) {
            VStack(spacing: 2) {
                Text(book.title).font(.system(.title3, design: .serif, weight: .semibold)).lineLimit(2)
                if !book.author.isEmpty {
                    Text(book.author).font(.subheadline).opacity(0.8).lineLimit(1)
                }
            }
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            HStack(spacing: 12) {
                if let rating = book.rating { ScoreBadge(score: rating) }
                NavigationLink("Ver ficha", value: entry).buttonStyle(.borderedProminent)
                Button("Guardar en el estante", systemImage: "xmark", action: close)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.bordered)
                    .tint(.white)
            }
        }
    }

    private func placement(in size: CGSize, coverSize: CGSize, scale: CGFloat) -> Placement {
        let centered = Placement(hinge: CGPoint(x: (size.width - coverSize.width) / 2, y: size.height * 0.4), scale: 1)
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
