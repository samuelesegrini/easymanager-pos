// Il modo più semplice: tutto in contanti.
await model.takeCash(model.outstanding)

// `outstanding` è sceso a zero. Ogni incasso registra un Payment e aggiorna
// il residuo, così la vista può mostrarlo cambiare a colpo d'occhio.
assert(model.outstanding == .zero)
