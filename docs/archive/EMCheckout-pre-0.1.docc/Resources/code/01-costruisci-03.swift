// Le tre superfici di persistenza. Sopra EMCore sono tre adapter espliciti;
// sopra un altro database sono le tue implementazioni degli stessi protocolli.
let conti = EMCoreCheckoutOrderData(orders: client.orders)
let incassi = EMCoreCheckoutPaymentData(checkout: client.checkout)
let fedelta = EMCoreCheckoutLoyaltyData(loyalty: client.loyalty)

// Se ti serve il modello da solo — per un flusso su misura, o per un test —
// lo costruisci e lo carichi a mano. Nulla viene letto nel costruttore.
let model = CheckoutModel(
    orderId: ordine.id, staffId: cassiere.id,
    orders: conti, checkout: incassi, loyalty: fedelta,
    fiscal: fiscal, terminal: terminal)

await model.load()

// Ora il conto c'è: righe, coperto e — se già registrati — i pagamenti.
print(model.bill.total)     // il dovuto: righe + coperto
print(model.outstanding)    // quanto resta da incassare
