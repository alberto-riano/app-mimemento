import SwiftData
import SwiftUI

/// Lo que te recomienda la gente: quién fue y qué nota le ponen los demás.
struct RecommendationsView: View {
    @Environment(\.modelContext) private var context
    @Environment(FriendsStore.self) private var friends
    @Query private var entries: [Entry]
    @AppStorage("recommendationsOrder") private var order = Recommendations.Order.rating
    @State private var adding: MediaKind?

    var body: some View {
        let all = Recommendations.list(entries, order: order)
        let waiting = all.filter { $0.status == .pending || $0.status == .inProgress }
        let done = all.filter { $0.status == .finished || $0.status == .abandoned }
        NavigationStack {
            List {
                section("Por ver", waiting)
                section("Ya vistas", done)
            }
            .overlay {
                if all.isEmpty {
                    ContentUnavailableView(
                        "Nadie te ha recomendado nada",
                        systemImage: "person.2",
                        description: Text("Apunta con el botón + las pelis y series que te recomienden, y quién fue.")
                    )
                }
            }
            .navigationTitle("Recomendadas")
            .navigationDestination(for: Entry.self) { EntryDetailView(entry: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    NavigationLink { FriendsView() } label: {
                        Label("Amigos", systemImage: friends.requestCount > 0 ? "person.2.badge.plus.fill" : "person.2")
                    }
                    .accessibilityValue(friends.requestCount > 0 ? "\(friends.requestCount) solicitudes" : "")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu("Ordenar", systemImage: "arrow.up.arrow.down") {
                        Picker("Ordenar", selection: $order) {
                            ForEach(Recommendations.Order.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    AddMenu(kinds: LibrarySection.screen.kinds) { adding = $0 }
                }
            }
            .sheet(item: $adding) { AddEntryView(kind: $0, isRecommendation: true) }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ entries: [Entry]) -> some View {
        if !entries.isEmpty {
            Section(title) {
                ForEach(entries) { entry in
                    NavigationLink(value: entry) { RecommendationRow(entry: entry) }
                        .task(id: entry.externalID) {
                            await Recommendations.loadPublicRating(entry)
                            await WatchGuide.shared.load(entry)
                        }
                        .swipeActions {
                            // Solo deja de ser recomendación: la obra sigue en la biblioteca.
                            Button("Quitar", systemImage: "person.2.slash") {
                                entry.recommendedBy = nil
                                try? context.save()
                            }
                            .tint(.orange)
                        }
                }
            }
        }
    }
}

private struct RecommendationRow: View {
    let entry: Entry

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: entry.coverURL, kind: entry.kind, width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title).font(.headline).lineLimit(2)
                if !entry.subtitle.isEmpty {
                    Text(entry.subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                HStack(spacing: 10) {
                    KindLabel(kind: entry.kind)
                    if let name = entry.recommendedBy, !name.isEmpty {
                        Label(name, systemImage: "person.fill").labelStyle(.compact).font(.caption).foregroundStyle(.secondary)
                            .accessibilityLabel("Te la recomendó \(name)")
                    }
                }
                HStack(spacing: 14) {
                    if let rating = entry.publicRating { OthersScore(source: "TMDB", rating: rating) }
                    if !entry.kind.isLive { FilmaffinityLink(title: entry.title) }
                }
                WatchLogos(entry: entry)
            }
            Spacer(minLength: 0)
            if let rating = entry.rating { ScoreBadge(score: rating) }
        }
        .padding(.vertical, 2)
    }
}

/// Icono que abre la búsqueda del título en Filmaffinity.
struct FilmaffinityLink: View {
    let title: String

    var body: some View {
        if !title.isEmpty, let url = Recommendations.filmaffinityURL(title: title) {
            Link(destination: url) {
                Image(systemName: "film")
                    .font(.footnote.weight(.semibold))
                    .padding(7)
                    .background(.tint.opacity(0.14), in: .circle)
                    .contentShape(.circle.inset(by: -6))
            }
                // Dentro de una fila de lista, para que se pueda tocar sin abrir la ficha.
                .buttonStyle(.borderless)
                .accessibilityLabel("Ver en Filmaffinity")
        }
    }
}

/// «TMDB 8,1»
private struct OthersScore: View {
    let source: String
    let rating: Double

    var body: some View {
        HStack(spacing: 3) {
            Text(source).foregroundStyle(.secondary)
            Text(Format.score(rating)).bold().monospacedDigit()
        }
        .font(.caption)
        .lineLimit(1)
        .accessibilityElement(children: .combine)
    }
}

/// En la ficha: quién te la recomendó.
struct RecommendationSection: View {
    @Bindable var entry: Entry

    var body: some View {
        Section("Recomendación") {
            Toggle("Me la han recomendado", systemImage: "person.2", isOn: Binding {
                entry.recommendedBy != nil
            } set: { isOn in
                withAnimation { entry.recommendedBy = isOn ? "" : nil }
            })
            if entry.recommendedBy != nil {
                LabeledField("Quién") {
                    TextField("Opcional", text: Binding { entry.recommendedBy ?? "" } set: { entry.recommendedBy = $0 })
                        .textInputAutocapitalization(.words)
                }
            }
        }
    }
}

#Preview {
    RecommendationsView().environment(AccountStore.shared).environment(PairStore.preview).environment(FriendsStore.shared).modelContainer(AppDatabase.preview)
}
