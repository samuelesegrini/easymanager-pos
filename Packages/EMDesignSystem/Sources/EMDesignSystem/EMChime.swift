// Packages/EMDesignSystem/Sources/EMDesignSystem/EMChime.swift
public import Foundation

/// Il richiamo sonoro della cucina, costruito in memoria invece che caricato.
///
/// `AudioServicesPlaySystemSound` — quello che il KDS usava — suona al volume
/// della suoneria e non si comanda; l'unica alternativa è un `AVAudioPlayer`, che
/// vuole dei byte. Sintetizzarli costa quaranta righe, si verifica con un test e
/// tiene il pacchetto senza risorse, invece di aggiungere un binario che nessuno
/// può rivedere leggendo un diff.
public enum EMChime {
    /// La frequenza di campionamento del WAV prodotto.
    public static let sampleRate: Double = 44_100

    /// Le due note del richiamo: un intervallo che si sente sopra il rumore di
    /// una cucina senza essere sgradevole al decimo turno.
    public static let noteRichiamo: [(hz: Double, seconds: Double)] =
        [(880, 0.09), (1174.66, 0.12)]

    /// Un WAV PCM a 16 bit, mono, con le note indicate in sequenza.
    /// - Parameter notes: frequenza in hertz e durata in secondi di ogni nota.
    public static func wav(notes: [(hz: Double, seconds: Double)] = noteRichiamo) -> Data {
        var campioni: [Int16] = []
        for nota in notes {
            let quanti = Int(sampleRate * nota.seconds)
            guard quanti > 0 else { continue }
            for i in 0..<quanti {
                let t = Double(i) / sampleRate
                // 5 ms di attacco e decadimento fino a zero: senza, il salto da
                // silenzio ad ampiezza piena si sente come un clic.
                let attacco = min(1, t / 0.005)
                let decadimento = 1 - (Double(i) / Double(quanti))
                let valore = sin(2 * .pi * nota.hz * t) * attacco * decadimento * 0.6
                campioni.append(Int16(valore * Double(Int16.max)))
            }
        }

        var data = Data()
        func scrivi32(_ v: UInt32) {
            data.append(UInt8(truncatingIfNeeded: v))
            data.append(UInt8(truncatingIfNeeded: v >> 8))
            data.append(UInt8(truncatingIfNeeded: v >> 16))
            data.append(UInt8(truncatingIfNeeded: v >> 24))
        }
        func scrivi16(_ v: UInt16) {
            data.append(UInt8(truncatingIfNeeded: v))
            data.append(UInt8(truncatingIfNeeded: v >> 8))
        }

        let byteAudio = UInt32(campioni.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        scrivi32(36 + byteAudio)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        scrivi32(16)                              // lunghezza del chunk fmt
        scrivi16(1)                               // PCM non compresso
        scrivi16(1)                               // mono
        scrivi32(UInt32(sampleRate))
        scrivi32(UInt32(sampleRate) * 2)          // byte al secondo
        scrivi16(2)                               // allineamento di blocco
        scrivi16(16)                              // bit per campione
        data.append(contentsOf: Array("data".utf8))
        scrivi32(byteAudio)
        for c in campioni { scrivi16(UInt16(bitPattern: c)) }
        return data
    }
}
