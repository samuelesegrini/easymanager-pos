import Foundation
import Testing
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
@testable import EasyManager

/// Una sala che tiene tutto in memoria e registra cosa le è stato chiesto.
private final class SalaDoppio: FloorAdminData, @unchecked Sendable {
    var layoutValue: FloorLayout
    var failure: AdminDataFailure?
    private(set) var saleSalvate: [(id: UUID, name: String, sort: Int)] = []
    private(set) var saleEliminate: [UUID] = []
    private(set) var tavoliSalvati: [(name: String, seats: Int, shape: String)] = []
    private(set) var tavoliEliminati: [UUID] = []
    private(set) var coperti: [(roomID: UUID, cents: Int)] = []
    private(set) var banchi: [(roomID: UUID, isCounter: Bool)] = []

    init(layout: FloorLayout = FloorLayout(rooms: [], tables: [])) {
        self.layoutValue = layout
    }

    private func guardFailure() throws(AdminDataFailure) {
        if let failure { throw failure }
    }

    func layout() async throws(AdminDataFailure) -> FloorLayout {
        try guardFailure()
        return layoutValue
    }
    func rooms() async throws(AdminDataFailure) -> [Room] {
        try guardFailure()
        return layoutValue.rooms
    }
    func openTables() async throws(AdminDataFailure) -> [TableStatus] {
        try guardFailure()
        return layoutValue.tables
    }
    func saveRoom(id: UUID, name: String, sort: Int) async throws(AdminDataFailure) {
        try guardFailure()
        saleSalvate.append((id, name, sort))
    }
    func deleteRoom(id: UUID) async throws(AdminDataFailure) {
        try guardFailure()
        saleEliminate.append(id)
    }
    func saveTable(
        id: UUID, roomID: UUID, name: String, seats: Int,
        posX: Double, posY: Double, shape: String
    ) async throws(AdminDataFailure) {
        try guardFailure()
        tavoliSalvati.append((name, seats, shape))
    }
    func deleteTable(id: UUID) async throws(AdminDataFailure) {
        try guardFailure()
        tavoliEliminati.append(id)
    }
    func setCoverCharge(roomID: UUID, cents: Int) async throws(AdminDataFailure) {
        try guardFailure()
        coperti.append((roomID, cents))
    }
    func setCounterRoom(roomID: UUID, isCounter: Bool) async throws(AdminDataFailure) {
        try guardFailure()
        banchi.append((roomID, isCounter))
    }
}

/// La pianta del locale, guidata senza schermata.
@MainActor
@Suite("Sale e tavoli")
struct SalaEditorModelTests {
    @Test("Sale e tavoli arrivano da una lettura sola")
    func roomsAndTablesComeFromOneRead() async {
        let store = SalaDoppio(layout: FloorLayout(
            rooms: [.previewSala], tables: TableStatus.previewMix
        ))
        let model = SalaEditorModel(tables: store)

        await model.carica()

        #expect(model.sale.count == 1)
        #expect(!model.caricamento)
        #expect(model.avviso == nil)
    }

    @Test("Una lettura fallita spegne l'attesa e lo dice in italiano")
    func aFailedReadClearsTheSpinnerAndSaysSoInItalian() async {
        let store = SalaDoppio()
        store.failure = .unavailable("timeout")
        let model = SalaEditorModel(tables: store)

        await model.carica()

        #expect(!model.caricamento)
        #expect(model.avviso?.text == AdminDataFailure.unavailable("timeout").displayMessage)
    }

    @Test("Una sala senza nome non si salva")
    func anUnnamedRoomIsNotSaved() {
        let model = SalaSchedaModel(tables: SalaDoppio(), sala: nil)
        model.nome = "   "

        #expect(!model.puoSalvare)
    }

    @Test("Una sala nuova si scrive e la scheda si chiude")
    func aNewRoomIsWrittenAndTheSheetCloses() async {
        let store = SalaDoppio()
        let model = SalaSchedaModel(tables: store, sala: nil)
        model.nome = "  Dehors  "

        await model.salva()

        #expect(store.saleSalvate.count == 1)
        // Il nome si salva ripulito: gli spazi ai bordi non sono parte del nome.
        #expect(store.saleSalvate.first?.name == "Dehors")
        #expect(model.chiusa)
    }

    @Test("Una sala con conti nello storico non si elimina, e lo spiega")
    func aRoomWithBillsInHistoryIsNotDeleted() async {
        let store = SalaDoppio()
        store.failure = .rejected("23503")
        let model = SalaSchedaModel(tables: store, sala: .previewSala)

        await model.elimina()

        #expect(!model.chiusa)
        #expect(model.avviso?.text.contains("storico") == true)
    }

    @Test("Una sala mai salvata non si elimina")
    func anUnsavedRoomIsNotDeleted() async {
        let store = SalaDoppio()
        let model = SalaSchedaModel(tables: store, sala: nil)

        await model.elimina()

        #expect(store.saleEliminate.isEmpty)
        #expect(!model.chiusa)
    }

    @Test("Un tavolo con lo stesso nome nella stessa sala non passa")
    func aDuplicateTableNameInTheSameRoomIsRefused() async {
        let store = SalaDoppio()
        store.failure = .rejected("23505")
        let model = TavoloEditorModel(tables: store, sala: .previewSala, tavolo: nil)
        model.nome = "12"

        await model.salva()

        #expect(!model.chiusa)
        #expect(model.avviso?.text.contains("già un tavolo") == true)
    }
}

/// Il coperto delle sale, guidato senza schermata.
@MainActor
@Suite("Coperto delle sale")
struct CopertoSaleModelTests {
    @Test("Il coperto salvato si rilegge dal server, non dal campo")
    func theSavedCoverChargeIsReadBackFromTheServer() async {
        let store = SalaDoppio(layout: FloorLayout(rooms: [.previewSala], tables: []))
        let model = CopertoSaleModel(floor: store)
        await model.carica()

        await model.salva(sala: .previewSala, centesimi: 250)

        #expect(store.coperti.count == 1)
        #expect(store.coperti.first?.cents == 250)
        #expect(model.avviso == nil)
    }

    @Test("Un coperto rifiutato si dice, e la sala si rilegge comunque")
    func aRefusedCoverChargeIsReportedAndTheRoomIsRead() async {
        let store = SalaDoppio(layout: FloorLayout(rooms: [.previewSala], tables: []))
        store.failure = .rejected("42501")
        let model = CopertoSaleModel(floor: store)

        await model.salva(sala: .previewSala, centesimi: 250)

        #expect(model.avviso?.contains("Coperto non salvato") == true)
        // Il messaggio è quello del vocabolario, non il ponte NSError.
        #expect(model.avviso?.contains("AdminDataFailure") == false)
    }
}

/// I dispositivi della postazione, guidati senza schermata.
@MainActor
@Suite("Dispositivi")
struct HardwareAdminModelTests {
    @Test("Una lettura fallita non azzera i dispositivi già noti")
    func aFailedReadDoesNotEmptyTheKnownDevices() async {
        var store = PreviewHardwareAdminData()
        let model = HardwareAdminModel(
            devices: store, dispositivi: DeviceConfiguration.previewList
        )
        store.failure = .unavailable("timeout")
        let modelloCaduto = HardwareAdminModel(
            devices: store, dispositivi: DeviceConfiguration.previewList
        )

        await model.ricarica()
        await modelloCaduto.ricarica()

        #expect(!model.dispositivi.isEmpty)
        // È il punto: la rete cade e i dispositivi restano a schermo.
        #expect(!modelloCaduto.dispositivi.isEmpty)
    }

    @Test("Le stampanti sono un sottoinsieme, non una seconda lettura")
    func printersAreASubsetNotASecondRead() {
        let model = HardwareAdminModel(
            devices: PreviewHardwareAdminData(),
            dispositivi: DeviceConfiguration.previewList
        )

        #expect(model.stampanti.allSatisfy { $0.kind == "receipt_printer" })
        #expect(model.stampanti.count <= model.dispositivi.count)
    }
}
