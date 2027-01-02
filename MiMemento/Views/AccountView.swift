import AuthenticationServices
import SwiftUI

/// Cuenta y pareja, en Ajustes. Las dos cosas son opcionales.
struct AccountView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PairStore.self) private var pair
    @State private var name = ""
    @State private var isWorking = false
    @State private var error: String?
    @State private var confirmsUnlink = false
    @State private var confirmsSignOut = false
    @State private var confirmsDelete = false

    var body: some View {
        Form {
            if account.isSignedIn {
                Section {
                    TextField("Tu nombre", text: $name)
                        .textContentType(.givenName)
                        .textInputAutocapitalization(.words)
                        .submitLabel(.done)
                        .onSubmit(saveName)
                } header: {
                    Text("Tu nombre")
                } footer: {
                    Text("Es el que verá tu pareja y, si creas un @usuario, quien te busque en Amigos.")
                }
                partner
                Section {
                    Button("Cerrar sesión") { confirmsSignOut = true }
                    Button("Eliminar cuenta", role: .destructive) { confirmsDelete = true }
                } footer: {
                    Text("Tu biblioteca se queda en este iPhone en los dos casos. Al eliminar la cuenta se borra también lo que compartes con tu pareja y con tus amigos.")
                }
            } else {
                SignInSection(reason: "Con una cuenta puedes vincularte con tu pareja y compartir «Nosotros»: pendientes juntos, lo que veáis juntos y los libros que tenéis en común. Es opcional: sin ella, la app funciona igual.")
            }
            Section {
                Link("Política de privacidad", destination: HTTPAPI.site.appending(path: "privacidad"))
            } footer: {
                Text("Tu biblioteca se guarda en este iPhone. Al servidor solo va tu nombre y lo que compartes con tu pareja o con tus amigos.")
            }
        }
        .disabled(isWorking)
        .navigationTitle("Cuenta y pareja")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
        .task { await pair.refresh() }
        .onChange(of: account.me?.name, initial: true) { name = account.name }
        .onDisappear(perform: saveName)
        .confirmationDialog("¿Cerrar sesión en este iPhone?", isPresented: $confirmsSignOut, titleVisibility: .visible) {
            Button("Cerrar sesión") { run { await pair.signOut() } }
        } message: {
            Text("Seguís vinculados: «Nosotros» vuelve cuando entres otra vez.")
        }
        .confirmationDialog("¿Eliminar tu cuenta?", isPresented: $confirmsDelete, titleVisibility: .visible) {
            Button("Eliminar cuenta", role: .destructive) { run { try await pair.deleteAccount() } }
        } message: {
            Text("No se puede deshacer. Se borra tu cuenta con tu @usuario y tus amigos y, si tienes pareja vinculada, «Nosotros» para los dos.")
        }
    }

    @ViewBuilder
    private var partner: some View {
        if let state = pair.state {
            Section {
                LabeledContent("Tu pareja", value: pair.partnerName)
                Toggle("Compartir mis libros", systemImage: "book", isOn: Binding { state.sharesBooks } set: { pair.setSharesBooks($0) })
                    .disabled(state.isLoading)
                Button("Desvincular", role: .destructive) { confirmsUnlink = true }
                    .confirmationDialog("¿Desvincularte de \(pair.partnerName)?", isPresented: $confirmsUnlink, titleVisibility: .visible) {
                        Button("Desvincular", role: .destructive) { run { try await pair.unlink() } }
                    } message: {
                        Text("«Nosotros» y su lista de pendientes se borran para los dos. Lo que habéis visto juntos se queda en vuestras bibliotecas.")
                    }
            } header: {
                Text("Pareja")
            } footer: {
                Text(SharesBooksToggle.explanation)
            }
        } else {
            Section {
                NavigationLink { InviteView() } label: { Label("Invitar a mi pareja", systemImage: "heart") }
                NavigationLink { JoinPairView() } label: { Label("Tengo un código", systemImage: "link") }
            } header: {
                Text("Pareja")
            } footer: {
                Text("Al vincularos aparece la pestaña «Nosotros». Cada uno sigue con su biblioteca.")
            }
        }
    }

    private func saveName() {
        let new = name.trimmed
        guard account.isSignedIn, account.me != nil, !new.isEmpty, new != account.name else { return }
        Task {
            do {
                try await account.rename(new)
                pair.rename(new)
            } catch {
                self.error = error.localizedDescription
            }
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

/// El botón de Apple. Al entrar recupera la pareja, si ya la tenías.
struct SignInSection: View {
    let reason: String
    @Environment(AccountStore.self) private var account
    @Environment(PairStore.self) private var pair
    @Environment(\.colorScheme) private var colorScheme
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        Section {
            Text(reason)
            SignInWithAppleButton(.signIn, onRequest: account.prepare) { result in
                isWorking = true
                Task {
                    do {
                        if try await account.finish(result) { await pair.refresh() }
                    } catch {
                        self.error = (error as? APIError)?.localizedDescription
                            ?? "Apple no ha podido iniciar sesión. Comprueba que el iPhone tiene tu cuenta de Apple en Ajustes."
                    }
                    isWorking = false
                }
            }
            .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
            // El botón no cambia de estilo una vez creado.
            .id(colorScheme)
            .frame(height: 48)
            .overlay { if isWorking { ProgressView() } }
            .disabled(isWorking)
        }
        .errorAlert($error)
    }
}

struct SharesBooksToggle: View {
    static let explanation = "Comparte los que estás leyendo, con la página, y los que has terminado, con la nota. Las reseñas, las fechas, los pendientes y los abandonados no salen de tu iPhone."
    @Binding var isOn: Bool

    var body: some View {
        Section {
            Toggle("Compartir mis libros", systemImage: "book", isOn: $isOn)
        } footer: {
            Text(Self.explanation)
        }
    }
}

/// Tu enlace para vincular a tu pareja.
private struct InviteView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PairStore.self) private var pair
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PairStore.sharesBooksKey) private var sharesBooks = true
    @State private var name = ""
    @State private var invitation: PairInvitation?
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        Form {
            if let invitation {
                Section {
                    ShareLink(item: invitation.url, message: Text("Vincúlate conmigo en MiMemento")) {
                        Label("Enviar la invitación", systemImage: "square.and.arrow.up")
                    }
                    LabeledContent("O dile este código") {
                        Text(invitation.code).font(.body.monospaced().bold()).foregroundStyle(.primary).textSelection(.enabled)
                    }
                } footer: {
                    Text("Sirve para una sola persona, que necesita la app instalada y una cuenta. Caduca a los 7 días.")
                }
                Section {
                    Button("Anular la invitación", role: .destructive) {
                        run {
                            try await account.api.cancelInvite()
                            dismiss()
                        }
                    }
                }
            } else {
                Section("Tu nombre") {
                    TextField("Tu nombre", text: $name).textContentType(.givenName).textInputAutocapitalization(.words)
                }
                SharesBooksToggle(isOn: $sharesBooks)
                Section {
                    Button("Crear la invitación") {
                        run {
                            if name.trimmed != account.name { try await account.rename(name.trimmed) }
                            // Hay que guardarlo aunque no se haya tocado: se lee cuando la otra persona acepte.
                            UserDefaults.standard.set(sharesBooks, forKey: PairStore.sharesBooksKey)
                            invitation = PairInvitation(code: try await account.api.invite())
                        }
                    }
                    .disabled(name.trimmed.isEmpty)
                }
            }
        }
        .disabled(isWorking)
        .navigationTitle("Invitar")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
        .onAppear { if name.isEmpty { name = account.name } }
        .onChange(of: pair.state?.pairID) { _, id in if id != nil { dismiss() } }
        .task(id: invitation) {
            // Mientras esperas con la invitación delante, se entera sola de que la han aceptado.
            while invitation != nil, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { await pair.refresh() }
            }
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

/// Aceptar una invitación: con el enlace ya abierto o escribiendo el código.
struct JoinPairView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PairStore.self) private var pair
    @Environment(\.dismiss) private var dismiss
    @State var invitation: PairInvitation?
    @AppStorage(PairStore.sharesBooksKey) private var sharesBooks = true
    @State private var text = ""
    @State private var inviter: String?
    @State private var name = ""
    @State private var isWorking = false
    @State private var error: String?

    var body: some View {
        Form {
            if pair.state != nil, !isWorking {
                Section { Text("Ya compartes «Nosotros» con \(pair.partnerName). Para aceptar otra invitación, desvincúlate antes en Ajustes > Cuenta y pareja.") }
            } else if !account.isSignedIn {
                SignInSection(reason: "Te han invitado a compartir «Nosotros»: pendientes juntos, lo que veáis juntos y los libros que tenéis en común. Entra con tu cuenta de Apple para aceptar.")
            } else if let inviter {
                Section {
                    Text("\(inviter.isEmpty ? "Tu pareja" : inviter) te invita a compartir «Nosotros»: pendientes juntos, lo que veáis juntos y los libros que tenéis en común.")
                }
                Section {
                    TextField("Tu nombre", text: $name).textContentType(.givenName).textInputAutocapitalization(.words)
                } header: {
                    Text("Tu nombre")
                } footer: {
                    Text("Es el que verá la otra persona.")
                }
                SharesBooksToggle(isOn: $sharesBooks)
                Section { Button("Vincularnos", action: accept).bold().disabled(name.trimmed.isEmpty) }
            } else {
                Section {
                    TextField("Código o enlace", text: $text)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .onSubmit(readCode)
                    Button("Continuar", action: readCode).disabled(text.trimmed.isEmpty)
                } footer: {
                    Text("Es el de 8 letras y números que sale en la invitación de tu pareja.")
                }
            }
        }
        .overlay { if isWorking { ProgressView() } }
        .disabled(isWorking)
        .navigationTitle("Invitación")
        .navigationBarTitleDisplayMode(.inline)
        .errorAlert($error)
        .task(id: [invitation?.code, account.me?.id]) { await loadInviter() }
    }

    private func readCode() {
        if let new = PairInvitation(text) {
            // Repetir el mismo código también vuelve a preguntar.
            if new == invitation { Task { await loadInviter() } } else { invitation = new }
        } else {
            error = "Eso no parece un código de MiMemento. Tiene 8 letras y números."
        }
    }

    private func loadInviter() async {
        guard let invitation, account.isSignedIn, pair.state == nil, inviter == nil else { return }
        if name.isEmpty { name = account.name }
        isWorking = true
        defer { isWorking = false }
        do {
            inviter = try await account.api.inviter(code: invitation.code)
        } catch is CancellationError {
        } catch {
            text = invitation.code
            self.error = error.localizedDescription
        }
    }

    private func accept() {
        guard let invitation else { return }
        isWorking = true
        Task {
            do {
                if name.trimmed != account.name { try await account.rename(name.trimmed) }
                try await pair.accept(invitation.code, sharesBooks: sharesBooks)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            isWorking = false
        }
    }
}

extension View {
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert(message.wrappedValue ?? "", isPresented: Binding { message.wrappedValue != nil } set: { if !$0 { message.wrappedValue = nil } }) {}
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

#Preview("Sin cuenta") {
    NavigationStack { AccountView() }
        .environment(AccountStore(api: HTTPAPI()))
        .environment(PairStore(context: AppDatabase.preview.mainContext, account: nil, file: nil))
}
