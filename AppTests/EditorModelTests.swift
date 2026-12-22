import Foundation
import Testing
import EMCore
import EMCoreDomain
@testable import EasyManager

/// Un archivio del personale che registra cosa gli è stato chiesto di scrivere.
private final class PersonaleDoppio: WorkforceAdminData, @unchecked Sendable {
    var failure: AdminDataFailure?
    private(set) var salvate: [StaffEdit] = []

    func all() async throws(AdminDataFailure) -> [Staff] {
        if let failure { throw failure }
        return []
    }
    func active() async throws(AdminDataFailure) -> [Staff] { try await all() }
    func save(_ edit: StaffEdit) async throws(AdminDataFailure) {
        if let failure { throw failure }
        salvate.append(edit)
    }
}

private final class DispositiviDoppio: HardwareAdminData, @unchecked Sendable {
    var failure: AdminDataFailure?
    private(set) var salvati: [DeviceConfiguration] = []

    func active() async throws(AdminDataFailure) -> [DeviceConfiguration] { salvati }
    func all() async throws(AdminDataFailure) -> [DeviceConfiguration] { salvati }
    func save(_ device: DeviceConfiguration) async throws(AdminDataFailure) {
        if let failure { throw failure }
        salvati.append(device)
    }
}

/// La scheda di una persona, guidata senza schermata.
@MainActor
@Suite("Scheda personale")
struct PersonaleEditorModelTests {
    @Test("Una persona nuova senza PIN non è salvabile")
    func aNewPersonWithoutAPinIsNotSavable() {
        let model = PersonaleEditorModel(workforce: PersonaleDoppio(), persona: nil)
        model.nome = "Rossi"

        // Senza PIN non potrebbe sbloccare niente: il pulsante resta spento.
        #expect(!model.valido)
    }

    @Test("Un PIN corto, non numerico o non confermato non passa")
    func aWeakOrUnconfirmedPinIsRefused() {
        let model = PersonaleEditorModel(workforce: PersonaleDoppio(), persona: nil)
        model.nome = "Rossi"

        model.pin = "12"; model.pinDiConferma = "12"
        #expect(!model.pinValido)

        model.pin = "12ab"; model.pinDiConferma = "12ab"
        #expect(!model.pinValido)

        model.pin = "1234"; model.pinDiConferma = "4321"
        #expect(!model.pinValido)

        model.pin = "1234"; model.pinDiConferma = "1234"
        #expect(model.pinValido)
    }

    @Test("Per chi c'è già, un PIN vuoto significa «lascia quello che c'è»")
    func anEmptyPinMeansKeepTheCurrentOne() {
        let model = PersonaleEditorModel(
            workforce: PersonaleDoppio(), persona: Staff.previewList[0]
        )
        model.nome = "Rossi"
        model.pin = ""

        #expect(model.valido)
    }

    @Test("Anagrafica e PIN partono in un gesto solo")
    func nameAndPinTravelTogether() async {
        let store = PersonaleDoppio()
        let model = PersonaleEditorModel(workforce: store, persona: nil)
        model.nome = "  Rossi  "
        model.pin = "1234"; model.pinDiConferma = "1234"
        model.permessi = ["prezzo_libero"]

        await model.salva()

        #expect(store.salvate.count == 1)
        #expect(store.salvate.first?.name == "Rossi")
        #expect(store.salvate.first?.pin == "1234")
        #expect(store.salvate.first?.permissions == ["prezzo_libero"])
        #expect(model.chiusa)
    }

    @Test("Un salvataggio rifiutato non chiude la scheda")
    func aRefusedSaveKeepsTheSheetOpen() async {
        let store = PersonaleDoppio()
        store.failure = .rejected("42501")
        let model = PersonaleEditorModel(workforce: store, persona: nil)
        model.nome = "Rossi"
        model.pin = "1234"; model.pinDiConferma = "1234"

        await model.salva()

        #expect(!model.chiusa)
        #expect(model.avviso != nil)
    }
}

/// La scheda di un dispositivo, guidata senza schermata.
@MainActor
@Suite("Scheda dispositivo")
struct DispositivoEditorModelTests {
    private func modello(_ store: DispositiviDoppio = DispositiviDoppio()) -> DispositivoEditorModel {
        DispositivoEditorModel(devices: store, dispositivo: nil)
    }

    @Test("Solo una stampante di comanda vuole un reparto")
    func onlyAReceiptPrinterWantsADepartment() {
        let model = modello()

        model.genere = "receipt_printer"
        #expect(model.vuoleReparto)

        model.genere = "fiscal_register"
        #expect(!model.vuoleReparto)
    }

    @Test("Una stampante senza reparto non è salvabile")
    func aPrinterWithoutADepartmentIsNotSavable() {
        let model = modello()
        model.nome = "Cucina"; model.host = "192.168.1.50"; model.genere = "receipt_printer"
        model.reparto = "   "

        #expect(!model.valido)

        model.reparto = "cucina"
        #expect(model.valido)
    }

    @Test("Una RT non porta reparto nemmeno se il campo è stato riempito")
    func aFiscalRegisterCarriesNoDepartment() async {
        let store = DispositiviDoppio()
        let model = DispositivoEditorModel(devices: store, dispositivo: nil)
        model.nome = "RT"; model.host = "192.168.1.60"
        model.reparto = "cucina"
        model.genere = "fiscal_register"

        await model.salva(confermata: true)

        #expect(store.salvati.first?.department == nil)
        #expect(model.chiusa)
    }

    @Test("Una seconda RT accesa lo dice, invece di mostrare l'errore di Postgres")
    func aSecondActiveFiscalRegisterIsExplained() async {
        let store = DispositiviDoppio()
        store.failure = .rejected("23505")
        let model = DispositivoEditorModel(devices: store, dispositivo: nil)
        model.nome = "RT"; model.host = "192.168.1.60"
        model.genere = "fiscal_register"; model.attivo = true

        await model.salva(confermata: true)

        #expect(!model.chiusa)
        #expect(model.avviso?.text.contains("registratore fiscale in servizio") == true)
    }

    @Test("Per una stampante rifiutata parla il vocabolario, non il codice")
    func aRefusedPrinterSpeaksTheVocabulary() async {
        let store = DispositiviDoppio()
        store.failure = .unavailable("timeout")
        let model = DispositivoEditorModel(devices: store, dispositivo: nil)
        model.nome = "Cucina"; model.host = "192.168.1.50"; model.reparto = "cucina"

        await model.salva()

        #expect(model.avviso?.text == AdminDataFailure.unavailable("timeout").displayMessage)
    }
}
