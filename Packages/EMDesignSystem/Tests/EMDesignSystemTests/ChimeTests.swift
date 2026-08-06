import Foundation
import Testing
@testable import EMDesignSystem

/// Il suono è dato, non un file: qui si prova che il dato sia un WAV valido.
///
/// Un `.caf` nel bundle sarebbe un blob che nessuno rivede in un diff, e
/// `AudioServicesPlaySystemSound` — l'unica alternativa senza file — a volume
/// non si comanda, che è precisamente ciò che il locale ci chiede di fare.
struct ChimeTests {
    @Test func theHeaderIsAWellFormedWav() {
        let data = EMChime.wav()
        func testo(_ range: Range<Int>) -> String {
            String(decoding: data[range], as: UTF8.self)
        }
        #expect(testo(0..<4) == "RIFF")
        #expect(testo(8..<12) == "WAVE")
        #expect(testo(12..<16) == "fmt ")
        #expect(testo(36..<40) == "data")
    }

    @Test func theDeclaredSizesMatchTheActualBytes() {
        let data = EMChime.wav()
        func intero(_ offset: Int) -> UInt32 {
            data[offset..<(offset + 4)].reversed()
                .reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }
        #expect(Int(intero(4)) == data.count - 8)     // chunk RIFF
        #expect(Int(intero(40)) == data.count - 44)   // chunk data
    }

    @Test func theDurationIsTheSumOfTheNotes() {
        let data = EMChime.wav(notes: [(hz: 880, seconds: 0.1)])
        let campioni = (data.count - 44) / 2
        #expect(campioni == Int(EMChime.sampleRate * 0.1))
    }

    // Un salto da zero all'ampiezza piena si sente come un clic, e in cucina un
    // clic e' indistinguibile da un rumore qualsiasi. L'inviluppo lo evita, e
    // qui si controlla che ci sia davvero.
    @Test func theSoundFadesInAndOutInsteadOfClicking() {
        let data = EMChime.wav(notes: [(hz: 880, seconds: 0.1)])
        func campione(_ i: Int) -> Int16 {
            let off = 44 + i * 2
            return Int16(bitPattern: UInt16(data[off]) | (UInt16(data[off + 1]) << 8))
        }
        let totale = (data.count - 44) / 2
        #expect(abs(Int(campione(0))) < 500)
        #expect(abs(Int(campione(totale - 1))) < 500)
        let picco = (0..<totale).map { abs(Int(campione($0))) }.max() ?? 0
        #expect(picco > 5000)
    }
}
