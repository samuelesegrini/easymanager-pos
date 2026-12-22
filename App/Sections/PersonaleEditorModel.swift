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

/// La scheda di un dispositivo, come stato che si può guidare.
@Observable
@MainActor
final class DispositivoEditorModel {
    /// I generi che lo schema accetta (`devices.kind`, migrazione `00002`).
    nonisolated static let generi = ["receipt_printer", "fiscal_register", "payment_terminal"]

    var nome: String
    /// Cambiare genere cambia anche il driver: quello di prima non lo pilota.
    var genere: String {
        didSet {
            guard genere != oldValue, !Self.driver(per: genere).contains(driver) else { return }
            driver = Self.driver(per: genere).first ?? ""
        }
    }
    var driver: String
    var host: String
    var reparto: String
    var attivo: Bool
    /// Stampa anche i preconti.
    var stampaPreconti: Bool
    /// Il cassetto dei contanti è collegato qui.
    var apreCassetto: Bool
    var terminale: String
    var cassa: String
    var lrc: String
    private(set) var inCorso = false
    private(set) var chiusa = false
    var avviso: EMNoticeState?

    /// I driver che sanno pilotare un genere.
    nonisolated static func driver(per genere: String) -> [String] {
        switch genere {
        case "receipt_printer": ["epson_epos"]
        case "fiscal_register": ["epson_fiscal", "rch_printf"]
        case "payment_terminal": ["ecr17"]
        default: []
        }
    }

    /// Il nome di un driver come lo riconosce chi ha l'apparecchio davanti.
    nonisolated static func modello(_ driver: String) -> String {
        switch driver {
        case "epson_epos": String(localized: "Epson TM (ePOS)")
        case "epson_fiscal": String(localized: "Epson RT")
        case "rch_printf": String(localized: "RCH (sperimentale)")
        case "ecr17": String(localized: "Protocollo 17 (sperimentale)")
        default: driver
        }
    }

    /// Quelli da proporre: i conosciuti, più quello già salvato se è un altro.
    var driverProposti: [String] {
        let noti = Self.driver(per: genere)
        return driver.isEmpty || noti.contains(driver) ? noti : noti + [driver]
    }

    private let devices: any HardwareAdminData
    private let dispositivo: DeviceConfiguration?

    init(devices: any HardwareAdminData, dispositivo: DeviceConfiguration?) {
        self.devices = devices
        self.dispositivo = dispositivo
        self.nome = dispositivo?.name ?? ""
        self.genere = dispositivo?.kind ?? "receipt_printer"
        self.driver = dispositivo?.driver ?? "epson_epos"
        self.host = dispositivo?.host ?? ""
        self.reparto = dispositivo?.department ?? ""
        self.attivo = dispositivo?.active ?? true
        self.stampaPreconti = dispositivo?.printsBill ?? false
        self.apreCassetto = dispositivo?.opensDrawer ?? false
        self.terminale = dispositivo?.terminalId ?? ""
        self.cassa = dispositivo?.cashRegisterId ?? "1"
        self.lrc = dispositivo?.lrcMode ?? "std"
    }

    var nuovo: Bool { dispositivo == nil }

    /// Solo una stampante di comanda appartiene a un reparto.
    var vuoleReparto: Bool { genere == "receipt_printer" }

    var ePOS: Bool { genere == "payment_terminal" }

    /// Il cassetto si collega a una stampante o al registratore. RCH no: il suo
    /// comando non è documentato e il driver lo rifiuta.
    var puoAprireCassetto: Bool { !ePOS && driver != "rch_printf" }

    /// Il codice del terminale: fino a otto cifre, stampate sullo scontrino del POS.
    private var terminaleValido: Bool { terminale.wholeMatch(of: /[0-9]{1,8}/) != nil }
    private var cassaValida: Bool { cassa.wholeMatch(of: /[0-9]{1,8}/) != nil }
    private var repartoPulito: String { reparto.trimmingCharacters(in: .whitespaces) }

    var valido: Bool {
        !nome.trimmingCharacters(in: .whitespaces).isEmpty
            && !host.trimmingCharacters(in: .whitespaces).isEmpty
            && !driver.trimmingCharacters(in: .whitespaces).isEmpty
            && (!vuoleReparto || stampaPreconti || !repartoPulito.isEmpty)
            && (!ePOS || (terminaleValido && cassaValida))
    }

    func salva() async {
        inCorso = true
        defer { inCorso = false }
        do {
            try await devices.save(DeviceConfiguration(
                id: dispositivo?.id ?? UUID(),
                name: nome.trimmingCharacters(in: .whitespaces),
                kind: genere,
                driver: driver.trimmingCharacters(in: .whitespaces),
                host: host.trimmingCharacters(in: .whitespaces),
                department: vuoleReparto && !repartoPulito.isEmpty ? repartoPulito : nil,
                active: attivo,
                printsBill: vuoleReparto && stampaPreconti,
                opensDrawer: puoAprireCassetto && apreCassetto,
                terminalId: ePOS ? terminale : nil,
                cashRegisterId: ePOS ? cassa : nil,
                lrcMode: ePOS ? lrc : nil
            ))
            chiusa = true
        } catch {
            // L'indice unico su un solo registratore fiscale attivo è la difesa
            // che conta: due RT accese insieme spaccherebbero i corrispettivi su
            // due dispositivi. L'errore di Postgres è illeggibile, quindi si
            // dice cosa è successo.
            avviso = EMNoticeState(.errore, messaggio(error))
        }
    }

    private func messaggio(_ failure: AdminDataFailure) -> String {
        guard failure == .rejected("23505") else { return failure.displayMessage }
        if genere == "fiscal_register" && attivo {
            return String(localized: """
                C'è già un registratore fiscale in servizio. Mettine uno fuori servizio \
                prima di accendere questo: due RT insieme spaccherebbero i corrispettivi \
                su due dispositivi.
                """)
        }
        return String(localized: """
            C'è già un altro dispositivo in servizio con lo stesso compito: i preconti, \
            il cassetto e il POS ne hanno uno solo. Toglilo da quello prima di darlo a questo.
            """)
    }
}
