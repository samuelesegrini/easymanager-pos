import Foundation
import Observation
import EMCoreDomain
import EMDesignSystem

/// La scheda di una persona, come stato che si può guidare.
///
/// Le due regole che contano stanno qui: anagrafica e PIN si salvano in un
/// gesto solo, e un PIN che il server rifiuterebbe non parte nemmeno.
@Observable
@MainActor
final class PersonaleEditorModel {
    var nome: String
    var permessi: Set<String>
    var attivo: Bool
    var pin = ""
    var pinDiConferma = ""
    private(set) var inCorso = false
    private(set) var chiusa = false
    var avviso: EMNoticeState?

    private let workforce: any WorkforceAdminData
    private let persona: Staff?

    init(workforce: any WorkforceAdminData, persona: Staff?) {
        self.workforce = workforce
        self.persona = persona
        self.nome = persona?.name ?? ""
        self.permessi = Set(persona?.permissions ?? [])
        self.attivo = persona?.active ?? true
    }

    /// `true` quando si sta assumendo qualcuno di nuovo.
    var nuova: Bool { persona == nil }

    var titolo: String {
        nuova ? String(localized: "Nuova persona") : (persona?.name ?? "")
    }

    /// Le stesse due regole del server (`00029`), qui solo per disabilitare il
    /// pulsante invece di far arrivare l'errore dopo il viaggio.
    var pinValido: Bool {
        pin.count >= 4 && pin.allSatisfy(\.isNumber) && pin == pinDiConferma
    }

    var valido: Bool {
        guard !nome.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        // Per una persona nuova il PIN è obbligatorio: senza, non potrebbe
        // sbloccare niente. Per una che c'è già, vuoto significa «lascia
        // quello che c'è».
        if nuova { return pinValido }
        return pin.isEmpty || pinValido
    }

    func salva() async {
        inCorso = true
        defer { inCorso = false }
        do {
            // Anagrafica e PIN in un gesto solo: separati, una caduta di rete
            // fra i due lascia la persona aggiornata e il PIN quello di prima.
            try await workforce.save(StaffEdit(
                id: persona?.id,
                name: nome.trimmingCharacters(in: .whitespaces),
                permissions: Array(permessi).sorted(),
                active: attivo,
                pin: pin
            ))
            chiusa = true
        } catch {
            avviso = EMNoticeState(.errore, error)
        }
    }
}
