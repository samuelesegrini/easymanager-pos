internal import EMCoreDomain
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
