import Foundation

/// Un insieme chiuso di stati che si mostrano con lo stesso vocabolario.
///
/// Conformare un enum a questo protocollo non è una formalità: è ciò che lo fa
/// entrare nel controllo unico di ``difetti()``. Prima ogni vocabolario si
/// portava dietro i propri due test scritti a mano — «i simboli non si
/// ripetono», «nessuna etichetta è vuota» — e un vocabolario nuovo aggiunto
/// senza copiarli violava l'invariante **in silenzio**.
///
/// La conformanza si dichiara dove vive la conversione, cioè nel pacchetto di
/// dominio: `EMDesignSystem` non conosce `EMCore`, e la traduzione di un tipo
/// che nasce in un pacchetto senza design system la fa l'app, che è il
/// compositore.
public protocol VocabolarioDiStato: CaseIterable, Sendable {
    /// Come questo caso si mostra.
    var status: EMStatus { get }
}

public extension VocabolarioDiStato {
    /// I difetti del vocabolario; vuoto significa che è a posto.
    ///
    /// Le due regole esistono per la stessa ragione: **il colore può non
    /// arrivare**. Daltonismo, sole a picco su un iPad in dehors, uno schermo
    /// sbiadito dopo tre anni di servizio. Quando succede, quel che resta è il
    /// simbolo e quel che il lettore pronuncia — e se due stati condividono il
    /// simbolo, o se uno non ha etichetta, in quel momento sono indistinguibili.
    ///
    /// Torna un elenco invece di un booleano perché un test che fallisce deve
    /// dire *quale* caso è rotto: «due stati con il simbolo clock» si corregge,
    /// «false» no.
    static func difetti() -> [String] {
        var trovati: [String] = []

        var visti: [String: String] = [:]
        for caso in allCases {
            let stato = caso.status
            if let gemello = visti[stato.symbol] {
                trovati.append("""
                    \(Self.self): «\(gemello)» e «\(stato.label)» condividono il \
                    simbolo \(stato.symbol) — senza colore sono lo stesso stato
                    """)
            } else {
                visti[stato.symbol] = stato.label
            }
            if stato.symbol.isEmpty {
                trovati.append("\(Self.self): uno stato senza simbolo")
            }
            if stato.label.trimmingCharacters(in: .whitespaces).isEmpty {
                trovati.append("""
                    \(Self.self): lo stato con simbolo \(stato.symbol) non ha \
                    etichetta — il lettore lo salterebbe
                    """)
            }
        }
        return trovati
    }
}
