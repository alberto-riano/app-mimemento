import Foundation

/// Los pasos de la guía, en orden. Todos son opcionales.
enum SetupStep: Int, CaseIterable, Identifiable {
    case account, profile, partner, friends

    static let welcomeSeenKey = "welcome.seen"
    static let hiddenKey = "setup.hidden"

    var id: Int { rawValue }

    /// Cómo se nombra en la lista de pasos.
    var title: String {
        switch self {
        case .account: "Entrar con tu cuenta"
        case .profile: "Elegir tu @usuario"
        case .partner: "Vincularte con tu pareja"
        case .friends: "Seguir a tus amigos"
        }
    }

    var symbol: String {
        switch self {
        case .account: "person.crop.circle"
        case .profile: "at"
        case .partner: "heart"
        case .friends: "person.2"
        }
    }
}

/// Qué está hecho ya, y qué toca después.
struct SetupProgress: Equatable {
    let done: Set<SetupStep>

    init(done: Set<SetupStep>) { self.done = done }

    @MainActor
    init(account: AccountStore, pair: PairStore, friends: FriendsStore) {
        var done = Set<SetupStep>()
        if account.isSignedIn {
            done.insert(.account)
            if let profile = friends.profile {
                done.insert(.profile)
                // Hasta saber a quién sigues se da por hecho, para no pedirte algo que ya tienes.
                if profile.followers > 0 || friends.people?.following.isEmpty != true { done.insert(.friends) }
            }
            if pair.state != nil { done.insert(.partner) }
        }
        self.done = done
    }

    var isComplete: Bool { done.count == SetupStep.allCases.count }

    /// El siguiente paso sin hacer. Sin cuenta no se puede seguir, y sin @usuario no hay amigos que buscar.
    func next(after step: SetupStep? = nil) -> SetupStep? {
        SetupStep.allCases.first {
            guard $0.rawValue > step?.rawValue ?? -1, !done.contains($0) else { return false }
            return switch $0 {
            case .account: true
            case .profile, .partner: done.contains(.account)
            case .friends: done.contains(.profile)
            }
        }
    }
}
