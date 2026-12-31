import CloudKit
import Foundation

/// La parte de iCloud del espacio «Nosotros»: una zona en el iCloud de quien lo crea, compartida con una sola persona.
/// SwiftData no sabe compartir entre cuentas de iCloud distintas, así que va con CloudKit directamente.
@MainActor
final class PairCloud {
    nonisolated static let containerID = "iCloud.com.albertoriano.mimemento"
    nonisolated static let zoneName = "Nosotros"
    nonisolated static let rootName = "space"
    /// Un solo tipo de registro con todo dentro de `payload`: así el esquema de CloudKit no cambia al añadir datos.
    nonisolated static let recordType = "PairRecord"
    nonisolated static let payloadKey = "payload"

    private static var container: CKContainer { CKContainer(identifier: containerID) }

    private unowned let store: PairStore
    private let zoneID: CKRecordZone.ID
    private var engine: CKSyncEngine!

    init(store: PairStore, state: PairState) {
        self.store = store
        zoneID = Self.zoneID(state)
        var configuration = CKSyncEngine.Configuration(
            database: Self.database(state.role),
            stateSerialization: state.engineState.flatMap { try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: $0) },
            delegate: self
        )
        configuration.automaticallySync = true
        engine = CKSyncEngine(configuration)
    }

    private static func zoneID(_ state: PairState) -> CKRecordZone.ID {
        CKRecordZone.ID(zoneName: zoneName, ownerName: state.zoneOwner)
    }

    private static func database(_ role: PairRole) -> CKDatabase {
        role == .owner ? container.privateCloudDatabase : container.sharedCloudDatabase
    }

    // MARK: Sincronizar

    /// Apunta en la cola lo que falta por subir. Se puede llamar las veces que haga falta.
    func enqueue(_ state: PairState, except failed: Set<String> = []) {
        let saves = state.records.filter { $0.value.needsUpload && !failed.contains($0.key) }.keys
            .map { CKSyncEngine.PendingRecordZoneChange.saveRecord(recordID($0)) }
        let deletes = state.pendingDeletes.map { CKSyncEngine.PendingRecordZoneChange.deleteRecord(recordID($0)) }
        let queued = Set(engine.state.pendingRecordZoneChanges)
        let new = (saves + deletes).filter { !queued.contains($0) }
        if !new.isEmpty { engine.state.add(pendingRecordZoneChanges: new) }
    }

    func syncNow() async throws {
        try await engine.fetchChanges()
        try await engine.sendChanges()
    }

    func stop() async { await engine.cancelOperations() }

    private func recordID(_ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: zoneID) }

    nonisolated static func record(_ stored: PairState.Stored, zoneID: CKRecordZone.ID) -> CKRecord {
        let record = stored.systemFields.flatMap(decodeSystemFields)
            ?? CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: stored.item.recordName, zoneID: zoneID))
        // Cuelga del registro raíz, que es el que se comparte: sin esto la otra persona no lo vería.
        record.parent = CKRecord.Reference(recordID: CKRecord.ID(recordName: rootName, zoneID: zoneID), action: .none)
        record.encryptedValues[payloadKey] = (try? JSONEncoder().encode(stored.item)).map { String(decoding: $0, as: UTF8.self) }
        return record
    }

    /// `nil` si no es nuestro o si lo ha escrito una versión más nueva de la app.
    nonisolated static func item(_ record: CKRecord) -> PairItem? {
        guard record.recordType == recordType, let payload = record.encryptedValues[payloadKey] as? String else { return nil }
        return try? JSONDecoder().decode(PairItem.self, from: Data(payload.utf8))
    }

    nonisolated static func encodeSystemFields(_ record: CKRecord) -> Data {
        let archiver = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: archiver)
        archiver.finishEncoding()
        return archiver.encodedData
    }

    private nonisolated static func decodeSystemFields(_ data: Data) -> CKRecord? {
        guard let unarchiver = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        defer { unarchiver.finishDecoding() }
        return CKRecord(coder: unarchiver)
    }

    // MARK: Crear, invitar, aceptar y salir

    static func checkAccount() async throws {
        switch try await container.accountStatus() {
        case .available: return
        case .noAccount: throw PairError.noAccount
        case .restricted: throw PairError.restricted
        default: throw PairError.unavailable
        }
    }

    /// Un espacio que ya existía en esta cuenta: tras reinstalar la app o cambiar de iPhone.
    static func findExisting() async throws -> PairState? {
        // Primero el compartido: si quedó uno propio vacío de antes de aceptar la invitación, no cuenta.
        if let shared = try await container.sharedCloudDatabase.allRecordZones().first(where: { $0.zoneID.zoneName == zoneName }) {
            return PairState(role: .guest, zoneOwner: shared.zoneID.ownerName, isRecovering: true)
        }
        let isOwner = try await container.privateCloudDatabase.allRecordZones().contains { $0.zoneID.zoneName == zoneName }
        return isOwner ? PairState(role: .owner, zoneOwner: CKCurrentUserDefaultName, isRecovering: true) : nil
    }

    static func createSpace() async throws -> PairState {
        let state = PairState(role: .owner, zoneOwner: CKCurrentUserDefaultName)
        let database = database(.owner)
        let zoneID = zoneID(state)
        _ = try await database.modifyRecordZones(saving: [CKRecordZone(zoneID: zoneID)], deleting: []).saveResults[zoneID]?.get()

        let root = CKRecord(recordType: recordType, recordID: CKRecord.ID(recordName: rootName, zoneID: zoneID))
        root.encryptedValues[payloadKey] = "{}"
        let share = CKShare(rootRecord: root)
        share[CKShare.SystemFieldKey.title] = "Nosotros, en MiMemento"
        // Solo entra quien reciba el enlace de un solo uso de `inviteURL`.
        share.publicPermission = .none
        do {
            for result in try await database.modifyRecords(saving: [root, share], deleting: []).saveResults.values { _ = try result.get() }
        } catch {
            // Una zona a medias se tomaría luego por un espacio que ya existe.
            _ = try? await database.deleteRecordZone(withID: zoneID)
            throw error
        }
        return state
    }

    /// Enlace que solo sirve para una persona. Mientras nadie lo acepte, siempre es el mismo.
    static func inviteURL(_ state: PairState) async throws -> URL {
        let database = database(state.role)
        guard let share = try await share(state, in: database) else { throw PairError.missingSpace }
        if let url = pendingURL(share) { return url }
        let participant = CKShare.Participant.oneTimeURLParticipant()
        participant.permission = .readWrite
        share.addParticipant(participant)
        let saved = try await database.modifyRecords(saving: [share], deleting: []).saveResults[share.recordID]?.get() as? CKShare
        guard let url = saved.flatMap(pendingURL) else { throw PairError.noLink }
        return url
    }

    /// Con los nombres de Objective-C, que están desde iOS 18: los de Swift piden iOS 26.
    private static func pendingURL(_ share: CKShare) -> URL? {
        share.participants.lazy.filter { $0.acceptanceStatus == .pending }.compactMap { share.__oneTimeURL(forParticipantID: $0.__participantID) }.first
    }

    static func invitation(for url: URL) async throws -> CKShare.Metadata {
        try await container.shareMetadata(for: url)
    }

    static func accept(_ metadata: CKShare.Metadata) async throws -> PairState {
        _ = try await container.accept(metadata)
        let zoneID = metadata.hierarchicalRootRecordID?.zoneID ?? metadata.share.recordID.zoneID
        return PairState(role: .guest, zoneOwner: zoneID.ownerName)
    }

    /// Quien lo creó lo borra para los dos. Quien fue invitado quita lo suyo y sale.
    static func leave(_ state: PairState) async throws {
        let database = database(state.role)
        do {
            if state.role == .owner {
                _ = try await database.deleteRecordZone(withID: zoneID(state))
                return
            }
            let own = state.ownRecordNames.map { CKRecord.ID(recordName: $0, zoneID: zoneID(state)) }
            for start in stride(from: 0, to: own.count, by: 200) {
                _ = try await database.modifyRecords(saving: [], deleting: Array(own[start..<min(start + 200, own.count)]), atomically: false)
            }
            if let share = try await share(state, in: database) {
                _ = try await database.modifyRecords(saving: [], deleting: [share.recordID]).deleteResults[share.recordID]?.get()
            }
        } catch let error as CKError where [.zoneNotFound, .userDeletedZone, .unknownItem].contains(error.code) {
            // Ya no existe: es como haber salido.
        }
    }

    private static func share(_ state: PairState, in database: CKDatabase) async throws -> CKShare? {
        let root = try await database.record(for: CKRecord.ID(recordName: rootName, zoneID: zoneID(state)))
        guard let reference = root.share else { return nil }
        return try await database.record(for: reference.recordID) as? CKShare
    }
}

extension PairCloud: CKSyncEngineDelegate {
    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        // Un motor de un espacio ya cerrado puede terminar algo a destiempo.
        guard store.isCurrent(self) else { return }
        switch event {
        case .stateUpdate(let update):
            store.saveEngineState(try? JSONEncoder().encode(update.stateSerialization))
        case .accountChange(let change):
            switch change.changeType {
            case .signIn: break
            case .signOut, .switchAccounts: store.close(because: "Has cambiado de cuenta de iCloud, así que «Nosotros» se ha cerrado en este iPhone. Tu biblioteca sigue igual.")
            @unknown default: break
            }
        case .fetchedDatabaseChanges(let changes):
            if changes.deletions.contains(where: { $0.zoneID == zoneID }) { spaceIsGone() }
        case .fetchedRecordZoneChanges(let changes):
            let records = changes.modifications.map(\.record).filter { $0.recordID.zoneID == zoneID }
            let deleted = changes.deletions.map(\.recordID).filter { $0.zoneID == zoneID }.map(\.recordName)
            if deleted.contains(Self.rootName) { return spaceIsGone() }
            store.receive(
                records.compactMap { record in Self.item(record).map { ($0, Self.encodeSystemFields(record)) } },
                deleted: deleted
            )
        case .didFetchChanges:
            store.didFetch()
        case .sentRecordZoneChanges(let sent):
            handle(sent)
        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        guard store.isCurrent(self), let state = store.state else { return nil }
        // Lo que se quitó de la lista antes de subirlo.
        let stale = changes.filter { if case .saveRecord(let id) = $0 { state.records[id.recordName] == nil } else { false } }
        syncEngine.state.remove(pendingRecordZoneChanges: stale)
        let zoneID = zoneID
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes.filter { !stale.contains($0) }) { id in
            state.records[id.recordName].map { Self.record($0, zoneID: zoneID) }
        }
    }

    private func handle(_ sent: CKSyncEngine.Event.SentRecordZoneChanges) {
        store.update { state in
            for record in sent.savedRecords {
                if let item = Self.item(record) { state.didUpload(item, systemFields: Self.encodeSystemFields(record)) }
            }
            for id in sent.deletedRecordIDs { state.didDelete(id.recordName) }
            for (id, error) in sent.failedRecordDeletes where error.code == .unknownItem { state.didDelete(id.recordName) }
        }
        // Los que no se arreglan reintentando ahora: se quedan pendientes hasta la próxima vez que se abra la app.
        var failed: Set<String> = []
        for failure in sent.failedRecordSaves {
            let name = failure.record.recordID.recordName
            switch failure.error.code {
            case .serverRecordChanged:
                if let server = failure.error.serverRecord, let item = Self.item(server) {
                    store.receive([(item, Self.encodeSystemFields(server))], deleted: [])
                } else {
                    failed.insert(name)
                }
            case .unknownItem:
                store.update { $0.uploadedMissing(name) }
            case .zoneNotFound, .userDeletedZone:
                return spaceIsGone()
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .notAuthenticated, .accountTemporarilyUnavailable,
                 .requestRateLimited, .operationCancelled, .batchRequestFailed:
                failed.insert(name) // El motor los reintenta por su cuenta.
            default:
                failed.insert(name)
                store.syncError = PairError.describe(failure.error)
            }
        }
        // Los conflictos ya resueltos y lo que haya cambiado mientras subía.
        if let state = store.state { enqueue(state, except: failed) }
    }

    private func spaceIsGone() {
        store.close(because: "«Nosotros» ya no existe: la otra persona lo ha cerrado. Tu biblioteca y tus notas siguen igual.")
    }
}

enum PairError: LocalizedError {
    case noAccount, restricted, unavailable, missingSpace, noLink, notALink, ownInvitation

    var errorDescription: String? {
        switch self {
        case .noAccount: "Inicia sesión en iCloud en los Ajustes del iPhone para usar «Nosotros»."
        case .restricted: "Este iPhone tiene iCloud restringido."
        case .unavailable: "iCloud no responde ahora mismo. Prueba en un rato."
        case .missingSpace: "No se encuentra vuestro espacio en iCloud."
        case .noLink: "iCloud no ha dado el enlace. Prueba otra vez."
        case .notALink: "Eso no parece una invitación de MiMemento. Copia el enlace entero, el que empieza por https://www.icloud.com."
        case .ownInvitation: "Es tu propia invitación: tiene que abrirla la otra persona."
        }
    }

    /// Los errores de CloudKit que se pueden arreglar, en cristiano.
    static func describe(_ error: Error) -> String {
        guard let error = error as? CKError else { return error.localizedDescription }
        switch error.code {
        case .networkFailure, .networkUnavailable: return "No hay conexión. Prueba cuando vuelvas a tener internet."
        case .quotaExceeded: return "El iCloud de quien creó el espacio está lleno y no se pueden guardar los cambios."
        case .notAuthenticated: return PairError.noAccount.localizedDescription
        case .unknownItem: return "Esa invitación ya no existe. Pide otra."
        case .participantMayNeedVerification: return "iCloud pide verificar tu cuenta. Abre el enlace en Safari y sigue los pasos."
        default: return "iCloud ha dado un error: \(error.localizedDescription)"
        }
    }
}
