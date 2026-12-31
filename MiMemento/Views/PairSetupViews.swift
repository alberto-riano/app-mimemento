import CloudKit
import SwiftUI

/// Tu nombre y qué se comparte. Lo piden crear, unirse y las opciones.
private struct PairIdentityFields: View {
    @Binding var name: String
    @Binding var sharesBooks: Bool

    var body: some View {
        Section {
            TextField("Tu nombre", text: $name).textContentType(.givenName).textInputAutocapitalization(.words)
        } footer: {
            Text("Es el que verá la otra persona.")
        }
        Section {
            Toggle("Compartir mis libros", systemImage: "book", isOn: $sharesBooks)
        } footer: {
            Text("Comparte los que estás leyendo, con la página, y los que has terminado, con la nota. Las reseñas, las fechas, los pendientes y los abandonados no salen de tu iPhone.")
        }
    }
}

struct CreatePairView: View {
    @Environment(PairStore.self) private var pair
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var sharesBooks = true

    var body: some View {
        NavigationStack {
            Form { PairIdentityFields(name: $name, sharesBooks: $sharesBooks) }
                .navigationTitle("Nuestro espacio")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        if pair.isWorking {
                            ProgressView()
                        } else {
                            Button("Crear") {
                                Task {
                                    await pair.create(name: name.trimmed, sharesBooks: sharesBooks)
                                    // También si falla: el aviso sale en la pantalla de debajo.
                                    dismiss()
                                }
                            }
                            .disabled(name.trimmed.isEmpty)
                        }
                    }
                }
        }
        .interactiveDismissDisabled(pair.isWorking)
    }
}

/// Al abrir una invitación.
struct JoinPairView: View {
    let invitation: PairStore.Invitation
    @Environment(PairStore.self) private var pair
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var sharesBooks = true

    private var inviter: String {
        invitation.metadata.ownerIdentity.nameComponents?.formatted(.name(style: .short)) ?? "Tu pareja"
    }

    var body: some View {
        NavigationStack {
            Form {
                if pair.mustLeaveFirst {
                    Section {
                        Text("Ya compartes «Nosotros» con \(pair.partnerName). Para aceptar esta invitación, sal antes desde sus opciones.")
                    }
                } else {
                    Section { Text("\(inviter) te invita a compartir «Nosotros»: pendientes juntos, lo que veáis juntos y los libros.") }
                    PairIdentityFields(name: $name, sharesBooks: $sharesBooks)
                }
            }
            .navigationTitle("Invitación")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancelar") { dismiss() } }
                if !pair.mustLeaveFirst {
                    ToolbarItem(placement: .confirmationAction) {
                        if pair.isWorking {
                            ProgressView()
                        } else {
                            Button("Unirme") {
                                Task {
                                    _ = await pair.accept(invitation, name: name.trimmed, sharesBooks: sharesBooks)
                                    dismiss()
                                }
                            }
                            .disabled(name.trimmed.isEmpty)
                        }
                    }
                }
            }
        }
        .interactiveDismissDisabled(pair.isWorking)
    }
}

struct PairSettingsView: View {
    @Environment(PairStore.self) private var pair
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var confirmsLeave = false

    private var isOwner: Bool { pair.state?.role == .owner }

    var body: some View {
        NavigationStack {
            Form {
                PairIdentityFields(name: $name, sharesBooks: Binding { pair.state?.sharesBooks ?? false } set: { pair.setSharesBooks($0) })
                Section {
                    Button(isOwner ? "Cerrar «Nosotros»" : "Salir de «Nosotros»", role: .destructive) { confirmsLeave = true }
                        .disabled(pair.isWorking)
                } footer: {
                    Text(isOwner
                        ? "Se borra la lista conjunta para los dos. Vuestras bibliotecas, con lo que visteis juntos, se quedan como están."
                        : "Se quitan tus libros y tus notas de «Nosotros». Tu biblioteca se queda como está.")
                }
                .confirmationDialog(isOwner ? "¿Cerrar «Nosotros» para los dos?" : "¿Salir de «Nosotros»?", isPresented: $confirmsLeave, titleVisibility: .visible) {
                    Button(isOwner ? "Cerrar" : "Salir", role: .destructive) {
                        Task {
                            await pair.leave()
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle("Nosotros")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if pair.isWorking { ProgressView() } else { Button("Listo") { dismiss() } }
                }
            }
        }
        .onAppear { name = pair.state.flatMap { $0.name(of: $0.role) } ?? "" }
        .onDisappear { if !name.trimmed.isEmpty { pair.rename(name.trimmed) } }
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
