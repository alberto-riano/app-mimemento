import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AccountStore.self) private var account
    @Environment(PairStore.self) private var pair
    @Query private var entries: [Entry]
    @AppStorage(AppSettings.tmdbKeyDefaultsKey) private var tmdbKey = ""
    @State private var exportDocument: BackupDocument?
    @State private var isImporting = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { AccountView() } label: {
                        LabeledContent { Text(accountStatus) } label: { Label("Cuenta y pareja", systemImage: "heart") }
                    }
                    NavigationLink { FriendsView() } label: {
                        LabeledContent { Text(account.me?.profile.map { "@\($0.username)" } ?? "Sin @usuario") } label: { Label("Amigos", systemImage: "person.2") }
                    }
                } footer: {
                    Text("Opcional: para compartir pendientes y lecturas con tu pareja, o tus notas con tus amigos.")
                }

                Section {
                    SecureField("API Key o token de lectura", text: $tmdbKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    LabeledContent("Estado", value: keyStatus)
                    Link("Conseguir una clave gratis", destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                } header: {
                    Text("Películas y series (TMDB)")
                } footer: {
                    Text("Hace falta para buscar películas y series. Los libros se buscan en Open Library, que no pide clave.")
                }

                Section {
                    Button("Exportar copia", systemImage: "square.and.arrow.up") { export() }
                        .disabled(entries.isEmpty)
                    Button("Importar copia", systemImage: "square.and.arrow.down") { isImporting = true }
                } header: {
                    Text("Copia de seguridad")
                } footer: {
                    Text("Tu biblioteca solo se guarda en este iPhone. Guarda una copia en Archivos de vez en cuando. Al importar se añaden las obras que falten, sin duplicar.")
                }

                Section {
                    NavigationLink { GoodreadsImportView() } label: {
                        Label("Importar de Goodreads", systemImage: "books.vertical")
                    }
                } header: {
                    Text("Goodreads")
                } footer: {
                    Text("Trae tus libros con su nota, reseña y fechas.")
                }

                CoverFinderSection()

                Section("Acerca de") {
                    // El logo es dorado y sobre blanco no se leería: lleva siempre su azul noche.
                    Image("Wordmark")
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 280)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .listRowBackground(Color("BrandNight"))
                        .accessibilityLabel("MiMemento")
                    LabeledContent("Versión", value: version)
                    LabeledContent("Obras en la biblioteca", value: "\(entries.count)")
                    Text("Esta app usa la API de TMDB, pero TMDB no la avala ni la certifica. Las plataformas donde ver cada título son datos de JustWatch. Datos de libros de Open Library y portadas de Apple Books.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Ajustes")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
            }
            .fileExporter(
                isPresented: Binding { exportDocument != nil } set: { if !$0 { exportDocument = nil } },
                document: exportDocument,
                contentType: .json,
                defaultFilename: Backup.fileName
            ) { result in
                if case .failure(let error) = result { message = error.localizedDescription }
            }
            .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
                importBackup(result)
            }
            .alert(message ?? "", isPresented: Binding { message != nil } set: { if !$0 { message = nil } }) {}
        }
    }

    private var accountStatus: String {
        if pair.state != nil { return "Con \(pair.partnerName)" }
        return account.isSignedIn ? account.name : "Sin cuenta"
    }

    private var keyStatus: String {
        if !tmdbKey.trimmingCharacters(in: .whitespaces).isEmpty { return "Escrita aquí" }
        return AppSettings.bundledTMDBKey.isEmpty ? "Sin clave" : "Incluida en la app"
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    private func export() {
        do {
            exportDocument = BackupDocument(data: try Backup(entries: entries).encoded())
        } catch {
            message = "No se pudo crear la copia: \(error.localizedDescription)"
        }
    }

    private func importBackup(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let accessing = url.startAccessingSecurityScopedResource()
            defer { if accessing { url.stopAccessingSecurityScopedResource() } }
            let added = try Backup.decode(Data(contentsOf: url)).restore(into: context)
            message = added == 0 ? "No había obras nuevas en la copia." : added == 1 ? "Se ha añadido 1 obra." : "Se han añadido \(added) obras."
        } catch {
            message = "No se pudo importar la copia: \(error.localizedDescription)"
        }
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

#Preview {
    SettingsView().environment(AccountStore.shared).environment(FriendsStore.shared).environment(PairStore.preview).modelContainer(AppDatabase.preview)
}
