import Foundation

/// La corsia seriale di un singolo dispositivo fisico.
///
/// Un dispositivo hardware è una risorsa a un posto solo: due comande spedite
/// insieme alla stessa TM-88 si intrecciano nel buffer e ne esce carta da
/// buttare; due scontrini aperti insieme sulla stessa RT sono un problema più
/// serio. La corsia mette in fila i comandi **per dispositivo**, così due
/// stampanti diverse restano parallele e la stessa stampante no.
///
/// ## Perché la corsia sta nell'hub e non nel driver
///
/// Perché l'identità che va bloccata è il **dispositivo**, non l'oggetto. Niente
/// impedisce all'app di costruire due `EpsonPrintDevice(host:)` per lo stesso
/// indirizzo IP: se la serializzazione stesse nell'isolamento del driver, due
/// istanze non si serializzerebbero fra loro e la stampante vedrebbe comunque
/// due flussi. La chiave è ``HardwareDeviceID``, ed è per questo che l'hub
/// rifiuta due dispositivi che dichiarano lo stesso identificativo.
///
/// ## Cancellazione
///
/// Cancellare chi aspetta **non** cancella il comando già partito. È voluto:
/// abbandonare a metà un documento fiscale già in scrittura sulla RT lascia il
/// dispositivo in uno stato che nessuno sa più leggere. Chi aspetta smette di
/// aspettare; chi sta scrivendo finisce di scrivere.
actor DeviceLane {
    private var tail: Task<Void, Never>?

    /// Esegue il blocco quando la corsia è libera, in ordine di arrivo.
    ///
    /// - Parameter body: Il comando da mandare al dispositivo.
    /// - Returns: Ciò che restituisce il comando.
    /// - Throws: L'errore del comando, invariato.
    func run<T: Sendable>(_ body: sending @escaping () async throws -> T) async throws -> T {
        let previous = tail
        let work = Task {
            await previous?.value
            return try await body()
        }
        tail = Task { _ = try? await work.value }
        return try await work.value
    }
}
