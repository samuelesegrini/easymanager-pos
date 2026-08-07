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

    // I due test sopra leggono solo i quattro tag ASCII e le due dimensioni di
    // chunk: mai il corpo del sub-chunk "fmt ". Si può mutare AudioFormat da 1
    // a 3, NumChannels da 1 a 2, BitsPerSample da 16 a 8 — quei due test
    // restano verdi lo stesso, perché non guardano lì. Qui si legge ogni campo
    // rimasto al suo offset esatto, little-endian, com'e' scritto da
    // `EMChime.wav`.
    @Test func theFormatChunkDescribesPcm16BitMonoAtTheDeclaredSampleRate() {
        let data = EMChime.wav()
        func intero(_ offset: Int) -> UInt32 {
            data[offset..<(offset + 4)].reversed()
                .reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        }
        func corto(_ offset: Int) -> UInt16 {
            data[offset..<(offset + 2)].reversed()
                .reduce(UInt16(0)) { ($0 << 8) | UInt16($1) }
        }
        #expect(Int(intero(16)) == 16)                            // Subchunk1Size
        #expect(Int(corto(20)) == 1)                              // AudioFormat: PCM
        #expect(Int(corto(22)) == 1)                              // NumChannels: mono
        #expect(Int(intero(24)) == Int(EMChime.sampleRate))       // SampleRate
        #expect(Int(intero(28)) == Int(EMChime.sampleRate) * 2)   // ByteRate
        #expect(Int(corto(32)) == 2)                              // BlockAlign
        #expect(Int(corto(34)) == 16)                             // BitsPerSample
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
        // Il campione 0 vale zero per costruzione - sin(2*pi*hz*0) = 0 - con o
        // senza inviluppo, quindi controllare solo quello non prova che
        // l'attacco esista: forzando attacco = 1.0 (nessuna rampa) in
        // EMChime.swift questo assert restava verde comunque. Il primo picco
        // del seno a 880 Hz cade a t = 0,284 ms, dentro i 5 ms di attacco: li'
        // l'inviluppo lo smorza a circa il 6% dell'ampiezza piena (~1200 su
        // ~19660). Si guarda quindi il massimo assoluto nel primo
        // millisecondo, non il primo campione: senza rampa salirebbe a circa
        // 19600, con la rampa resta sotto la soglia.
        let primoMillisecondo = Int(EMChime.sampleRate / 1000)
        let piccoIniziale = (0..<primoMillisecondo).map { abs(Int(campione($0))) }.max() ?? 0
        #expect(piccoIniziale < 4000)
        #expect(abs(Int(campione(totale - 1))) < 500)
        let picco = (0..<totale).map { abs(Int(campione($0))) }.max() ?? 0
        #expect(picco > 15000)
    }
}
