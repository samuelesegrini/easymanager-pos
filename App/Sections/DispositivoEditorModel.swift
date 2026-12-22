import Foundation
import Observation
import EMCoreDomain
import EMDesignSystem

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
            guard genere != oldValue, modello?.genere != genere else { return }
            if let primo = CatalogoModelli.modelli(genere).first { scegli(primo) }
        }
    }
    var driver: String {
        didSet {
            guard driver != oldValue, modello?.driver != driver else { return }
            modello = CatalogoModelli.primo(driver: driver)
        }
    }
    /// Il modello scelto nell'elenco. `nil` per un driver che l'elenco non ha.
    private(set) var modello: ModelloDispositivo?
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
    /// Quanti caratteri stanno su una riga.
    var colonne: Int
    /// La stampante economica che al posto degli accenti scrive ideogrammi.
    var senzaAccenti: Bool
    var matricola: String
    /// Il codice con cui la RT registra la carta, dove cambia da una all'altra.
    var codiceCarta: String
    /// Il titolare deve dire di sì prima di accendere una RT mai provata.
    var chiedeConferma = false
    /// I lettori registrati presso il servizio di pagamento.
    private(set) var lettori: [OnlineReader] = []
    var codiceLettore = ""
    private(set) var inCorso = false
    private(set) var chiusa = false
    var avviso: EMNoticeState?

    /// Il nome di un driver, per le righe che non dicono il modello.
    nonisolated static func modello(_ driver: String) -> String {
        CatalogoModelli.primo(driver: driver)?.titolo ?? driver
    }

    func scegli(_ nuovo: ModelloDispositivo) {
        // Il nome di una stampante Bluetooth e il lettore di un servizio non
        // sono indirizzi: cambiando filo, quello di prima non serve più.
        if modello?.connessione != nuovo.connessione || modello.map(Self.online) != Self.online(nuovo) {
            host = ""
        }
        modello = nuovo
        genere = nuovo.genere
        driver = nuovo.driver
        if let colonne = nuovo.colonne { self.colonne = colonne }
        lettori = []
    }

    private static func online(_ modello: ModelloDispositivo) -> Bool {
        HardwareComposer.fornitoriOnline.contains(modello.driver)
    }

    private let devices: any HardwareAdminData
    private let dispositivo: DeviceConfiguration?

    init(devices: any HardwareAdminData, dispositivo: DeviceConfiguration?) {
        self.devices = devices
        self.dispositivo = dispositivo
        self.nome = dispositivo?.name ?? ""
        self.genere = dispositivo?.kind ?? "receipt_printer"
        let driver = dispositivo?.driver ?? "epson_epos"
        self.driver = driver
        let modello = CatalogoModelli.modello(dispositivo?.model) ?? CatalogoModelli.primo(driver: driver)
        self.modello = modello
        self.host = dispositivo?.host ?? ""
        self.reparto = dispositivo?.department ?? ""
        self.attivo = dispositivo?.active ?? true
        self.stampaPreconti = dispositivo?.printsBill ?? false
        self.apreCassetto = dispositivo?.opensDrawer ?? false
        self.terminale = dispositivo?.terminalId ?? ""
        self.cassa = dispositivo?.cashRegisterId ?? "1"
        self.lrc = dispositivo?.lrcMode ?? "std"
        self.colonne = dispositivo?.paperColumns ?? modello?.colonne ?? 48
        self.senzaAccenti = dispositivo?.characterSet == "ascii"
        self.matricola = dispositivo?.serialNumber ?? ""
        self.codiceCarta = dispositivo?.cardPaymentCode.map(String.init) ?? ""
    }

    var nuovo: Bool { dispositivo == nil }

    /// Solo una stampante di comanda appartiene a un reparto.
    var vuoleReparto: Bool { genere == "receipt_printer" }

    var ePOS: Bool { genere == "payment_terminal" }
    /// Un POS sulla rete del locale, che vuole il codice del terminale.
    var protocollo17: Bool { driver == "ecr17" }
    var fornitoreOnline: Bool { HardwareComposer.fornitoriOnline.contains(driver) }
    /// Satispay non ha un lettore: niente da scegliere.
    var vuoleLettore: Bool { fornitoreOnline && driver != "satispay" }
    var bluetooth: Bool { modello?.connessione == .bluetooth }
    var vuoleIndirizzo: Bool { !fornitoreOnline }
    var vuoleCarta: Bool { ["escpos", "star"].contains(driver) }
    var vuoleMatricola: Bool { driver == "custom_xml" }
    var vuoleCodiceCarta: Bool { driver == "xonxoff_edit" }
    var sperimentale: Bool { modello?.provato != true }

    /// Una RT mai provata che sta per entrare in servizio, o che cambia driver.
    /// Una già accesa si modifica senza richiedere: il titolare ha già detto sì.
    private var accendeUnaRTSperimentale: Bool {
        genere == "fiscal_register" && attivo && sperimentale
            && !(dispositivo?.active == true && dispositivo?.driver == driver)
    }

    /// Il cassetto si collega a una stampante o al registratore. RCH no: il suo
    /// comando non è documentato e il driver lo rifiuta.
    var puoAprireCassetto: Bool { !ePOS && driver != "rch_printf" }

    /// Il codice del terminale: fino a otto cifre, stampate sullo scontrino del POS.
    private var terminaleValido: Bool { terminale.wholeMatch(of: /[0-9]{1,8}/) != nil }
    private var cassaValida: Bool { cassa.wholeMatch(of: /[0-9]{1,8}/) != nil }
    private var codiceCartaValido: Bool {
        codiceCarta.isEmpty || Int(codiceCarta).map { (1...99).contains($0) } == true
    }
    private var matricolaPulita: String { matricola.trimmingCharacters(in: .whitespaces).uppercased() }
    private var matricolaValida: Bool {
        matricolaPulita.isEmpty || matricolaPulita.wholeMatch(of: /[A-Z0-9]{1,20}/) != nil
    }
    private var repartoPulito: String { reparto.trimmingCharacters(in: .whitespaces) }

    var valido: Bool {
        !nome.trimmingCharacters(in: .whitespaces).isEmpty
            && (driver == "satispay" || !host.trimmingCharacters(in: .whitespaces).isEmpty)
            && !driver.trimmingCharacters(in: .whitespaces).isEmpty
            && (!vuoleReparto || stampaPreconti || !repartoPulito.isEmpty)
            && (!protocollo17 || (terminaleValido && cassaValida))
            && (!vuoleMatricola || matricolaValida)
            && (!vuoleCodiceCarta || codiceCartaValido)
    }

    /// - Parameter confermata: `true` dopo che il titolare ha accettato di
    ///   accendere una RT che nessuno ha ancora provato.
    func salva(confermata: Bool = false) async {
        guard confermata || !accendeUnaRTSperimentale else {
            chiedeConferma = true
            return
        }
        inCorso = true
        defer { inCorso = false }
        do {
            try await devices.save(DeviceConfiguration(
                id: dispositivo?.id ?? UUID(),
                name: nome.trimmingCharacters(in: .whitespaces),
                kind: genere,
                driver: driver.trimmingCharacters(in: .whitespaces),
                host: driver == "satispay" ? driver : host.trimmingCharacters(in: .whitespaces),
                department: vuoleReparto && !repartoPulito.isEmpty ? repartoPulito : nil,
                active: attivo,
                printsBill: vuoleReparto && stampaPreconti,
                opensDrawer: puoAprireCassetto && apreCassetto,
                terminalId: protocollo17 ? terminale : nil,
                cashRegisterId: protocollo17 ? cassa : nil,
                lrcMode: protocollo17 ? lrc : nil,
                model: modello?.id,
                connection: (modello?.connessione ?? .rete).rawValue,
                paperColumns: vuoleCarta ? colonne : nil,
                characterSet: vuoleCarta ? (senzaAccenti ? "ascii" : "pc858") : nil,
                serialNumber: vuoleMatricola && !matricolaPulita.isEmpty ? matricolaPulita : nil,
                cardPaymentCode: vuoleCodiceCarta ? Int(codiceCarta) : nil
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

    /// Legge i lettori registrati presso il servizio scelto.
    func cercaLettori() async {
        await conServizio { online in
            self.lettori = try await online.lettori(fornitore: self.driver)
            if self.lettori.isEmpty {
                self.avviso = EMNoticeState(.attesa, String(localized: "Nessun lettore registrato presso il servizio."))
            } else if self.host.isEmpty, self.lettori.count == 1 {
                self.host = self.lettori[0].id
            }
        }
    }

    /// Registra il lettore SumUp col codice che mostra sullo schermo.
    func abbinaLettore() async {
        await conServizio { online in
            let nome = self.nome.trimmingCharacters(in: .whitespaces)
            guard let lettore = try await online.abbina(
                fornitore: self.driver, codice: self.codiceLettore.trimmingCharacters(in: .whitespaces),
                nome: nome.isEmpty ? "EasyManager" : nome) else { return }
            self.lettori.append(lettore)
            self.host = lettore.id
            self.codiceLettore = ""
        }
    }

    private func conServizio(_ azione: (any PagamentiOnlineData) async throws -> Void) async {
        guard let online = devices.online else { return }
        inCorso = true
        avviso = nil
        defer { inCorso = false }
        do {
            try await azione(online)
        } catch AdminDataFailure.rejected(let motivo) where motivo != "forbidden" {
            // Qui il motivo è già una frase, del servizio o della funzione.
            avviso = EMNoticeState(.errore, motivo)
        } catch {
            avviso = EMNoticeState(.errore, error.messaggioPerOperatore)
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
