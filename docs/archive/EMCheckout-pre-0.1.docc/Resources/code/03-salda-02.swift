// Se il cliente non paga oggi, si lascia il conto in sospeso.
// Serve un cliente agganciato: il debito dev'essere di qualcuno.
_ = await model.attachCard("1234567890")

do {
    try await model.suspend()
    // Documento battuto con il residuo come "non riscosso", ordine intestato
    // al cliente, tavolo libero. Il saldo, giorni dopo, sarà un secondo
    // documento che richiama questo.
} catch CheckoutError.noCustomer {
    print("aggancia prima una tessera")
} catch {
    print("la RT ha rifiutato:", error)
}
