import Testing
import EMCore
import EMCoreDomain
import EMDesignSystem
import EMHardwareKit
import EMFiscalIT
import EMMoney
import EMInventory
import EMInventoryUI
import EMKitchenDisplay
import EMKitchenDisplayUI
import EMReservations
import EMReservationsUI
@testable import EasyManager

/// L'invariante di **tutti** i vocabolari di stato, in un posto solo.
///
/// Prima ogni vocabolario si portava dietro i propri due test copiati a mano.
/// Un vocabolario nuovo aggiunto senza copiarli violava l'invariante in
/// silenzio — e i piani che seguono ne aggiungeranno altri (il costo in
/// magazzino, i permessi, gli esiti della chiusura Z).
///
/// Sta nel target app perché è l'unico posto che vede tutti i pacchetti
/// insieme: le conformanze sono sparse per forza, visto che ognuna deve stare
/// dove sta la conversione.
@Suite struct VocabolariDiStatoTests {
    /// Ogni vocabolario resta leggibile **quando il colore non arriva**.
    ///
    /// Daltonismo, sole a picco su un iPad in dehors, uno schermo sbiadito dopo
    /// tre anni di servizio: quel che resta è il simbolo e quel che il lettore
    /// pronuncia. Due stati che condividono il simbolo, in quel momento, sono
    /// lo stesso stato.
    @Test func ogniVocabolarioSiLeggeSenzaColore() {
        let difetti = [
            EMKitchenDisplay.OrderLineStatus.difetti(),
            WaitLevel.difetti(),
            ExpiryLevel.difetti(),
            EMReservations.ReservationStatus.difetti(),
            TransmissionStatus.difetti(),
            OrderStatus.difetti(),
            FiscalTransmission.difetti(),
        ].flatMap { $0 }

        #expect(difetti.isEmpty, "\(difetti.joined(separator: "\n"))")
    }

    /// Il controllo di cui sopra sarebbe vuoto e verde anche se qualcuno
    /// togliesse le conformanze: qui si pretende che i casi ci siano davvero.
    @Test func nessunVocabolarioEVuoto() {
        #expect(EMKitchenDisplay.OrderLineStatus.allCases.count == 4)
        #expect(WaitLevel.allCases.count == 3)
        #expect(ExpiryLevel.allCases.count == 3)
        #expect(EMReservations.ReservationStatus.allCases.count == 4)
        #expect(TransmissionStatus.allCases.count == 3)
        #expect(OrderStatus.allCases.count == 3)
        #expect(FiscalTransmission.allCases.count == 3)
    }

    /// La prova che il controllo morde: un vocabolario finto con due stati che
    /// condividono il simbolo deve risultare rotto.
    ///
    /// Senza questa, `difetti()` potrebbe tornare sempre vuoto per un errore e
    /// i test sopra passerebbero lo stesso — è esattamente il modo in cui un
    /// controllo dà confidenza senza darne.
    @Test func ilControlloPrendeDavveroUnDifetto() {
        #expect(!VocabolarioRotto.difetti().isEmpty)
        #expect(VocabolarioRotto.difetti().contains { $0.contains("clock") })
    }
}

/// Solo per il test qui sopra: due stati con lo stesso simbolo.
private enum VocabolarioRotto: CaseIterable, Sendable, VocabolarioDiStato {
    case uno, due

    var status: EMStatus {
        switch self {
        case .uno: EMStatus(role: .attesa, symbol: "clock", label: "Uno")
        case .due: EMStatus(role: .urgenza, symbol: "clock", label: "Due")
        }
    }
}
