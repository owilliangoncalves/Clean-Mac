import Foundation

/// Executa o `cmm` como administrador por meio do diálogo de senha do macOS.
/// Só serve para tarefas de manutenção fixas; nunca recebe texto livre do usuário.
enum Privileged {
    enum Failure: LocalizedError {
        case cancelled
        case failed(String)

        var errorDescription: String? {
            switch self {
            case .cancelled: return "Autorização cancelada."
            case .failed(let msg): return msg
            }
        }
    }

    static func shellQuote(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptQuote(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// SUDO_USER e SUDO_UID fazem o motor resolver o usuário real, não o root.
    /// `2>&1 || true` garante que a saída chegue mesmo quando o motor sai com código 1.
    static func command(binary: String, args: [String], user: String, uid: UInt32) -> String {
        let env = "SUDO_USER=\(shellQuote(user)) SUDO_UID=\(uid)"
        return "\(env) \(shellQuote(binary)) \(args.map(shellQuote).joined(separator: " ")) 2>&1 || true"
    }

    static func script(for command: String) -> String {
        "do shell script \"\(appleScriptQuote(command))\" with administrator privileges"
    }

    static func run(binary: String, args: [String]) async throws -> Data {
        let script = script(for: command(binary: binary, args: args, user: NSUserName(), uid: getuid()))
        return try await Task.detached(priority: .userInitiated) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            p.arguments = ["-e", script]
            let out = Pipe(), err = Pipe()
            p.standardOutput = out
            p.standardError = err
            try p.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            let errData = err.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            guard p.terminationStatus == 0 else {
                let msg = String(decoding: errData, as: UTF8.self)
                if msg.contains("-128") { throw Failure.cancelled }
                throw Failure.failed(msg.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return data
        }.value
    }
}
