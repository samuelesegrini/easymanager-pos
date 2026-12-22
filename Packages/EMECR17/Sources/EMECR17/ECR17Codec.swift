/// Un pezzo di conversazione con il terminale.
enum ECR17Event: Equatable {
    /// Il terminale ha ricevuto il messaggio.
    case acknowledged
    /// Il terminale ha ricevuto un messaggio guasto, e non l'ha eseguito.
    case refused
    /// Un testo di cortesia: «inserire carta», «attendere».
    case progress
    case message(ECR17Message)
    /// Un messaggio con il carattere di controllo sbagliato.
    case corrupted
}

/// Le buste dei messaggi: delimitatori e carattere di controllo.
struct ECR17Codec {
    static let stx: UInt8 = 0x02
    static let etx: UInt8 = 0x03
    static let soh: UInt8 = 0x01
    static let eot: UInt8 = 0x04
    static let ack: UInt8 = 0x06
    static let nak: UInt8 = 0x15
    /// Oltre questa misura non è un messaggio: è un dispositivo che parla altro.
    static let maxMessage = 4096

    let mode: ECR17LRCMode
    private var buffer: [UInt8] = []

    init(mode: ECR17LRCMode) {
        self.mode = mode
    }

    static func lrc(_ payload: [UInt8], mode: ECR17LRCMode) -> UInt8 {
        var value: UInt8 = 0x7F
        if mode.includesSTX { value ^= stx }
        for byte in payload { value ^= byte }
        if mode.includesETX { value ^= etx }
        return value
    }

    /// Un messaggio applicativo pronto da mandare.
    func frame(_ payload: [UInt8]) -> [UInt8] {
        [Self.stx] + payload + [Self.etx, Self.lrc(payload, mode: mode)]
    }

    /// Una conferma o un rifiuto.
    func control(_ code: UInt8) -> [UInt8] {
        // Qui lo `STX` non c'è, quindi non può entrare nel conto.
        var value: UInt8 = 0x7F ^ code
        if mode.includesETX { value ^= Self.etx }
        return [code, Self.etx, value]
    }

    /// Aggiunge i byte arrivati dalla rete, comunque li abbia spezzati.
    mutating func append(_ bytes: [UInt8]) {
        buffer += bytes
    }

    /// Il prossimo evento completo, `nil` se manca ancora qualcosa.
    mutating func next() -> ECR17Event? {
        while let first = buffer.first {
            switch first {
            case Self.ack, Self.nak:
                // Seguono `ETX` e il controllo. Quest'ultimo non si verifica: i
                // terminali non sono d'accordo su come farlo, e il codice basta.
                guard buffer.count >= 2 else { return nil }
                if buffer[1] == Self.etx {
                    guard buffer.count >= 3 else { return nil }
                    buffer.removeFirst(3)
                } else {
                    buffer.removeFirst()
                }
                return first == Self.ack ? .acknowledged : .refused
            case Self.soh:
                guard let end = buffer.firstIndex(of: Self.eot) else {
                    guard discardOverflow() else { return nil }
                    return .corrupted
                }
                buffer.removeFirst(end + 1)
                return .progress
            case Self.stx:
                guard let end = buffer.firstIndex(of: Self.etx) else {
                    guard discardOverflow() else { return nil }
                    return .corrupted
                }
                guard buffer.count > end + 1 else { return nil }
                let payload = Array(buffer[1..<end])
                let check = buffer[end + 1]
                buffer.removeFirst(end + 2)
                return check == Self.lrc(payload, mode: mode)
                    ? .message(ECR17Message(bytes: payload)) : .corrupted
            default:
                buffer.removeFirst()
            }
        }
        return nil
    }

    private mutating func discardOverflow() -> Bool {
        guard buffer.count > Self.maxMessage else { return false }
        buffer.removeAll()
        return true
    }
}
