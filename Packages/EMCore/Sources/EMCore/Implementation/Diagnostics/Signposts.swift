internal import EMCoreDomain
#if canImport(os)
import os

/// Osservabilità condivisa di EMCore.
///
/// - `signposter`: intervalli per il Time Profiler (Points of Interest) — *dove*
///   se ne va il tempo. Ogni intervallo prende un id fresco (`makeSignpostID()`)
///   per non confondersi con operazioni omonime che girano in parallelo.
/// - `logger`: unified logging — *cosa* è successo. La categoria si filtra nella
///   console di Xcode; l'interpolazione è privata di default, gli identificatori
///   operativi vanno marcati `.public`, i dati personali restano privati.
let signposter = OSSignposter(subsystem: "com.easymanager.emcore",
                              category: .pointsOfInterest)

let logger = Logger(subsystem: "com.easymanager.emcore", category: "realtime")
#else

// Su Linux girano solo le prove d'integrazione della CI, accanto al Supabase
// locale: li' `os` non esiste, e misure e diario non li legge nessuno.
struct SilentSignposter: Sendable {
    struct Interval: Sendable {}

    func makeSignpostID() -> Interval { Interval() }
    func beginInterval(_ name: StaticString, id: Interval, _ message: String = "") -> Interval { id }
    func endInterval(_ name: StaticString, _ interval: Interval) {}
}

struct SilentLogger: Sendable {
    struct Message: ExpressibleByStringInterpolation {
        enum Privacy { case `public`, `private` }

        struct StringInterpolation: StringInterpolationProtocol {
            init(literalCapacity: Int, interpolationCount: Int) {}
            mutating func appendLiteral(_ literal: String) {}
            mutating func appendInterpolation<Value>(_ value: Value, privacy: Privacy = .private) {}
        }

        init(stringLiteral value: String) {}
        init(stringInterpolation: StringInterpolation) {}
    }

    func debug(_ message: Message) {}
    func info(_ message: Message) {}
    func error(_ message: Message) {}
}

let signposter = SilentSignposter()
let logger = SilentLogger()
#endif
