import Foundation
import Testing
@testable import MiMemento

@MainActor
struct CoverPaletteTests {
    private let url = URL(string: "https://example.com/portada.jpg")!

    private func book(_ url: URL?) -> SpineBook {
        SpineBook(id: UUID(), title: "Nada", author: "", length: nil, coverURL: url, rating: nil)
    }

    @Test func colorsAreKnownOnTheNextLaunch() throws {
        let name = "CoverPaletteTests"
        let defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
        defer { defaults.removePersistentDomain(forName: name) }

        let first = CoverPalette(defaults: defaults)
        #expect(!first.isReady(book(url)))
        first.store(SpineColor(hex: 0x24405F), for: url.absoluteString)
        #expect(first.isReady(book(url)))

        let next = CoverPalette(defaults: defaults)
        #expect(next.isReady(book(url)))
        #expect(next.color(for: book(url)) == SpineColor(hex: 0x24405F))
    }

    @Test func withoutCoverTheClothColorIsFinal() {
        let palette = CoverPalette(defaults: UserDefaults(suiteName: "CoverPaletteTests.empty")!)
        #expect(palette.isReady(book(nil)))
        #expect(palette.color(for: book(nil)) == book(nil).fallbackColor)
    }
}
