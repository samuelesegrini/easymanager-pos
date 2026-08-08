// A residuo zero si batte lo scontrino e si chiude l'ordine.
// Con del dovuto ancora scoperto, settle() lancia .notFullyPaid.
do {
    try await model.settle()
    // Scontrino battuto, numero timbrato sull'incasso, tavolo liberato.
} catch CheckoutError.notFullyPaid(let mancante) {
    print("mancano ancora", mancante)
} catch {
    print("la RT ha rifiutato:", error)
}
