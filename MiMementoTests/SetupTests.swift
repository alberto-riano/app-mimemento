import Testing
@testable import MiMemento

@MainActor
struct SetupTests {
    @Test func goesStepByStep() {
        #expect(SetupProgress(done: []).next() == .account)
        #expect(SetupProgress(done: [.account]).next() == .profile)
        #expect(SetupProgress(done: [.account, .profile]).next() == .partner)
        #expect(SetupProgress(done: [.account, .profile, .partner]).next() == .friends)
        #expect(SetupProgress(done: Set(SetupStep.allCases)).next() == nil)
    }

    @Test func skippingAStepDoesNotComeBackInTheSameGuide() {
        #expect(SetupProgress(done: [.account, .profile]).next(after: .partner) == .friends)
        #expect(SetupProgress(done: [.account, .profile]).next(after: .friends) == nil)
    }

    @Test func withoutAnAccountOrAUsernameThereIsNothingToOffer() {
        #expect(SetupProgress(done: []).next(after: .account) == nil)
        #expect(SetupProgress(done: [.account]).next(after: .partner) == nil)
    }

    @Test func followsTheRealAccount() async throws {
        let server = FakeServer()
        let container = try AppDatabase.inMemory()
        let account = AccountStore(api: server.client())
        let pair = PairStore(context: container.mainContext, account: account, file: nil)
        let friends = FriendsStore(context: container.mainContext, account: account, file: nil)
        func done() -> Set<SetupStep> { SetupProgress(account: account, pair: pair, friends: friends).done }

        #expect(done().isEmpty)
        try await account.signIn(SignInRequest(identityToken: "a", nonce: "", name: "Alberto"))
        #expect(done() == [.account])
        try await friends.saveProfile(ProfileRequest(username: "alberto", sharesBooks: true, sharesScreen: true))
        try await friends.refresh()
        #expect(done() == [.account, .profile])
    }
}
