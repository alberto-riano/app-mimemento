import SwiftUI

/// Amigos: buscar gente, las solicitudes y a quién sigues. Hace falta una cuenta y un @usuario, los dos opcionales.
struct FriendsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(FriendsStore.self) private var friends
    @State private var query = ""
    @State private var results: [Person]?
    @State private var loadError: String?
    @State private var error: String?

    var body: some View {
        Group {
            if !account.isSignedIn {
                Form {
                    StepHeader(
                        symbol: "person.2.fill", color: .blue, title: "Sigue a tus amigos",
                        text: "Mira qué nota le ponen a lo que leen y ven, al lado de la tuya."
                    )
                    SignInSection(reason: "Hace falta una cuenta y un @usuario, para que os podáis encontrar.")
                }
            } else if friends.profile != nil {
                list
            } else if account.me == nil {
                if let loadError {
                    ContentUnavailableView("No se puede cargar", systemImage: "wifi.exclamationmark", description: Text(loadError))
                } else {
                    ProgressView()
                }
            } else {
                ProfileForm()
            }
        }
        .navigationTitle("Amigos")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
        .task(id: [account.me?.id, friends.profile?.username]) { await load() }
    }

    private var list: some View {
        List {
            if isSearching {
                found
            } else {
                people
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Busca por @usuario o nombre")
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .refreshable { await load() }
        .task(id: query) { await search() }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink { ProfileForm() } label: { Label("Perfil de Amigos", systemImage: "person.crop.circle") }
            }
        }
    }

    private var isSearching: Bool { query.trimmed.count >= 2 }

    @ViewBuilder
    private var found: some View {
        if let results {
            if results.isEmpty {
                ContentUnavailableView("No hay nadie así", systemImage: "magnifyingglass", description: Text("Solo sale quien tiene cuenta y ha elegido un @usuario."))
            }
            ForEach(results) { person in link(person) { FollowButton(person: current(person), perform: run) } }
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var people: some View {
        if let loadError { Section { Label(loadError, systemImage: "wifi.exclamationmark").foregroundStyle(.secondary) } }
        if let people = friends.people {
            if !people.requests.isEmpty {
                Section {
                    ForEach(people.requests) { person in
                        VStack(alignment: .leading, spacing: 10) {
                            PersonLabel(person: person)
                            HStack {
                                Button("Aceptar") { run { try await $0.acceptFollower(person.id) } }.buttonStyle(.borderedProminent)
                                Button("Rechazar") { run { try await $0.removeFollower(person.id) } }.buttonStyle(.bordered)
                                Spacer()
                                Menu("Más", systemImage: "ellipsis") {
                                    Button("Bloquear", systemImage: "hand.raised", role: .destructive) { run { try await $0.block(person.id) } }
                                }
                                .labelStyle(.iconOnly)
                            }
                            .controlSize(.small)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("Quieren seguirte")
                } footer: {
                    Text("Si aceptas, verán lo que compartes: \(sharing). Nunca tus reseñas ni tus fechas.")
                }
            }

            Section("Sigues a") {
                if people.following.isEmpty {
                    Text("Todavía a nadie. Busca arriba a tus amigos por su @usuario o su nombre.").foregroundStyle(.secondary)
                }
                ForEach(people.following) { person in
                    link(person) { if person.following == .requested { Text("Pendiente").font(.caption).foregroundStyle(.secondary) } }
                }
            }

            if !people.followers.isEmpty {
                Section("Te siguen") {
                    ForEach(people.followers) { person in link(person) { FollowButton(person: person, perform: run) } }
                }
            }
        } else if loadError == nil {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    private func link(_ person: Person, @ViewBuilder trailing: () -> some View) -> some View {
        let trailing = trailing()
        return NavigationLink { PersonView(person: person) } label: {
            HStack {
                PersonLabel(person: person)
                Spacer(minLength: 8)
                trailing
            }
        }
    }

    private var sharing: String {
        switch (friends.profile?.sharesBooks, friends.profile?.sharesScreen) {
        case (true, true): "los libros, las pelis y las series que has terminado, con tu nota"
        case (true, _): "los libros que has terminado, con tu nota"
        case (_, true): "las pelis y las series que has terminado, con tu nota"
        default: "ahora mismo, nada"
        }
    }

    /// Lo que se acaba de hacer manda sobre lo que decía la búsqueda.
    private func current(_ person: Person) -> Person {
        guard let people = friends.people else { return person }
        var new = person
        new.following = people.following.first { $0.id == person.id }?.following
        new.follower = (people.followers + people.requests).first { $0.id == person.id }?.follower
        return new
    }

    private func load() async {
        guard account.isSignedIn else { return }
        do {
            try await friends.refresh()
            loadError = nil
        } catch is CancellationError {
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func search() async {
        guard isSearching else { return results = nil }
        try? await Task.sleep(for: .seconds(0.4))
        guard !Task.isCancelled else { return }
        do {
            results = try await friends.search(query.trimmed)
        } catch is CancellationError {
        } catch {
            results = []
            self.error = error.localizedDescription
        }
    }

    private func run(_ action: @escaping (API) async throws -> Void) {
        Task {
            do { try await friends.change(action) } catch { self.error = error.localizedDescription }
        }
    }
}

struct PersonLabel: View {
    let person: Person

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(person.displayName).font(.headline).lineLimit(1)
            if !person.name.isEmpty { Text("@\(person.username)").font(.subheadline).foregroundStyle(.secondary).lineLimit(1) }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Pedir seguir a alguien o retirar la solicitud. Si ya le sigues, solo lo dice.
private struct FollowButton: View {
    let person: Person
    let perform: (@escaping (API) async throws -> Void) -> Void

    var body: some View {
        switch person.following {
        case nil:
            Button("Seguir") { perform { try await $0.follow(person.id) } }.buttonStyle(.borderedProminent).controlSize(.small)
        case .requested:
            Button("Pendiente") { perform { try await $0.unfollow(person.id) } }.buttonStyle(.bordered).controlSize(.small)
                .accessibilityHint("Retira la solicitud")
        case .accepted:
            Text("Le sigues").font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Crear el @usuario o cambiarlo, y elegir qué ven tus amigos.
struct ProfileForm: View {
    /// Solo en la guía: saltarse este paso. Los botones van entonces abajo, siempre a la vista.
    var onSkip: (() -> Void)?
    @Environment(AccountStore.self) private var account
    @Environment(PairStore.self) private var pair
    @Environment(FriendsStore.self) private var friends
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var username = ""
    @State private var sharesBooks = true
    @State private var sharesScreen = true
    @State private var isWorking = false
    @State private var confirmsDelete = false
    @State private var error: String?

    private var isNew: Bool { friends.profile == nil }

    var body: some View {
        Form {
            if isNew {
                StepHeader(
                    symbol: "at", color: .blue, title: "Elige tu @usuario",
                    text: "Es como te encontrarán tus amigos. Si no lo creas, nadie puede buscarte."
                )
            }
            Section {
                LabeledContent("@usuario") {
                    TextField("por ejemplo, ana_lee", text: $username)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.username)
                }
                LabeledContent("Nombre") {
                    TextField("Tu nombre", text: $name)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.words)
                }
            } footer: {
                Text("De 3 a 20 letras sin tildes, números o guiones bajos. Quien tenga un @usuario puede encontrarte y verá solo estas dos cosas. Para ver algo más te lo tiene que pedir y tú aceptarlo.")
            }

            Section {
                Toggle("Libros", systemImage: LibrarySection.books.symbol, isOn: $sharesBooks)
                Toggle("Pelis, series y teatro", systemImage: LibrarySection.screen.symbol, isOn: $sharesScreen)
            } header: {
                Text("Qué ven los que aceptes")
            } footer: {
                Text("Solo lo que has terminado, con tu nota. Tus reseñas, las fechas, los pendientes, lo que tienes a medias y lo abandonado no lo ven. Hasta que aceptes a alguien no se sube nada de tu biblioteca, y lo que dejes de compartir se borra del servidor.")
            }

            if onSkip == nil {
                Section {
                    Button(isNew ? "Crear mi @usuario" : "Guardar", action: save).bold().disabled(!canSave)
                }
            }

            if let blocked = friends.people?.blocked, !isNew, !blocked.isEmpty {
                Section("Bloqueados") {
                    ForEach(blocked) { person in
                        HStack {
                            Text(person.username.isEmpty ? person.displayNameWithoutUser : "@\(person.username)")
                            Spacer()
                            Button("Desbloquear") { run { try await friends.change { try await $0.unblock(person.id) } } }.buttonStyle(.borderless)
                        }
                    }
                }
            }

            if !isNew {
                Section {
                    Button("Quitar mi perfil de Amigos", role: .destructive) { confirmsDelete = true }
                        .confirmationDialog("¿Quitar tu perfil de Amigos?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                            Button("Quitar", role: .destructive) { run { try await friends.deleteProfile() } }
                        } message: {
                            Text("Se borran tu @usuario, tus seguidores, a quién sigues y lo que compartías con ellos. Tu cuenta, tu biblioteca y «Nosotros» siguen igual.")
                        }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let onSkip {
                SetupFooter {
                    SetupButton("Crear mi @usuario", action: save).disabled(!canSave)
                    Button("Ahora no", action: onSkip).frame(minHeight: 32)
                }
            }
        }
        .disabled(isWorking)
        .navigationTitle(onSkip == nil ? "Perfil de Amigos" : "")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
        .onAppear {
            guard username.isEmpty else { return }
            name = account.name
            guard let profile = friends.profile else { return }
            (username, sharesBooks, sharesScreen) = (profile.username, profile.sharesBooks, profile.sharesScreen)
        }
        .onChange(of: isNew) { _, isNew in if isNew { dismiss() } }
    }

    private var request: ProfileRequest {
        let clean = username.trimmed.lowercased()
        return ProfileRequest(username: clean.hasPrefix("@") ? String(clean.dropFirst()) : clean, sharesBooks: sharesBooks, sharesScreen: sharesScreen)
    }

    private var canSave: Bool { !username.trimmed.isEmpty && !name.trimmed.isEmpty && hasChanges }

    private var hasChanges: Bool {
        guard let profile = friends.profile else { return true }
        return name.trimmed != account.name
            || request != ProfileRequest(username: profile.username, sharesBooks: profile.sharesBooks, sharesScreen: profile.sharesScreen)
    }

    private func save() {
        let wasNew = isNew
        run {
            if name.trimmed != account.name {
                try await account.rename(name.trimmed)
                pair.rename(name.trimmed)
            }
            try await friends.saveProfile(request)
            if !wasNew { dismiss() }
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        isWorking = true
        Task {
            do { try await action() } catch { self.error = error.localizedDescription }
            isWorking = false
        }
    }
}

private extension Person {
    /// Quien ha quitado su perfil ya no tiene @usuario.
    var displayNameWithoutUser: String { name.isEmpty ? "Sin nombre" : name }
}

#Preview("Sin cuenta") {
    let account = AccountStore(api: HTTPAPI())
    NavigationStack { FriendsView() }
        .environment(account)
        .environment(PairStore.preview)
        .environment(FriendsStore(context: AppDatabase.preview.mainContext, account: account, file: nil))
}
