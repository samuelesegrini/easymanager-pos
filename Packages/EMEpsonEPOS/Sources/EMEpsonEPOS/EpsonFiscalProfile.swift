public import EMFiscalIT

public extension FiscalDeviceProfile {
    /// Il profilo delle RT Epson serie FP (FP-81 II RT e simili).
    ///
    /// La tabella dei tipi di pagamento delle RT italiane, per intero:
    /// `0` contanti · `1` assegni · `2` pagamento elettronico · `3` ticket ·
    /// `4` ticket con numero · `5` **non riscosso** · `6` sconto a pagare.
    /// L'`index` sceglie *quale* descrittore dentro quel tipo, fra quelli
    /// configurati sul dispositivo.
    ///
    /// - Important: il non riscosso è `5`. Fino al 2026-08-05 il driver diceva
    ///   `3`, che è il **ticket**: un conto lasciato in sospeso sarebbe finito
    ///   nella memoria fiscale come incassato in buoni pasto invece che come
    ///   corrispettivo non riscosso. Lo stesso valeva per lo sconto punti, che
    ///   passa di qui.
    ///
    /// Le due fonti che concordano: la tabella Epson per l'Italia, e il progetto
    /// `easymanager` del 2023, che girava su una FP-81 vera e usava `2`/index 1
    /// per l'elettronico e `3`/index 1 per il ticket. Gli indici restano
    /// taratura del dispositivo: si verificano da Hardware ▸ Diagnostica RT
    /// prima del go-live.
    static let epsonFP = FiscalDeviceProfile(
        operatorID: "1",
        paymentCodes: [
            .contanti: .init(type: 0, index: 0, label: "Contante"),
            .elettronico: .init(type: 2, index: 1, label: "Elettronico"),
            .nonRiscosso: .init(type: 5, index: 0, label: "Non riscosso"),
            .buonoPasto: .init(type: 3, index: 1, label: "Buono pasto"),
        ]
    )

}
