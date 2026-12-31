import SwiftData
import SwiftUI

/// El espacio de los dos: pendientes juntos, lo que habéis visto juntos y los libros del otro.
struct NosotrosView: View {
    @Environment(PairStore.self) private var pair
    @Query private var entries: [Entry]
    @State private var adding: MediaKind?
    @State private var isCreating = false
    @State private var showsSettings = false
    @State private var link: InviteLink?
    @State private var asksForLink = false
    @State private var pastedLink = ""

    private struct InviteLink: Identifiable {
        let url: URL
        var id: URL { url }
    }

    var body: some View {
        NavigationStack {
            Group {
                if let state = pair.state { space(state) } else { intro }
            }
            .navigationTitle("Nosotros")
            .navigationDestination(for: Entry.self) { EntryDetailView(entry: $0) }
            .navigationDestination(for: SharedTitle.self) { SharedTitleView(id: $0.id) }
        }
        .task { await pair.recover() }
        .sheet(isPresented: $isCreating) { CreatePairView() }
        .sheet(isPresented: $showsSettings) { PairSettingsView() }
        .sheet(item: $link) { ShareSheet(items: [$0.url]).presentationDetents([.medium, .large]) }
        .sheet(item: $adding) { kind in
            AddEntryView(kind: kind, onShare: { pair.add($0) }, isShared: { pair.title(for: $0) != nil })
        }
        .alert("Pega la invitación", isPresented: $asksForLink) {
            TextField("https://www.icloud.com/…", text: $pastedLink).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button("Abrir") {
                let text = pastedLink
                pastedLink = ""
                Task { await pair.open(link: text) }
            }
            Button("Cancelar", role: .cancel) { pastedLink = "" }
        } message: {
            Text("Si al tocar el enlace no se abre la app, cópialo y pégalo aquí.")
        }
    }

    // MARK: Sin espacio

    private var intro: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 16) {
                    IntroRow(symbol: "bookmark", title: "Pendientes juntos", text: "Una lista de pelis y series en la que añadís los dos.")
                    IntroRow(symbol: "popcorn", title: "La vimos juntos", text: "Se apunta en las dos bibliotecas y cada uno pone su nota.")
                    IntroRow(symbol: "book", title: "Libros sin destripes", text: "Ves qué está leyendo, y las notas salen cuando habéis acabado los dos.")
                }
                .padding(.vertical, 6)
            } footer: {
                Text("Cada uno sigue con su biblioteca, sus notas y sus fechas. Va por iCloud, sin cuentas ni contraseñas nuevas.")
            }
            Section {
                Button("Crear nuestro espacio", systemImage: "heart") { isCreating = true }
                Button("Tengo una invitación", systemImage: "link") { asksForLink = true }
            }
            .disabled(pair.isWorking)
        }
        .overlay(alignment: .bottom) { if pair.isWorking { ProgressView().padding() } }
    }

    // MARK: Con espacio

    private func space(_ state: PairState) -> some View {
        let library = PairLibrary(entries)
        let comparisons = BookComparison.all(entries, pair.books)
        let shared = Set(comparisons.map(\.reading.id))
        let theirs = state.readings(of: state.role.other).filter { !$0.isFinished && !shared.contains($0.id) }
        let current = comparisons.filter { if case .bothFinished = $0.stage { false } else { true } }
        let finished = comparisons.filter { if case .bothFinished = $0.stage { true } else { false } }
            .sorted { $0.entry.sortDate > $1.entry.sortDate }
        return List {
            if let error = pair.syncError {
                Section { Label(error, systemImage: "exclamationmark.icloud").foregroundStyle(.secondary) }
            }
            // Solo puede invitar quien creó el espacio.
            if !pair.hasPartner, state.role == .owner { inviteSection }

            Section("Pendientes juntos") {
                if state.pendingTitles.isEmpty {
                    Text("Añade con el botón + lo que queráis ver.").foregroundStyle(.secondary)
                }
                ForEach(state.pendingTitles) { title in
                    NavigationLink(value: title) { SharedTitleRow(title: title, caption: addedBy(title, state)) }
                        .swipeActions {
                            Button("Quitar", systemImage: "trash", role: .destructive) { pair.remove(title) }
                        }
                }
            }

            if !current.isEmpty || !theirs.isEmpty {
                Section("Leyendo") {
                    ForEach(current) { BookComparisonLink(comparison: $0) }
                    ForEach(theirs) { PartnerReadingRow(reading: $0) }
                }
            }

            if !state.watchedTitles.isEmpty {
                Section("Vistas juntos") {
                    ForEach(state.watchedTitles) { title in
                        NavigationLink(value: title) {
                            SharedTitleRow(
                                title: title,
                                caption: title.watchedAt.map(Format.date),
                                scores: (library.entry(for: title)?.rating, state.score(of: state.role.other, titleID: title.id))
                            )
                        }
                    }
                }
            }

            if !finished.isEmpty {
                Section("Leídos por los dos") {
                    ForEach(finished) { BookComparisonLink(comparison: $0) }
                }
            }
        }
        .refreshable { await pair.refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Opciones de Nosotros", systemImage: "person.2") { showsSettings = true }
            }
            ToolbarItem(placement: .primaryAction) {
                AddMenu(kinds: LibrarySection.screen.kinds) { adding = $0 }
            }
        }
    }

    private var inviteSection: some View {
        Section {
            Button {
                Task { if let url = await pair.inviteURL() { link = InviteLink(url: url) } }
            } label: {
                HStack {
                    Label("Enviar la invitación", systemImage: "square.and.arrow.up")
                    Spacer()
                    if pair.isWorking { ProgressView() }
                }
            }
            .disabled(pair.isWorking)
        } header: {
            Text("Falta tu pareja")
        } footer: {
            Text("El enlace solo sirve para una persona, que necesita la app instalada e iCloud. Mientras, ya puedes ir llenando la lista.")
        }
    }

    private func addedBy(_ title: SharedTitle, _ state: PairState) -> String? {
        if title.addedBy == state.role { return "La añadiste tú" }
        return state.partnerName.map { "La añadió \($0)" }
    }
}

private struct IntroRow: View {
    let symbol: String
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.tint).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SharedTitleRow: View {
    let title: SharedTitle
    let caption: String?
    var scores: (mine: Int?, theirs: Int?)?
    @Environment(PairStore.self) private var pair

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: title.coverURL, kind: title.kind)
            VStack(alignment: .leading, spacing: 3) {
                Text(title.title).font(.headline).lineLimit(2)
                HStack(spacing: 8) {
                    KindLabel(kind: title.kind)
                    if let year = title.year { Text(String(year)).font(.caption).foregroundStyle(.secondary) }
                }
                if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if let scores { ScorePair(mine: scores.mine, theirs: scores.theirs, partner: pair.partnerName) }
        }
        .padding(.vertical, 2)
    }
}

/// Las dos notas, una al lado de la otra.
struct ScorePair: View {
    let mine: Int?
    let theirs: Int?
    let partner: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            column("Tú", mine)
            column(partner, theirs)
        }
    }

    private func column(_ name: String, _ score: Int?) -> some View {
        VStack(spacing: 2) {
            if let score {
                ScoreBadge(score: score)
            } else {
                Text("–").foregroundStyle(.secondary).frame(width: 30, height: 30).accessibilityLabel("Sin nota")
            }
            Text(name).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: 52)
        .accessibilityElement(children: .combine)
    }
}

/// Un libro que tenéis los dos. Lleva a tu ficha.
private struct BookComparisonLink: View {
    let comparison: BookComparison
    @Environment(PairStore.self) private var pair

    var body: some View {
        NavigationLink(value: comparison.entry) {
            HStack(spacing: 12) {
                CoverImage(url: comparison.entry.coverURL ?? comparison.reading.coverURL, kind: .book)
                VStack(alignment: .leading, spacing: 3) {
                    Text(comparison.entry.title).font(.headline).lineLimit(2)
                    if !comparison.entry.creator.isEmpty {
                        Text(comparison.entry.creator).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let text = comparison.text(partner: pair.partnerName) {
                        Text(text).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 0)
                if case .bothFinished(let mine, let theirs) = comparison.stage {
                    ScorePair(mine: mine, theirs: theirs, partner: pair.partnerName)
                }
            }
            .padding(.vertical, 2)
        }
    }
}

extension BookComparison {
    /// Por dónde vais. Con los dos acabados ya hablan las notas.
    func text(partner: String) -> String? {
        switch stage {
        case .bothReading:
            let pages = [entry.progress.map { "tú por la \($0)" }, reading.progress.map { "\(partner) por la \($0)" }].compactMap { $0 }
            return pages.isEmpty ? "Lo estáis leyendo los dos" : "Lo leéis los dos: " + pages.joined(separator: ", ")
        case .theyFinished: return "\(partner) ya lo ha terminado. Veréis las notas cuando lo acabes."
        case .youFinished: return "\(partner) lo está leyendo. Verá tu nota cuando lo acabe."
        case .bothFinished: return nil
        }
    }
}

/// Lo que lee la otra persona y tú no.
private struct PartnerReadingRow: View {
    let reading: SharedReading
    @Environment(PairStore.self) private var pair

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(url: reading.coverURL, kind: .book)
            VStack(alignment: .leading, spacing: 3) {
                Text(reading.title).font(.headline).lineLimit(2)
                if !reading.author.isEmpty {
                    Text(reading.author).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
                Text(progress).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private var progress: String {
        guard let page = reading.progress else { return "Lo está leyendo \(pair.partnerName)" }
        return "\(pair.partnerName) va por la página \(page)" + (reading.length.map { " de \($0)" } ?? "")
    }
}

/// Hoja de compartir del sistema. `ShareLink` no vale: el enlace se pide a iCloud al tocar el botón.
private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

#Preview("Con pareja") {
    NosotrosView().environment(PairStore.preview).environment(FinishCelebration()).modelContainer(AppDatabase.preview)
}

#Preview("Sin espacio") {
    NosotrosView().environment(PairStore(context: AppDatabase.preview.mainContext, file: nil)).modelContainer(AppDatabase.preview)
}
