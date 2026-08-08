// Alla romana: si sceglie in quanti, e ognuno paga una quota.
// `splitEqually` garantisce che le quote sommino esatte il residuo.
let quote = splitEqually(model.outstanding, ways: 3)
// es. [3,34 €, 3,33 €, 3,33 €]

for quota in quote {
    await model.takeCash(quota)   // o takeElectronic, quota per quota
}

// Buoni pasto: nessun resto. voucherAmount registra solo la quota assorbita.
await model.takeVoucher(value: Money(cents: 800), count: 1)
