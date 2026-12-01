import SwiftUI

public struct FileType: Hashable, Sendable {
    public let label: String
    public let rgb: UInt32

    public static let types: [String: FileType] = {
        let table: [(String, UInt32, [String])] = [
            ("TS", 0x3178C6, ["ts", "mts", "cts"]), ("TSX", 0x2B8FB3, ["tsx", "jsx"]), ("JS", 0xB89A00, ["js", "mjs", "cjs"]),
            ("{}", 0x8A6A1F, ["json", "jsonc"]), ("MD", 0x555550, ["md", "mdx", "markdown"]), ("CSS", 0x7B4FC4, ["css", "scss", "sass", "less"]),
            ("<>", 0xD2572E, ["html", "htm", "xml"]), ("SW", 0xE2552E, ["swift"]), ("PY", 0x3A70A8, ["py"]), ("RS", 0x9C5A2C, ["rs"]),
            ("GO", 0x0A8FB0, ["go"]), ("YML", 0xA13D63, ["yml", "yaml", "toml"]), ("$_", 0x3C7A3C, ["sh", "bash", "zsh", "fish"]),
            ("IMG", 0x2E8C6E, ["png", "jpg", "jpeg", "gif", "webp", "heic", "ico"]), ("SVG", 0xC77A12, ["svg"]),
        ]
        var types: [String: FileType] = [:]
        for (label, rgb, extensions) in table {
            for ext in extensions { types[ext] = FileType(label: label, rgb: rgb) }
        }
        return types
    }()

    public static func of(_ path: String) -> FileType? {
        let name = path.split(separator: "/").last.map(String.init) ?? path
        guard let dot = name.lastIndex(of: "."), dot != name.startIndex else { return nil }
        return types[name[name.index(after: dot)...].lowercased()]
    }
}

@MainActor
public struct FileTypeIcon: View {
    let type: FileType?
    let folder: Bool
    let size: CGFloat

    public init(_ path: String, folder: Bool = false, size: CGFloat = 16) {
        type = folder ? nil : FileType.of(path)
        self.folder = folder
        self.size = size
    }

    public var body: some View {
        Canvas { canvas, box in
            let k = box.width / 24
            canvas.scaleBy(x: k, y: k)
            let stroke = StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)
            if folder {
                canvas.stroke(Self.folder, with: .color(Palette.text2.color), style: stroke)
                return
            }
            canvas.stroke(Self.page, with: .color(Palette.text3.color), style: stroke)
            guard let type else { return }
            let wide = type.label.count > 2
            let badge = CGRect(x: 3, y: 12.2, width: wide ? 15 : 12, height: 7.6)
            canvas.fill(Path(roundedRect: badge, cornerRadius: 2), with: .color(Token.fixed(type.rgb << 8 | 0xFF).color))
            let text = Text(type.label).font(.system(size: wide ? 5.6 : 6.6, weight: .heavy)).foregroundStyle(.white)
            canvas.draw(text, at: CGPoint(x: badge.midX, y: badge.midY))
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    nonisolated static let page: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 14, y: 2.75))
        p.addLine(to: CGPoint(x: 6.75, y: 2.75))
        p.addArc(tangent1End: CGPoint(x: 4.75, y: 2.75), tangent2End: CGPoint(x: 4.75, y: 4.75), radius: 2)
        p.addLine(to: CGPoint(x: 4.75, y: 19.25))
        p.addArc(tangent1End: CGPoint(x: 4.75, y: 21.25), tangent2End: CGPoint(x: 6.75, y: 21.25), radius: 2)
        p.addLine(to: CGPoint(x: 17.25, y: 21.25))
        p.addArc(tangent1End: CGPoint(x: 19.25, y: 21.25), tangent2End: CGPoint(x: 19.25, y: 19.25), radius: 2)
        p.addLine(to: CGPoint(x: 19.25, y: 8))
        p.closeSubpath()
        p.move(to: CGPoint(x: 14, y: 2.75))
        p.addLine(to: CGPoint(x: 14, y: 8))
        p.addLine(to: CGPoint(x: 19.25, y: 8))
        return p
    }()

    nonisolated static let folder: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 3.5, y: 7.5))
        p.addArc(tangent1End: CGPoint(x: 3.5, y: 5.5), tangent2End: CGPoint(x: 5.5, y: 5.5), radius: 2)
        p.addLine(to: CGPoint(x: 9.5, y: 5.5))
        p.addLine(to: CGPoint(x: 11.5, y: 7.5))
        p.addLine(to: CGPoint(x: 18.5, y: 7.5))
        p.addArc(tangent1End: CGPoint(x: 20.5, y: 7.5), tangent2End: CGPoint(x: 20.5, y: 9.5), radius: 2)
        p.addLine(to: CGPoint(x: 20.5, y: 17.5))
        p.addArc(tangent1End: CGPoint(x: 20.5, y: 19.5), tangent2End: CGPoint(x: 18.5, y: 19.5), radius: 2)
        p.addLine(to: CGPoint(x: 5.5, y: 19.5))
        p.addArc(tangent1End: CGPoint(x: 3.5, y: 19.5), tangent2End: CGPoint(x: 3.5, y: 17.5), radius: 2)
        p.closeSubpath()
        return p
    }()
}
