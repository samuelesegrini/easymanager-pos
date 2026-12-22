import EMHardwareKit
import Foundation

/// Traduce un documento nei byte che la stampante esegue.
struct ReceiptEncoder {
    let profile: ReceiptPrinterProfile

    /// Il documento intero, dall'azzeramento al taglio.
    func document(_ document: PrintDocument) -> [UInt8] {
        var bytes = start
        bytes += block(document.title, big: true)
        if let subtitle = document.subtitle { bytes += block(subtitle, big: false) }
        bytes += [Self.lineFeed]
        for line in document.lines {
            let quantity = line.quantity.map { "\($0) x " } ?? ""
            bytes += block((line.indented ? "  " : "") + quantity + line.text, big: line.emphasis == .big)
        }
        bytes += [Self.lineFeed, Self.lineFeed, Self.lineFeed]
        if document.cutAtEnd { bytes += cut }
        return bytes
    }

    /// L'impulso al cassetto collegato alla stampante.
    var drawerPulse: [UInt8] {
        switch profile.language {
        case .escPOS: [0x1B, 0x70, 0x00, 0x32, 0xFA]
        case .star: [0x07]
        }
    }

    private static let lineFeed: UInt8 = 0x0A

    /// Azzera la stampante e sceglie la tabella dei caratteri. `FS .` spegne i
    /// caratteri a due byte, accesi di fabbrica su molte stampanti economiche.
    private var start: [UInt8] {
        switch profile.language {
        case .escPOS: [0x1B, 0x40, 0x1C, 0x2E, 0x1B, 0x74, 19]
        case .star: [0x1B, 0x40, 0x1B, 0x1D, 0x74, 4]
        }
    }

    private var cut: [UInt8] {
        switch profile.language {
        case .escPOS: [0x1D, 0x56, 0x42, 0x00]
        case .star: [0x1B, 0x64, 0x03]
        }
    }

    /// Doppia altezza e doppia larghezza. Per Star si usano i due comandi
    /// separati, che capiscono anche le stampanti ad aghi da cucina.
    private func size(big: Bool) -> [UInt8] {
        switch profile.language {
        case .escPOS: [0x1D, 0x21, big ? 0x11 : 0x00]
        case .star: [0x1B, 0x57, big ? 1 : 0, 0x1B, 0x68, big ? 1 : 0]
        }
    }

    private func block(_ text: String, big: Bool) -> [UInt8] {
        let width = big ? profile.columns / 2 : profile.columns
        let rows = text.split(whereSeparator: \.isNewline).flatMap { wrap(printable(String($0)), to: width) }
        guard !rows.isEmpty else { return [] }
        return size(big: big) + rows.flatMap { $0 + [Self.lineFeed] } + size(big: false)
    }

    /// Va a capo fra le parole. Una parola più lunga della riga si spezza: una
    /// stampante che tronca in silenzio farebbe sparire una nota in cucina.
    private func wrap(_ bytes: [UInt8], to width: Int) -> [[UInt8]] {
        let indent = Array(bytes.prefix { $0 == 0x20 }.prefix(width / 2))
        var rows: [[UInt8]] = []
        var row = indent
        for word in bytes.split(separator: 0x20) {
            var word = word
            if row.count > indent.count {
                if row.count + 1 + word.count <= width {
                    row += [0x20] + word
                    continue
                }
                rows.append(row)
                row = indent
            }
            while indent.count + word.count > width {
                let room = width - indent.count
                rows.append(indent + word.prefix(room))
                word = word.dropFirst(room)
            }
            row += word
        }
        if row.count > indent.count { rows.append(row) }
        return rows
    }

    // MARK: - Caratteri

    /// I byte di una riga. I caratteri di controllo diventano spazi: una nota
    /// scritta da una persona non deve poter comandare la stampante.
    private func printable(_ text: String) -> [UInt8] {
        text.precomposedStringWithCanonicalMapping.flatMap { character -> [UInt8] in
            if let byte = character.asciiValue { return [(0x20...0x7E).contains(byte) ? byte : 0x20] }
            if let plain = Self.typography[character] { return Array(plain.utf8) }
            if profile.characters == .pc858, let byte = Self.pc858[character] { return [byte] }
            return ascii(character)
        }
    }

    private func ascii(_ character: Character) -> [UInt8] {
        if let accented = Self.apostrophes[character] { return Array(accented.utf8) }
        if character == "€" { return Array("EUR".utf8) }
        let folded = String(character)
            .folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        let bytes = Array(folded.utf8)
        return bytes.allSatisfy { (0x20...0x7E).contains($0) } ? bytes : [0x3F]
    }

    private static let typography: [Character: String] = [
        "’": "'", "‘": "'", "“": "\"", "”": "\"", "–": "-", "—": "-", "…": "...", "\u{A0}": " ", "•": "-",
    ]

    private static let apostrophes: [Character: String] = [
        "à": "a'", "è": "e'", "é": "e'", "ì": "i'", "ò": "o'", "ù": "u'",
        "À": "A'", "È": "E'", "É": "E'", "Ì": "I'", "Ò": "O'", "Ù": "U'",
    ]

    /// La tabella 858 dalla posizione 128. I due spazi sono caratteri invisibili.
    private static let pc858: [Character: UInt8] = {
        let table = "ÇüéâäàåçêëèïîìÄÅÉæÆôöòûùÿÖÜø£Ø×ƒáíóúñÑªº¿®¬½¼¡«»░▒▓│┤ÁÂÀ©╣║╗╝¢¥┐└┴┬├─┼ãÃ╚╔╩╦╠═╬¤ðÐÊËÈ€ÍÎÏ┘┌█▄¦Ì▀ÓßÔÒõÕµþÞÚÛÙýÝ¯´ ±‗¾¶§÷¸°¨·¹³²■ "
        return Dictionary(
            zip(table, UInt8(128)...UInt8(255)).filter { $0.0 != " " }, uniquingKeysWith: { first, _ in first }
        )
    }()
}
