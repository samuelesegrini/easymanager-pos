import Foundation

/// Un apparecchio che si compra, e con che cosa gli si parla.
///
/// Chi installa sa che cosa c'è scritto sulla scatola, non quale protocollo usa:
/// il modello lo sceglie lui, il resto lo propone l'elenco.
struct ModelloDispositivo: Identifiable, Equatable, Sendable {
    /// Finisce in `devices.model`: non si cambia dopo una versione.
    let id: String
    let marca: String
    let nome: String
    let genere: String
    let driver: String
    var connessione = Connessione.rete
    /// Quanti caratteri stanno su una riga, per le stampanti che lo vogliono sapere.
    var colonne: Int?
    /// Provato con noi su un apparecchio vero: vendita, reso e chiusura per una
    /// RT, una stampa per una stampante, un pagamento per un POS.
    var provato = false
    /// Che cosa va acceso o saputo prima.
    var nota: String?

    enum Connessione: String, Sendable { case rete, bluetooth }

    var titolo: String { "\(marca) \(nome)" }
}

/// I modelli che l'app propone.
///
/// Nessuno è ancora `provato`: i driver vengono da documenti pubblici e girano
/// contro apparecchi simulati. Uno diventa `provato` qui, dopo la prova vera.
enum CatalogoModelli {
    static func modelli(_ genere: String) -> [ModelloDispositivo] { tutti.filter { $0.genere == genere } }

    static func modello(_ id: String?) -> ModelloDispositivo? {
        id.flatMap { id in tutti.first { $0.id == id } }
    }

    /// Il primo modello che usa un driver, per le righe salvate prima dell'elenco.
    static func primo(driver: String) -> ModelloDispositivo? { tutti.first { $0.driver == driver } }

    static let tutti: [ModelloDispositivo] = stampanti + registratori + pos

    // MARK: Stampanti

    private static func stampante(
        _ id: String, _ marca: String, _ nome: String, _ driver: String = "escpos",
        _ colonne: Int = 48, nota: String? = nil
    ) -> ModelloDispositivo {
        ModelloDispositivo(id: id, marca: marca, nome: nome, genere: "receipt_printer",
                           driver: driver, colonne: colonne, nota: nota)
    }

    private static let stampanti: [ModelloDispositivo] = [
        ModelloDispositivo(
            id: "epson-epos", marca: "Epson", nome: "TM-m30, TM-T88 e TM-i (ePOS)",
            genere: "receipt_printer", driver: "epson_epos",
            nota: String(localized: "Nella pagina web della stampante va acceso ePOS-Print.")),
        stampante("epson-tm-t20", "Epson", "TM-T20 e TM-T82"),
        stampante("epson-tm-t88", "Epson", "TM-T88 (ESC/POS)", "escpos", 42),
        stampante("star-mcprint3", "Star", "mC-Print3", "star"),
        stampante("star-mcprint2", "Star", "mC-Print2", "star", 32),
        stampante("star-tsp100iv", "Star", "TSP100IV", "star"),
        stampante("star-tsp650", "Star", "TSP650II, TSP700II e TSP800II", "star",
                  nota: String(localized: "La TSP100 fino alla terza serie stampa solo immagini e non funziona.")),
        stampante("custom-kube", "Custom", "KUBE II, K3 e P3"),
        stampante("bixolon-srp", "Bixolon", "SRP-330, SRP-350 e SRP-Q300", "escpos", 42),
        stampante("citizen-ct", "Citizen", "CT-S310, CT-E351 e CT-E601"),
        stampante("sunmi-nt", "Sunmi", "NT311 e NT212"),
        stampante("xprinter-80", "Xprinter", "XP-N160, XP-Q200 e XP-T80"),
        stampante("rongta-80", "Rongta", "RP80, RP326 e RP850"),
        stampante("hprt-80", "HPRT", "TP80 e TP808"),
        stampante("munbyn-80", "Munbyn", "ITPP047 e ITPP129"),
        stampante("olivetti-prt", "Olivetti", "PRT 80 e PRT 100"),
        stampante("sewoo-80", "Sewoo", "SLK-TS100 e SLK-TS400"),
        stampante("escpos-80", String(localized: "Altra marca"), String(localized: "in rete, carta da 80 mm")),
        stampante("escpos-58", String(localized: "Altra marca"), String(localized: "in rete, carta da 58 mm"), "escpos", 32),
        ModelloDispositivo(
            id: "escpos-ble-80", marca: String(localized: "Altra marca"),
            nome: String(localized: "Bluetooth, carta da 80 mm"), genere: "receipt_printer",
            driver: "escpos", connessione: .bluetooth, colonne: 48, nota: notaBluetooth),
        ModelloDispositivo(
            id: "escpos-ble-58", marca: String(localized: "Altra marca"),
            nome: String(localized: "Bluetooth, carta da 58 mm"), genere: "receipt_printer",
            driver: "escpos", connessione: .bluetooth, colonne: 32, nota: notaBluetooth),
    ]

    private static var notaBluetooth: String {
        String(localized: "Serve il Bluetooth Low Energy (BLE, 4.0 o successivo). Le stampanti col solo Bluetooth classico l'iPad non le vede. Una stampante serve un iPad alla volta: per la cucina meglio la rete.")
    }

    // MARK: Registratori telematici

    private static let registratori: [ModelloDispositivo] = [
        ModelloDispositivo(
            id: "epson-fp", marca: "Epson", nome: "FP-81 II RT e FP-90 III RT",
            genere: "fiscal_register", driver: "epson_fiscal"),
        ModelloDispositivo(
            id: "epson-fp-xonxoff", marca: "Epson", nome: "FP-81 II RT e FP-90 III RT (XON/XOFF)",
            genere: "fiscal_register", driver: "xonxoff_epson",
            nota: String(localized: "Per le RT senza la pagina web. Il tecnico deve accendere il protocollo (SET 14/35 a 1) e la conferma di fine documento (SET 14/42). I resi si fanno dalla RT.")),
        ModelloDispositivo(
            id: "custom-rt", marca: "Custom", nome: "KUBE II-F, Q3X-F, BIG III e K3-F RT",
            genere: "fiscal_register", driver: "custom_xml",
            nota: String(localized: "Se la RT risponde solo cifrata, l'indirizzo comincia con https://.")),
        ModelloDispositivo(
            id: "rch-printf", marca: "RCH", nome: "Print!F e Wall RT",
            genere: "fiscal_register", driver: "rch_printf",
            nota: String(localized: "I resi e il cassetto si fanno dalla RT.")),
        ModelloDispositivo(
            id: "edit-xonxoff", marca: "EDIT", nome: String(localized: "RT con protocollo XON/XOFF"),
            genere: "fiscal_register", driver: "xonxoff_edit",
            nota: String(localized: "Sulla RT, menu 820, va accesa la riga di chiusura al PC. I resi e la chiusura di giornata si fanno dalla RT.")),
        ModelloDispositivo(
            id: "dtr-xonxoff", marca: "DTR", nome: "DCash, DPalm, DPrint e DFlex RT",
            genere: "fiscal_register", driver: "xonxoff_dtr",
            nota: String(localized: "Il tecnico deve scegliere Ethernet in SET FP PORT. I conti sospesi e gli altri importi non riscossi si fanno dalla RT.")),
    ]

    // MARK: POS

    private static let notaECR = String(localized: "Il collegamento alla cassa va attivato da chi ti fornisce il POS: chiedi il «Protocollo 17».")

    private static func protocollo17(_ id: String, _ marca: String, _ nome: String) -> ModelloDispositivo {
        ModelloDispositivo(id: id, marca: marca, nome: nome, genere: "payment_terminal",
                           driver: "ecr17", nota: notaECR)
    }

    private static let pos: [ModelloDispositivo] = [
        protocollo17("ecr17-ingenico", "Ingenico", "iCT, Desk, Move e AXIUM"),
        protocollo17("ecr17-pax", "PAX", "A35, A80, A920 e S920"),
        protocollo17("ecr17-verifone", "Verifone", "V200, V400 e VX"),
        protocollo17("ecr17-altri", String(localized: "Altra marca"), String(localized: "con Protocollo 17")),
        ModelloDispositivo(
            id: "sumup-solo", marca: "SumUp", nome: "Solo", genere: "payment_terminal", driver: "sumup",
            nota: String(localized: "Air e Solo Lite non accettano l'importo dalla cassa.")),
        ModelloDispositivo(
            id: "stripe-terminal", marca: "Stripe", nome: "S700, S710 e WisePOS E",
            genere: "payment_terminal", driver: "stripe",
            nota: String(localized: "Il lettore si registra prima nella dashboard di Stripe.")),
        ModelloDispositivo(
            id: "satispay", marca: "Satispay", nome: String(localized: "con QR sullo schermo"),
            genere: "payment_terminal", driver: "satispay",
            nota: String(localized: "Il cliente inquadra il QR che appare alla cassa.")),
    ]
}
