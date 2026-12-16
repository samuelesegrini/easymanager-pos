internal import EMCoreDomain
internal import Foundation
import Supabase

/// La verifica del PIN di un membro del personale, lato server.
///
/// Il confronto avviene interamente nel database via RPC `verify_pin`: il PIN
/// viaggia solo verso il server e l'hash non lo lascia mai. L'app riceve
/// unicamente l'esito booleano.
struct PinService: Sendable {
    let client: SupabaseClient
    /// Crea il servizio sul client Supabase condiviso.
    init(client: SupabaseClient) { self.client = client }

    /// Verifica il PIN di un membro del personale.
    ///
    /// Il PIN viaggia solo verso la RPC; l'hash non lascia mai il server.
    /// - Parameters:
    ///   - staffId: Il membro del personale (``Staff/id``) che si sta sbloccando.
    ///   - pin: Il PIN digitato.
    /// Dalla migrazione `00036`, su una postazione autenticata un PIN corretto
    /// apre anche il turno lato server (e chiude quello di prima). Ripetere la
    /// chiamata dopo un errore di rete è innocuo: vince l'ultimo turno aperto.
    /// - Returns: `true` se il PIN è corretto.
    /// - Throws: Un errore di rete o dell'RPC se la verifica non può essere eseguita.
    func verify(staffId: UUID, pin: String) async throws -> Bool {
        try await client.rpc("verify_pin", params: RPCParams.postgres([
            "staff_id": staffId,
            "pin": pin,
        ])).execute().value
    }
}
