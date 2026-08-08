// Se ti serve il modello da solo — per un flusso su misura, o per un test —
// lo costruisci e lo carichi a mano. Nulla viene letto nel costruttore.
let model = CheckoutModel(
    client: client, orderId: ordine.id, staffId: cassiere.id,
    fiscal: fiscal, terminal: terminal)

await model.load()

// Ora il conto c'è: righe, coperto e — se già registrati — i pagamenti.
print(model.bill.total)     // il dovuto: righe + coperto
print(model.outstanding)    // quanto resta da incassare
