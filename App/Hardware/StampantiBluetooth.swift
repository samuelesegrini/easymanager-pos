@preconcurrency import CoreBluetooth
import EMESCPOS
import EMHardwareKit
import Foundation
import Observation

/// Il filo Bluetooth LE di una stampante.
///
/// La stampante si riconosce dal **nome con cui si annuncia**: iOS dà a ogni
/// iPad un identificativo diverso per lo stesso apparecchio, e la configurazione
/// è una sola per tutto il locale.
struct BluetoothPrinterConnection: PrinterConnection {
    let nome: String

    var identifier: String { "bluetooth-\(nome)" }
    var endpoint: HardwareEndpoint? { nil }

    func send(_ bytes: [UInt8], replyLength: Int, timeout: Duration) async throws -> [UInt8] {
        try await CanaleBluetooth.per(nome).manda(bytes, risposta: replyLength, attesa: timeout)
    }
}

/// Dove scrivere, fra i servizi che una stampante espone.
///
/// Non esiste uno standard: ogni fabbricante del modulo radio ne ha uno suo, e
/// questi sono quelli che si trovano nelle stampanti termiche in commercio.
enum ServiziStampante {
    struct Porta: Equatable, Sendable {
        let servizio: String
        let scrittura: String
        let risposta: String?
    }

    static let noti: [Porta] = [
        Porta(servizio: "18F0", scrittura: "2AF1", risposta: "2AF0"),
        Porta(servizio: "FF00", scrittura: "FF02", risposta: "FF01"),
        Porta(servizio: "FFF0", scrittura: "FFF2", risposta: "FFF1"),
        Porta(servizio: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2",
              scrittura: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F",
              risposta: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F"),
        Porta(servizio: "49535343-FE7D-4AE5-8FA9-9FAFD205E455",
              scrittura: "49535343-8841-43F4-A8D4-ECBE34729BB3",
              risposta: "49535343-1E4D-4BD9-BA61-23C647249616"),
    ]

    static var identificativi: [CBUUID] { noti.map { CBUUID(string: $0.servizio) } }

    /// La porta di un servizio, se ha la caratteristica su cui si scrive.
    static func porta(servizio: String, caratteristiche: Set<String>) -> Porta? {
        noti.first { $0.servizio == servizio.uppercased() && caratteristiche.contains($0.scrittura) }
    }
}

/// La connessione a una stampante, tenuta aperta fra una stampa e l'altra.
///
/// `@unchecked Sendable`: tutto lo stato si tocca solo sulla sua coda, che è
/// anche quella su cui CoreBluetooth chiama il delegato.
final class CanaleBluetooth: NSObject, @unchecked Sendable {
    private struct Lavoro {
        let id = UUID()
        let byte: [UInt8]
        let risposta: Int
        let attesa: Duration
        let continuazione: CheckedContinuation<[UInt8], any Error>
        var mandati = 0
        var ricevuti: [UInt8] = []
        var inAttesaDiRisposta = false
    }

    @MainActor private static var canali: [String: CanaleBluetooth] = [:]

    @MainActor static func per(_ nome: String) -> CanaleBluetooth {
        if let canale = canali[nome] { return canale }
        let canale = CanaleBluetooth(nome: nome)
        canali[nome] = canale
        return canale
    }

    /// Quanto si aspetta di trovare la stampante e di finire di scrivere.
    private static let limite: Duration = .seconds(15)
    /// Dopo quanto riposo si libera la stampante, che serve un iPad alla volta.
    private static let riposo: Duration = .seconds(20)

    private let nome: String
    private let coda = DispatchQueue(label: "com.easymanager.bluetooth")
    private var centrale: CBCentralManager?
    private var stampante: CBPeripheral?
    private var scrittura: CBCharacteristic?
    private var sospesi: [Lavoro] = []
    private var ultimoUso = ContinuousClock.now

    private init(nome: String) { self.nome = nome }

    func manda(_ byte: [UInt8], risposta: Int, attesa: Duration) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { continuazione in
            coda.async { [self] in
                let lavoro = Lavoro(byte: byte, risposta: risposta, attesa: attesa, continuazione: continuazione)
                sospesi.append(lavoro)
                if sospesi.count == 1 { comincia() }
            }
        }
    }

    // MARK: Un lavoro alla volta

    private func comincia() {
        guard let lavoro = sospesi.first else { return riposa() }
        dopo(Self.limite) { [self] in
            // Chi aspetta già solo la risposta ha un limite suo.
            guard sospesi.first?.id == lavoro.id, sospesi.first?.inAttesaDiRisposta == false else { return }
            fallisci(.notReachable(endpoint: nome))
        }
        procedi()
    }

    private func procedi() {
        guard !sospesi.isEmpty else { return }
        guard let centrale else {
            // Nasce qui e non all'avvio: è lei che fa comparire la domanda sul
            // permesso, e chi non ha stampanti Bluetooth non la deve vedere.
            self.centrale = CBCentralManager(delegate: self, queue: coda)
            return
        }
        switch centrale.state {
        case .poweredOn: break
        case .unknown, .resetting: return
        case .unauthorized:
            return fallisci(.unknown(String(
                localized: "EasyManager non ha il permesso di usare il Bluetooth: accendilo in Impostazioni.")))
        case .poweredOff:
            return fallisci(.unknown(String(localized: "Il Bluetooth dell'iPad è spento.")))
        default:
            return fallisci(.unknown(String(localized: "Questo iPad non ha il Bluetooth LE.")))
        }
        guard let stampante else {
            centrale.scanForPeripherals(withServices: nil)
            return
        }
        if stampante.state == .connected {
            if scrittura != nil { scrivi() }
        } else {
            centrale.connect(stampante)
        }
    }

    private func scrivi() {
        guard let stampante, let scrittura, var lavoro = sospesi.first, !lavoro.inAttesaDiRisposta else { return }
        let senzaConferma = scrittura.properties.contains(.writeWithoutResponse)
        let tipo: CBCharacteristicWriteType = senzaConferma ? .withoutResponse : .withResponse
        let pezzo = max(20, stampante.maximumWriteValueLength(for: tipo))
        while lavoro.mandati < lavoro.byte.count {
            // Senza conferma si scrive finché c'è posto: il resto quando avvisa.
            if senzaConferma, !stampante.canSendWriteWithoutResponse { break }
            let fine = min(lavoro.mandati + pezzo, lavoro.byte.count)
            stampante.writeValue(Data(lavoro.byte[lavoro.mandati..<fine]), for: scrittura, type: tipo)
            lavoro.mandati = fine
            if !senzaConferma { break }
        }
        sospesi[0] = lavoro
        // Con la conferma, l'ultimo pezzo è arrivato solo quando lo dice lei.
        if senzaConferma, lavoro.mandati == lavoro.byte.count { scritto() }
    }

    private func scritto() {
        guard let lavoro = sospesi.first else { return }
        guard lavoro.risposta > lavoro.ricevuti.count else { return finisci(.success(lavoro.ricevuti)) }
        sospesi[0].inAttesaDiRisposta = true
        // Molte stampanti non rispondono: passato il tempo si dà quello che c'è.
        dopo(lavoro.attesa) { [self] in
            guard let primo = sospesi.first, primo.id == lavoro.id else { return }
            finisci(.success(primo.ricevuti))
        }
    }

    private func fallisci(_ problema: HardwareIssue) { finisci(.failure(problema)) }

    private func finisci(_ esito: Result<[UInt8], any Error>) {
        guard !sospesi.isEmpty else { return }
        centrale?.stopScan()
        if case .failure = esito { libera() }
        sospesi.removeFirst().continuazione.resume(with: esito)
        comincia()
    }

    private func riposa() {
        ultimoUso = .now
        dopo(Self.riposo) { [self] in
            if sospesi.isEmpty, ContinuousClock.now - ultimoUso >= Self.riposo { libera() }
        }
    }

    private func libera() {
        if let stampante { centrale?.cancelPeripheralConnection(stampante) }
        stampante = nil
        scrittura = nil
    }

    private func dopo(_ attesa: Duration, _ azione: @escaping @Sendable () -> Void) {
        let secondi = Double(attesa.components.seconds) + Double(attesa.components.attoseconds) / 1e18
        coda.asyncAfter(deadline: .now() + secondi, execute: azione)
    }
}

extension CanaleBluetooth: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state != .poweredOn { stampante = nil; scrittura = nil }
        procedi()
    }

    func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let annunciato = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        guard stampante == nil, annunciato == nome || peripheral.name == nome else { return }
        central.stopScan()
        stampante = peripheral
        peripheral.delegate = self
        central.connect(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices(ServiziStampante.identificativi)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: (any Error)?) {
        fallisci(.notReachable(endpoint: nome))
    }

    func centralManager(
        _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: (any Error)?
    ) {
        guard peripheral === stampante else { return }
        scrittura = nil
        guard let lavoro = sospesi.first else { return }
        // Se era già tutto scritto manca solo la risposta, che è facoltativa.
        if lavoro.inAttesaDiRisposta { return finisci(.success(lavoro.ricevuti)) }
        fallisci(.notReachable(endpoint: nome))
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: (any Error)?) {
        guard let servizi = peripheral.services, !servizi.isEmpty else {
            return fallisci(.unknown(String(
                localized: "«\(nome)» non è una stampante che l'app sa usare in Bluetooth.")))
        }
        for servizio in servizi { peripheral.discoverCharacteristics(nil, for: servizio) }
    }

    func peripheral(
        _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: (any Error)?
    ) {
        guard scrittura == nil, let caratteristiche = service.characteristics,
              let porta = ServiziStampante.porta(
                servizio: service.uuid.uuidString, caratteristiche: Set(caratteristiche.map(\.uuid.uuidString)))
        else { return }
        for caratteristica in caratteristiche where caratteristica.uuid.uuidString == porta.risposta
            && !caratteristica.properties.isDisjoint(with: [.notify, .indicate]) {
            peripheral.setNotifyValue(true, for: caratteristica)
        }
        scrittura = caratteristiche.first { $0.uuid.uuidString == porta.scrittura }
        scrivi()
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) { scrivi() }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard error == nil else { return fallisci(.notReachable(endpoint: nome)) }
        guard let lavoro = sospesi.first else { return }
        if lavoro.mandati == lavoro.byte.count { scritto() } else { scrivi() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: (any Error)?) {
        guard let dati = characteristic.value, !sospesi.isEmpty else { return }
        sospesi[0].ricevuti += dati
        if sospesi[0].inAttesaDiRisposta, sospesi[0].ricevuti.count >= sospesi[0].risposta {
            finisci(.success(sospesi[0].ricevuti))
        }
    }
}

/// Cerca le stampanti Bluetooth accese qui intorno.
///
/// Mostra tutto ciò che ha un nome: poche stampanti dicono di esserlo, e
/// filtrare nasconderebbe proprio quella che si cerca.
@Observable
@MainActor
final class RicercaBluetooth: NSObject {
    private(set) var trovati: [DispositivoTrovato] = []
    private(set) var bloccata = false
    @ObservationIgnored private var centrale: CBCentralManager?

    func avvia() {
        trovati = []
        bloccata = false
        centrale = CBCentralManager(delegate: self, queue: .main)
    }

    func ferma() {
        centrale?.stopScan()
        centrale = nil
    }

    private func stato(_ stato: CBManagerState) {
        switch stato {
        case .poweredOn:
            bloccata = false
            centrale?.scanForPeripherals(withServices: nil)
        case .unknown, .resetting: break
        default: bloccata = true
        }
    }

    private func visto(_ nome: String) {
        guard !trovati.contains(where: { $0.indirizzo == nome }) else { return }
        trovati.append(DispositivoTrovato(nome: nome, indirizzo: nome))
        trovati.sort { $0.nome.localizedStandardCompare($1.nome) == .orderedAscending }
    }
}

extension RicercaBluetooth: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let stato = central.state
        Task { @MainActor in self.stato(stato) }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any], rssi RSSI: NSNumber
    ) {
        let annunciato = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        guard let nome = annunciato ?? peripheral.name, !nome.isEmpty else { return }
        Task { @MainActor in self.visto(nome) }
    }
}
