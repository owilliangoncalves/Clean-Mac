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

    private var usedPercent: Int {
        cleanup.diskTotal > 0 ? Int((Double(cleanup.diskTotal - cleanup.diskFree) / Double(cleanup.diskTotal) * 100).rounded()) : 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                VStack(alignment: .leading, spacing: Theme.Space.s) {
                    Text(formatBytes(cleanup.diskFree)).font(.plate(44)).foregroundStyle(Theme.ink)
                    Text("livres de \(formatBytes(cleanup.diskTotal)) · \(usedPercent)% ocupado")
                        .font(.callout).foregroundStyle(Theme.muted)
                }
                DiskPlate(free: cleanup.diskFree, total: cleanup.diskTotal)

                Button { go(.cleanup, true) } label: { Text("Analisar") }
                    .buttonStyle(.primary).keyboardShortcut(.defaultAction)

                VStack(spacing: 0) {
                    Rule()
                    OverviewRow(title: "Limpeza", glyph: "broom", symbol: AppSection.cleanup.symbol,
                                value: cleanupValue, caption: cleanupCaption) { go(.cleanup, false) }
                    OverviewRow(title: "Aplicativos", glyph: "apps", symbol: AppSection.apps.symbol,
                                value: apps.apps.isEmpty ? "—" : "\(apps.apps.count)",
                                caption: apps.apps.isEmpty ? "lendo…"
                                    : "\(unusedApps) sem uso há 6 meses, \(formatBytes(apps.apps.reduce(0) { $0 + $1.size })) no total") {
                        go(.apps, false)
                    }
                    OverviewRow(title: "Modelos de IA", glyph: "models", symbol: AppSection.models.symbol,
                                value: models.models.isEmpty ? "—" : formatBytes(models.totalSize),
                                caption: models.models.isEmpty ? "nenhum modelo local" : "\(models.models.count) modelos no disco") {
                        go(.models, false)
                    }
                }
            }
            .padding(.horizontal, Theme.Space.xxl).padding(.vertical, Theme.Space.xxl)
            .frame(maxWidth: 680, alignment: .leading)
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

/// Uma linha da lista do Resumo: ícone, nome com legenda e o número à direita.
struct OverviewRow: View {
    let title: String
    let glyph: String
    let symbol: String
    let value: String
    let caption: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Theme.Space.l) {
                GlyphTile(name: glyph, size: 40, fallbackSymbol: symbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(caption).font(.callout).foregroundStyle(Theme.muted).lineLimit(1)
                }
                Spacer()
                Text(value).font(.plate(22)).foregroundStyle(Theme.ink)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .padding(.vertical, Theme.Space.m).padding(.horizontal, Theme.Space.xs)
            .background(hovering ? Theme.surface : .clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .overlay(alignment: .bottom) { Rule() }
    }
}
