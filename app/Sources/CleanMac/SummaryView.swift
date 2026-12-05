import SwiftUI

/// Visão geral: o disco e o que cada área do app tem a oferecer, sem rodar nada pesado sozinha.
struct SummaryView: View {
    @ObservedObject var cleanup: CleanupModel
    @ObservedObject var apps: AppsModel
    @ObservedObject var models: ModelsModel
    let go: (AppSection, Bool) -> Void

    private var unusedApps: Int { apps.apps.filter { $0.isUnused(days: 180) }.count }

    private var cleanupValue: String {
        if case .results = cleanup.phase { return formatBytes(cleanup.selectedSize) }
        return "—"
    }
    private var cleanupCaption: String {
        if case .results = cleanup.phase { return "da seleção segura, pronta para limpar" }
        return "ainda não analisado"
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                DiskRing(free: cleanup.diskFree, total: cleanup.diskTotal, size: 190).padding(.top, 24)

                Button { go(.cleanup, true) } label: {
                    Label("Análise inteligente", systemImage: "wand.and.stars").font(.headline).frame(width: 220, height: 28)
                }
                .buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut(.defaultAction)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], spacing: 12) {
                    StatCard(title: "Limpeza", glyph: "broom", symbol: AppSection.cleanup.symbol, color: .blue,
                             value: cleanupValue, caption: cleanupCaption) { go(.cleanup, false) }
                    StatCard(title: "Aplicativos", glyph: "apps", symbol: AppSection.apps.symbol, color: .indigo,
                             value: apps.apps.isEmpty ? "—" : "\(apps.apps.count)",
                             caption: apps.apps.isEmpty ? "lendo…" : "\(unusedApps) sem uso há 6 meses · \(formatBytes(apps.apps.reduce(0) { $0 + $1.size }))") {
                        go(.apps, false)
                    }
                    StatCard(title: "Modelos de IA", glyph: "models", symbol: AppSection.models.symbol, color: .purple,
                             value: models.models.isEmpty ? "—" : formatBytes(models.totalSize),
                             caption: models.models.isEmpty ? "nenhum modelo local" : "\(models.models.count) modelos no disco") {
                        go(.models, false)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .task {
            cleanup.refreshDisk()
            async let a: Void = apps.apps.isEmpty ? apps.load() : ()
            async let m: Void = models.models.isEmpty ? models.load() : ()
            _ = await (a, m)
        }
    }
}

struct StatCard: View {
    let title: String
    let glyph: String
    let symbol: String
    let color: Color
    let value: String
    let caption: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    GlyphTile(name: glyph, size: 34, fallbackSymbol: symbol, fallbackColor: color)
                    Text(title).font(.headline)
                }
                Text(value).font(.system(size: 28, weight: .semibold, design: .rounded)).monospacedDigit()
                Text(caption).font(.callout).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }
}
