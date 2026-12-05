import SwiftUI

enum Category: String, CaseIterable, Identifiable {
    case cache, logs, ai, xcode, mail, downloads, trash, quarantine, broken
    var id: String { rawValue }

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
        }
    }

    var detail: String {
        switch self {
        case .cache: return "Arquivos temporários que os apps recriam sozinhos."
        case .logs: return "Registros e relatórios de falhas antigos."
        case .ai: return "Caches de Claude, Codex, Cursor e similares."
        case .xcode: return "DerivedData, suporte a dispositivos e caches."
        case .mail: return "Anexos já baixados pelo app Mail."
        case .downloads: return "Arquivos grandes parados há mais de 30 dias."
        case .trash: return "Esvazia a Lixeira. Esta ação é permanente."
        case .quarantine: return "Registro do Gatekeeper dos arquivos baixados."
        case .broken: return "Itens que apontam para programas inexistentes."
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
        }
    }

    /// Só categorias sem risco vêm marcadas; as demais exigem revisão.
    var selectedByDefault: Bool {
        switch self {
        case .cache, .logs, .ai, .xcode, .quarantine: return true
        default: return false
        }
    }

    var needsReview: Bool { !selectedByDefault }
}

func formatBytes(_ n: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
}
