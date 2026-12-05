// Ferramenta de desenho dos ícones do CleanMac (compilada por make-icon.sh e make-glyphs.sh).
//   tool layer <camada.png>              camada de arte (tela cheia, sem fundo) do pacote AppIcon.icon
//   tool glyphs <pasta> [folha.png]      ícones internos em gravura (placas de cor chapada)
// O fundo azul do ícone do app está em AppIcon.icon/icon.json; o macOS aplica máscara, margem e sombra.
import AppKit

let args = CommandLine.arguments
guard args.count > 2 else {
    FileHandle.standardError.write(Data("uso: tool layer <camada.png> | tool glyphs <pasta> [folha.png]\n".utf8))
    exit(1)
}
switch args[1] {
case "layer":
    try renderLayer(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
case "glyphs":
    let dir = URL(fileURLWithPath: args[2])
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    for spec in glyphSpecs {
        for px in [64, 128, 256] {
            try renderGlyph(spec, px: px).representation(using: .png, properties: [:])!
                .write(to: dir.appendingPathComponent("\(spec.name)-\(px).png"))
        }
    }
    if args.count > 3 {
        try glyphSheet(glyphSpecs).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[3]))
    }
default:
    FileHandle.standardError.write(Data("modo desconhecido: \(args[1])\n".utf8))
    exit(1)
}
