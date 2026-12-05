import Foundation

/// Opções de análise repassadas ao `cmm`. A limpeza reanalisa com as mesmas
/// opções, então o que o usuário viu é o que o motor encontra de novo.
struct ScanOptions: Codable, Equatable {
    var downloadsOlderDays = 30
    var downloadsMinSize = "10MB"
    var largeMinSize = "500MB"
    var largeOlderDays = 180
    var largeLimit = 50
    var largePath = ""
    var xcodeArchives = false
    var includeSimulators = false
    var includeLatestBackups = false
    /// Códigos de idioma separados por vírgula, por exemplo "pt, pt_BR".
    var keepLanguages = ""

    var keepLanguageList: [String] {
        keepLanguages.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    var args: [String] {
        var a = ["--downloads-older-days", String(downloadsOlderDays),
                 "--downloads-min-size", downloadsMinSize,
                 "--large-min-size", largeMinSize,
                 "--large-older-days", String(largeOlderDays),
                 "--large-limit", String(largeLimit)]
        if !largePath.isEmpty { a += ["--path", largePath] }
        if xcodeArchives { a.append("--xcode-archives") }
        if includeSimulators { a.append("--include-simulators") }
        if includeLatestBackups { a.append("--include-latest") }
        for lang in keepLanguageList { a += ["--keep-language", lang] }
        return a
    }
}

@MainActor
final class OptionsStore: ObservableObject {
    private let defaults: UserDefaults
    private static let key = "scanOptions"

    @Published var options: ScanOptions {
        didSet {
            if let data = try? JSONEncoder().encode(options) { defaults.set(data, forKey: Self.key) }
        }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(ScanOptions.self, from: data) {
            options = saved
        } else {
            options = ScanOptions()
        }
    }
}
