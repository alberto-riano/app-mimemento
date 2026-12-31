import SwiftData
import SwiftUI

/// Ficha de algo de la lista conjunta.
struct SharedTitleView: View {
    let id: String
    @Environment(PairStore.self) private var pair
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(FinishCelebration.self) private var celebration: FinishCelebration?
    @Query private var entries: [Entry]
    /// Copia suelta para enseñar la ficha con las mismas vistas que la biblioteca. No se guarda.
    @State private var card: Entry?
    @State private var date = Date.now
    @State private var rating: Int?
    @State private var confirmsRemove = false

    var body: some View {
        Form {
            if let state = pair.state, let title = state.title(id: id) {
                let mine = PairLibrary(entries).entry(for: title)
                if let card {
                    Section {
                        EntryHeader(entry: card)
                        if !title.synopsis.isEmpty { Text(title.synopsis).font(.subheadline).foregroundStyle(.secondary) }
                    }
                }
                if let watchedAt = title.watchedAt {
                    watched(title, on: watchedAt, mine: mine, theirs: state.score(of: state.role.other, titleID: id))
                } else {
                    if let card { WatchSection(entry: card) }
                    if pair.hasPartner { watchForm(title) }
                }
                Section {
                    if title.watchedAt != nil {
                        Button("Volver a pendientes") { withAnimation { pair.markPending(title) } }
                    }
                    Button("Quitar de la lista", role: .destructive) { confirmsRemove = true }
                } footer: {
                    Text("Se cambia para los dos. Lo que esté apuntado en vuestras bibliotecas se queda.")
                }
                .confirmationDialog("¿Quitar «\(title.title)» de la lista?", isPresented: $confirmsRemove, titleVisibility: .visible) {
                    Button("Quitar", role: .destructive) {
                        dismiss()
                        pair.remove(title)
                    }
                }
            } else {
                ContentUnavailableView("Ya no está en la lista", systemImage: "bookmark.slash")
            }
        }
        .navigationTitle(pair.state?.title(id: id)?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            guard card == nil, let title = pair.state?.title(id: id) else { return }
            card = title.makeEntry()
            rating = pair.entry(for: title)?.rating
        }
    }

    private func watchForm(_ title: SharedTitle) -> some View {
        Section {
            DatePicker("Cuándo", selection: $date, in: ...Date.now, displayedComponents: .date)
            VStack(alignment: .leading, spacing: 8) {
                Text("Tu nota (opcional)")
                RatingControl(rating: $rating)
            }
            Button(title.kind.togetherTitle, systemImage: "checkmark.circle.fill") {
                let entry = withAnimation { pair.markWatched(title, on: date, rating: rating) }
                if let entry { celebration?.celebrate(entry) }
            }
            .bold()
        } footer: {
            Text("Se apunta en tu biblioteca y en la de \(pair.partnerName), que pondrá su nota.")
        }
    }

    @ViewBuilder
    private func watched(_ title: SharedTitle, on date: Date, mine: Entry?, theirs: Int?) -> some View {
        Section("Vista juntos") {
            LabeledContent("Cuándo", value: Format.date(date))
            if let mine {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Tu nota")
                    RatingControl(rating: Binding { mine.rating } set: { score in
                        mine.rate(score)
                        try? context.save()
                        pair.publish()
                    })
                }
            }
            LabeledContent("Nota de \(pair.partnerName)") {
                if let theirs { ScoreBadge(score: theirs) } else { Text("Todavía no la ha puesto") }
            }
            if let mine { NavigationLink("Ver en tu biblioteca", value: mine) }
        }
    }
}

extension MediaKind {
    var togetherTitle: String { isLive ? "Lo vimos juntos" : "La vimos juntos" }
}

/// En la ficha de tu biblioteca: qué tiene que ver con «Nosotros». Sin espacio creado no sale.
struct PairSection: View {
    let entry: Entry
    @Environment(PairStore.self) private var pair: PairStore?

    var body: some View {
        if let pair, let state = pair.state {
            if entry.kind == .book {
                if let reading = pair.books.reading(for: entry) {
                    Section("Nosotros") { book(BookComparison(entry, reading), pair) }
                }
            } else {
                Section("Nosotros") { screen(pair.title(for: entry), pair, state) }
            }
        }
    }

    @ViewBuilder
    private func book(_ comparison: BookComparison, _ pair: PairStore) -> some View {
        if case .bothFinished(_, let theirs) = comparison.stage {
            LabeledContent("Nota de \(pair.partnerName)") {
                if let theirs { ScoreBadge(score: theirs) } else { Text("Sin nota") }
            }
        } else if entry.status == .inProgress || entry.status == .finished {
            Text(comparison.text(partner: pair.partnerName) ?? "").foregroundStyle(.secondary)
        } else {
            Text(comparison.reading.isFinished ? "\(pair.partnerName) ya lo ha leído." : "\(pair.partnerName) lo está leyendo.")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func screen(_ title: SharedTitle?, _ pair: PairStore, _ state: PairState) -> some View {
        if let title, let watchedAt = title.watchedAt {
            LabeledContent("Vista juntos", value: Format.date(watchedAt))
            LabeledContent("Nota de \(pair.partnerName)") {
                if let score = state.score(of: state.role.other, titleID: title.id) { ScoreBadge(score: score) } else { Text("Todavía no la ha puesto") }
            }
        } else {
            if title != nil {
                Label("En vuestra lista de pendientes", systemImage: "bookmark.fill").foregroundStyle(.secondary)
            } else if entry.status != .finished {
                Button("Añadir a pendientes juntos", systemImage: "bookmark") { withAnimation { pair.add(entry) } }
            }
            if pair.hasPartner {
                Button(entry.kind.togetherTitle, systemImage: "checkmark.circle") {
                    withAnimation { pair.markWatched(entry, on: entry.finishedAt ?? .now) }
                }
            }
        }
    }
}
