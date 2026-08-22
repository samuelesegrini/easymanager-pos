/// Readiness operativa calcolata da ``HardwareHub``.
public extension HardwareHub {
    /// Valuta se un insieme di requisiti hardware e' pronto per un flusso operativo.
    ///
    /// Il metodo riusa ``diagnosticSnapshot(refreshing:)`` per interrogare i dispositivi in parallelo
    /// e poi applica la policy di readiness su valori gia' raccolti. L'ordine delle entries
    /// nel risultato segue l'ordine dei requisiti, cosi' la UI puo' mostrare messaggi nella
    /// stessa sequenza del flusso.
    ///
    /// - Parameter requirements: Requisiti hardware da verificare.
    /// - Returns: Snapshot di readiness con eventuali issue bloccanti.
    func readiness(for requirements: [HardwareReadinessRequirement]) async -> HardwareReadiness {
        let snapshot = await diagnosticSnapshot()
        let entries = requirements.map { requirement in
            readinessEntry(for: requirement, in: snapshot)
        }
        return HardwareReadiness(entries: entries)
    }

    /// Valuta la readiness di un singolo requisito hardware.
    ///
    /// - Parameter requirement: Requisito da verificare.
    /// - Returns: Riga di readiness per il requisito.
    func readiness(for requirement: HardwareReadinessRequirement) async -> HardwareReadinessEntry {
        await readiness(for: [requirement]).entries.first ?? HardwareReadinessEntry(
            requirement: requirement,
            issue: .missingDevice(role: requirement.role, key: requirement.key)
        )
    }

    private func readinessEntry(
        for requirement: HardwareReadinessRequirement,
        in snapshot: HardwareDiagnosticSnapshot
    ) -> HardwareReadinessEntry {
        guard let entry = snapshot.entries.first(where: { diagnosticEntry in
            diagnosticEntry.role == requirement.role && diagnosticEntry.key == requirement.key
        }) else {
            return HardwareReadinessEntry(
                requirement: requirement,
                issue: .missingDevice(role: requirement.role, key: requirement.key)
            )
        }

        guard entry.capabilities.contains(requirement.capability) else {
            return HardwareReadinessEntry(
                requirement: requirement,
                deviceID: entry.id,
                issue: .unsupportedCapability(requirement.capability)
            )
        }

        switch entry.status {
        case .ready:
            return HardwareReadinessEntry(requirement: requirement, deviceID: entry.id)
        case .degraded(let issue), .unavailable(let issue):
            return HardwareReadinessEntry(requirement: requirement, deviceID: entry.id, issue: issue)
        }
    }
}
