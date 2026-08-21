/// Un controllo operativo che una feature vuole eseguire prima di usare l'hardware.
///
/// La readiness non sostituisce ``HardwareStatus``: aggrega presenza e stato dei
/// dispositivi richiesti da un flusso, per esempio checkout fiscale o vendita banco.
public struct HardwareReadinessRequirement: Sendable, Equatable, Hashable {
    /// Ruolo hardware richiesto.
    public var role: HardwareRole
    /// Chiave di routing richiesta, se il ruolo ne usa una.
    public var key: String?
    /// Capability minima richiesta al dispositivo.
    public var capability: HardwareCapability

    /// Crea un requisito operativo esplicito.
    ///
    /// - Parameters:
    ///   - role: Ruolo hardware richiesto.
    ///   - key: Chiave di routing opzionale, per esempio reparto stampante.
    ///   - capability: Capability minima richiesta.
    public init(role: HardwareRole, key: String? = nil, capability: HardwareCapability) {
        self.role = role
        self.key = key
        self.capability = capability
    }

    /// Requisito per stampare un documento di produzione in un reparto.
    public static func printDocument(department: String) -> Self {
        Self(role: .productionPrint, key: department, capability: .printDocument)
    }

    /// Requisito per emettere una vendita fiscale.
    public static let fiscalSale = Self(role: .fiscal, capability: .fiscalSale)
    /// Requisito per emettere un reso fiscale.
    public static let fiscalRefund = Self(role: .fiscal, capability: .fiscalRefund)
    /// Requisito per chiusura giornaliera o rapporto Z.
    public static let fiscalDailyClose = Self(role: .fiscal, capability: .fiscalDailyClose)
    /// Requisito per interrogare l'esito della trasmissione telematica.
    public static let fiscalTransmissionReport = Self(role: .fiscal, capability: .fiscalTransmissionReport)
    /// Requisito per richiedere un pagamento elettronico.
    public static let electronicPayment = Self(role: .payment, capability: .electronicPayment)
    /// Requisito per leggere codici barcode o QR.
    public static let barcodeScan = Self(role: .scan, capability: .barcodeScan)
    /// Requisito per aggiornare un display cliente.
    public static let customerDisplay = Self(role: .customerDisplay, capability: .customerDisplay)
}

/// Esito di readiness per un singolo requisito operativo.
public struct HardwareReadinessEntry: Sendable, Equatable {
    /// Requisito valutato.
    public var requirement: HardwareReadinessRequirement
    /// Dispositivo che soddisfa ruolo e chiave, se presente.
    public var deviceID: HardwareDeviceID?
    /// Stato che rende il requisito non pronto, se presente.
    public var issue: HardwareIssue?

    /// Crea una riga di readiness.
    ///
    /// - Parameters:
    ///   - requirement: Requisito valutato.
    ///   - deviceID: Dispositivo associato, se trovato.
    ///   - issue: Problema che impedisce di considerare pronto il requisito.
    public init(
        requirement: HardwareReadinessRequirement,
        deviceID: HardwareDeviceID? = nil,
        issue: HardwareIssue? = nil
    ) {
        self.requirement = requirement
        self.deviceID = deviceID
        self.issue = issue
    }

    /// `true` quando il requisito ha un dispositivo associato e nessun issue bloccante.
    public var isReady: Bool {
        deviceID != nil && issue == nil
    }
}

/// Snapshot di readiness per un insieme di requisiti operativi.
public struct HardwareReadiness: Sendable, Equatable {
    /// Righe nello stesso ordine dei requisiti richiesti dal chiamante.
    public var entries: [HardwareReadinessEntry]

    /// Crea uno snapshot di readiness.
    public init(entries: [HardwareReadinessEntry]) {
        self.entries = entries
    }

    /// `true` se tutti i requisiti sono pronti.
    public var isReady: Bool {
        entries.allSatisfy(\.isReady)
    }

    /// Issues bloccanti in ordine di requisito.
    public var blockingIssues: [HardwareIssue] {
        entries.compactMap(\.issue)
    }
}
