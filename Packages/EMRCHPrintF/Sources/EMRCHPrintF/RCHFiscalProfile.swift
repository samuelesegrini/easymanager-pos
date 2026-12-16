public import EMFiscalIT

public extension FiscalDeviceProfile {
    /// Il profilo delle RT RCH (Print!F, Onda RT).
    ///
    /// Solo contanti (`1`) ed elettronico (`4`): sono gli unici due tipi che le
    /// fonti pubbliche riportano. Non riscosso e buono pasto **mancano di
    /// proposito**: battere un buono pasto col codice sbagliato dichiarerebbe
    /// all'Agenzia delle Entrate un incasso diverso da quello avvenuto, quindi
    /// finché il manuale del dispositivo non dice quali sono, la RT li rifiuta.
    ///
    /// - Important: un utente del forum iprogrammatori.it riporta `=T3` per il
    ///   POS, il driver `rt-fiscale` usa `=T4` citando i manuali RCH. Qui c'è
    ///   `4`; va confermato sulla RT del locale prima del go-live.
    static let rchPrintF = FiscalDeviceProfile(
        operatorID: "1",
        paymentCodes: [
            .contanti: .init(type: 1, label: "Contante"),
            .elettronico: .init(type: 4, label: "Elettronico"),
        ]
    )
}
