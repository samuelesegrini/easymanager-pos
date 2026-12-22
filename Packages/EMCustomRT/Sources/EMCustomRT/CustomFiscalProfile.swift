public import EMFiscalIT

public extension FiscalDeviceProfile {
    /// Il profilo delle RT Custom con il Web Service XML.
    ///
    /// Contanti `1`, carta `3`, buono pasto `5`: i codici su cui le fonti
    /// pubbliche concordano. Il non riscosso **manca di proposito**: una fonte
    /// sola lo dà come `6`, e un codice sbagliato dichiarerebbe all'Agenzia delle
    /// Entrate un incasso diverso da quello avvenuto.
    static let customXML = FiscalDeviceProfile(
        operatorID: "1",
        paymentCodes: [
            .contanti: .init(type: 1, label: "Contante"),
            .elettronico: .init(type: 3, label: "Elettronico"),
            .buonoPasto: .init(type: 5, label: "Buono pasto"),
        ],
        // Le date dei richiami viaggiano come attributo, giorno mese anno.
        referenceDateFormat: "ddMMyy"
    )
}
