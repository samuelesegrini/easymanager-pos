// Elettronico: con un terminale configurato, l'importo va al POS senza essere
// ridigitato e solo un esito approvato viene registrato. L'esito torna al
// chiamante, così l'interfaccia può reagire a un rifiuto.
let esito = await model.takeElectronic(Money(cents: 2000))

switch esito {
case .approved(let riferimento):
    print("approvato:", riferimento)
case .declined(let motivo):
    print("rifiutato:", motivo)   // niente è stato registrato
}
