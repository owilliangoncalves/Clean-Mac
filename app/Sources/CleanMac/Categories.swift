import SwiftUI

enum Category: String, CaseIterable, Identifiable {
    case cache, logs, ai, xcode, mail, downloads, trash, quarantine, broken, system
    case large, backups, languages, binaries
    case leftovers
    case debris
    var id: String { rawValue }

    /// Categorias da seção "Limpeza" (rotina) e da seção "Revisar" (exige decisão).
    static let cleanup: [Category] = [.cache, .logs, .ai, .debris, .xcode, .mail, .downloads, .trash, .quarantine, .broken, .system]
    static let review: [Category] = [.large, .backups, .languages, .binaries]
    static let apps: [Category] = [.leftovers]

    /// Nome do ícone em gravura (app/icon/glyphs); coincide com o identificador da categoria.
    var glyph: String { rawValue }

    var title: String {
        switch self {
        case .cache: return "Caches de apps"
        case .logs: return "Logs e relatórios"
        case .ai: return "Lixo de apps de IA"
        case .xcode: return "Arquivos do Xcode"
        case .mail: return "Anexos do Mail"
        case .downloads: return "Downloads antigos"
        case .trash: return "Lixeira"
        case .quarantine: return "Histórico de downloads"
        case .broken: return "Itens de login quebrados"
        case .system: return "Caches e logs do sistema"
        case .large: return "Arquivos grandes e antigos"
        case .backups: return "Backups do iPhone e iPad"
        case .languages: return "Idiomas não usados"
        case .binaries: return "Apps com código duplicado"
        case .leftovers: return "Sobras de apps removidos"
        case .debris: return "Detritos de apps"
        }
    }

    var detail: String {
        switch self {
        case .cache: return "Arquivos temporários que os apps recriam sozinhos."
        case .logs: return "Registros e relatórios de falhas antigos."
        case .ai: return "Caches de Claude, Codex, Cursor e similares."
        case .xcode: return "DerivedData, suporte a dispositivos e caches."
        case .mail: return "Anexos já baixados pelo app Mail."
        case .downloads: return "Arquivos grandes parados há tempo na pasta Downloads."
        case .trash: return "Esvazia a Lixeira. Esta ação é permanente."
        case .quarantine: return "Registro do Gatekeeper dos arquivos baixados."
        case .broken: return "Itens que apontam para programas inexistentes."
        case .system: return "Arquivos da pasta /Library e de /var/log."
        case .large: return "Arquivos enormes que você não abre há meses."
        case .backups: return "O backup mais recente de cada aparelho é preservado."
        case .languages: return "Altera apps assinados; eles podem precisar ser reinstalados."
        case .binaries: return "Apps com código Intel e Apple Silicon. Remove só a parte Intel; o app continua assinado. Os que não dá para reduzir ficam só listados."
        case .leftovers: return "Caches, preferências e dados de apps que não estão mais instalados."
        case .debris: return "Caches de apps (Slack, Discord, VS Code), do compilador e da GPU. Só com os apps fechados; tudo se refaz sozinho. A mídia do Telegram aparece para você escolher."
        }
    }

    var symbol: String {
        switch self {
        case .cache: return "internaldrive"
        case .logs: return "doc.text"
        case .ai: return "sparkles"
        case .xcode: return "hammer"
        case .mail: return "envelope"
        case .downloads: return "arrow.down.circle"
        case .trash: return "trash"
        case .quarantine: return "shield"
        case .broken: return "link.badge.plus"
        case .system: return "gearshape"
        case .large: return "externaldrive.badge.minus"
        case .backups: return "iphone"
        case .languages: return "globe"
        case .binaries: return "cpu"
        case .leftovers: return "questionmark.folder"
        case .debris: return "wind"
        }
    }

    var color: Color {
        switch self {
        case .cache: return .blue
        case .logs: return .gray
        case .ai: return .purple
        case .xcode: return .cyan
        case .mail: return .indigo
        case .downloads: return .orange
        case .trash: return .red
        case .quarantine: return .green
        case .broken: return .pink
        case .system: return .teal
        case .large: return .brown
        case .backups: return .mint
        case .languages: return .yellow
        case .binaries: return .gray
        case .leftovers: return .orange
        case .debris: return Color(red: 0.80, green: 0.62, blue: 0.38)
        }
    }

    /// Só categorias sem risco vêm marcadas; as demais exigem revisão.
    var selectedByDefault: Bool {
        switch self {
        case .cache, .logs, .ai, .debris, .xcode, .quarantine, .system: return true
        default: return false
        }
    }

    enum Badge { case review, caution }

    var badge: Badge? {
        switch self {
        case .languages: return .caution
        default: return selectedByDefault ? nil : .review
        }
    }
}

func formatBytes(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
}
