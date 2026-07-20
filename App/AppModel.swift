import Foundation
import Observation
import EMCore
import Supabase

@Observable
@MainActor
final class AppModel {
    enum Phase: Equatable {
        case loading
        case needsSetup          // nessuna sessione: configurare la postazione
        case locked(Station)     // postazione nota, serve il PIN di una persona
        case ready(Station, Staff)
    }

    private(set) var phase: Phase = .loading
    var lastError: String?

    let client: SupabaseClient

    init(client: SupabaseClient = SupabaseConfig.makeClient()) {
        self.client = client
    }

    func start() async {
        do {
            _ = try await client.auth.session   // sessione persistita dal SDK
            let station = try await StationRepository(client: client).myStation()
            phase = .locked(station)
        } catch {
            phase = .needsSetup
        }
    }

    func configure(email: String, password: String) async {
        do {
            _ = try await client.auth.signIn(email: email, password: password)
            let station = try await StationRepository(client: client).myStation()
            lastError = nil
            phase = .locked(station)
        } catch {
            lastError = "Accesso postazione fallito: \(error.localizedDescription)"
        }
    }

    func unlock(staff: Staff, pin: String) async {
        guard case .locked(let station) = phase else { return }
        do {
            if try await PinService(client: client).verify(staffId: staff.id, pin: pin) {
                lastError = nil
                phase = .ready(station, staff)
            } else {
                lastError = "PIN errato"
            }
        } catch {
            lastError = "Verifica PIN fallita: \(error.localizedDescription)"
        }
    }

    func lock() {
        if case .ready(let station, _) = phase { phase = .locked(station) }
    }
}

#if DEBUG
extension AppModel {
    /// Modello fermo in una fase precisa per le preview. Sta in questo file
    /// perché il setter di `phase` è privato al file.
    static func preview(_ phase: Phase, error: String? = nil) -> AppModel {
        let m = AppModel()
        m.phase = phase
        m.lastError = error
        return m
    }
}
#endif
