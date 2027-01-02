import SwiftUI

/// La guía: entrar, elegir @usuario, vincular a la pareja y buscar amigos. Empieza por lo primero que falte y todo se puede saltar.
struct SetupView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PairStore.self) private var pair
    @Environment(FriendsStore.self) private var friends
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SetupStep.hiddenKey) private var isHidden = false
    /// `nil` al acabar.
    @State private var step: SetupStep?
    @State private var hasInvited = false

    init(start: SetupStep) { _step = State(initialValue: start) }

    private var progress: SetupProgress { SetupProgress(account: account, pair: pair, friends: friends) }

    var body: some View {
        NavigationStack {
            content
                .safeAreaInset(edge: .bottom, spacing: 0) { footer }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    if let step {
                        ToolbarItem(placement: .principal) { StepBar(current: step) }
                        if step != .account {
                            ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
                        }
                    }
                }
        }
        .onAppear { pair.isGuiding = true }
        .onDisappear { pair.isGuiding = false }
        .onChange(of: friends.profile?.username) { old, new in
            if step == .profile, old == nil, new != nil { advance() }
        }
    }

    @ViewBuilder
    private var content: some View {
        switch step {
        case .account: welcome
        case .profile: ProfileForm(onSkip: advance)
        case .partner: partner
        case .friends: findFriends
        case nil: summary
        }
    }

    // MARK: Pasos

    private var welcome: some View {
        ScrollView {
            VStack(spacing: 28) {
                // El logo es dorado: lleva siempre su azul noche.
                Image("Wordmark")
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 260)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .background(Color("BrandNight"), in: .rect(cornerRadius: 20))
                    .accessibilityLabel("MiMemento")
                VStack(spacing: 8) {
                    Text("Entra con tu cuenta").font(.title.bold())
                    Text("Para compartir lo que ves y lo que lees con quien tú quieras.").foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                VStack(alignment: .leading, spacing: 20) {
                    Benefit(symbol: "heart.fill", color: .pink, title: "Con tu pareja", text: "Una lista de pendientes para los dos y los libros que tenéis en común.")
                    Benefit(symbol: "person.2.fill", color: .blue, title: "Con tus amigos", text: "Mira qué nota le ponen a lo que leen y ven.")
                    Benefit(symbol: "lock.fill", color: .green, title: "Tú decides", text: "Tu biblioteca se guarda en este iPhone. Solo sale lo que elijas compartir.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(24)
        }
    }

    private var partner: some View {
        Form {
            StepHeader(
                symbol: "heart.fill", color: .pink, title: "¿Lo compartes con tu pareja?",
                text: "Al vincularos aparece la pestaña «Nosotros»: pendientes juntos, lo que veáis juntos y los libros que tenéis en común. Cada uno sigue con su biblioteca."
            )
            if pair.state != nil {
                Section {
                    Label("Ya compartes «Nosotros» con \(pair.partnerName)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } footer: {
                    Text("Tienes una pestaña nueva abajo.")
                }
            } else {
                PartnerLinks { hasInvited = true }
            }
        }
    }

    private var findFriends: some View {
        Form {
            StepHeader(
                symbol: "person.2.fill", color: .blue, title: "Busca a tus amigos",
                text: "Encuéntralos por su @usuario o su nombre y pide seguirlos. Cuando te acepten, verás lo que han terminado y su nota."
            )
            Section {
                NavigationLink { FriendsView() } label: { Label("Buscar amigos", systemImage: "magnifyingglass") }
            } footer: {
                if let username = friends.profile?.username { Text("Para que te encuentren, diles que eres @\(username).") }
            }
        }
    }

    private var summary: some View {
        Form {
            StepHeader(
                symbol: "checkmark", color: .green, title: progress.isComplete ? "Todo listo" : "Ya puedes empezar",
                text: progress.isComplete ? "Tu cuenta, tu pareja y tus amigos están en la pestaña Perfil." : "Lo que te quede por hacer lo tienes en la pestaña Perfil, para cuando quieras."
            )
            Section {
                ForEach(SetupStep.allCases) { step in
                    let isDone = progress.done.contains(step)
                    HStack {
                        Label(step.title, systemImage: step.symbol).foregroundStyle(isDone ? .primary : .secondary)
                        Spacer()
                        Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.tertiary))
                            .accessibilityLabel(isDone ? "Hecho" : "Sin hacer")
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    // MARK: Botones

    @ViewBuilder
    private var footer: some View {
        // El paso del @usuario trae los suyos.
        if step != .profile { SetupFooter { buttons } }
    }

    @ViewBuilder
    private var buttons: some View {
        switch step {
        case .account:
            SignInButton { advance() }
            Button("Seguir sin cuenta") { dismiss() }.frame(minHeight: 32)
            Text("Puedes entrar más tarde desde la pestaña Perfil.").font(.footnote).foregroundStyle(.secondary)
        case .profile:
            EmptyView()
        case .partner:
            if pair.state != nil || hasInvited { SetupButton("Continuar") { advance() } } else { Button("Ahora no") { advance() }.frame(minHeight: 32) }
        case .friends:
            SetupButton("Continuar") { advance() }
        case nil:
            SetupButton("Empezar", action: finish)
        }
    }

    private func advance() {
        let current = step
        Task {
            // Para saber si ya sigues a alguien.
            if friends.profile != nil, friends.people == nil { try? await friends.refresh() }
            guard step == current else { return }
            withAnimation { step = progress.next(after: current) }
        }
    }

    /// Quien ha llegado al final ya ha decidido qué saltarse: no se le vuelve a recordar.
    private func finish() {
        isHidden = true
        dismiss()
    }
}

/// Los botones de un paso, fijos abajo.
struct SetupFooter<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 12) { content }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.vertical, 12)
            .background(.bar)
    }
}

struct SetupButton: View {
    let title: String
    let action: () -> Void

    init(_ title: String, action: @escaping () -> Void) { (self.title, self.action) = (title, action) }

    var body: some View {
        Button(action: action) { Text(title).bold().frame(maxWidth: .infinity, minHeight: 32) }.buttonStyle(.borderedProminent)
    }
}

/// Por qué paso vas.
private struct StepBar: View {
    let current: SetupStep

    var body: some View {
        HStack(spacing: 5) {
            ForEach(SetupStep.allCases) { step in
                Capsule()
                    .fill(step.rawValue <= current.rawValue ? AnyShapeStyle(.tint) : AnyShapeStyle(.fill))
                    .frame(width: 30, height: 5)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Paso \(current.rawValue + 1) de \(SetupStep.allCases.count)")
    }
}

/// Lo que encabeza cada paso, y las pantallas que explican algo opcional.
struct StepHeader: View {
    let symbol: String
    let color: Color
    let title: String
    let text: String

    var body: some View {
        Section {
            VStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(color)
                    .frame(width: 68, height: 68)
                    .background(color.opacity(0.15), in: .circle)
                    .accessibilityHidden(true)
                Text(title).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
        }
    }
}

private struct Benefit: View {
    let symbol: String
    let color: Color
    let title: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Image(systemName: symbol).font(.title2).foregroundStyle(color).frame(width: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview {
    SetupView(start: .account).environment(AccountStore.shared).environment(PairStore.shared).environment(FriendsStore.shared)
}
