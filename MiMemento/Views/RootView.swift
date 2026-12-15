import SwiftUI

struct RootView: View {
    var body: some View {
        TabView {
            Tab("Biblioteca", systemImage: "books.vertical.fill") { LibraryView() }
            Tab("Estadísticas", systemImage: "chart.bar.fill") { StatsView() }
            Tab("Ajustes", systemImage: "gearshape.fill") { SettingsView() }
        }
    }
}

#Preview {
    RootView().modelContainer(AppDatabase.preview)
}
