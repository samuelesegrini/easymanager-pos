public import EMOrderTaking
import SwiftUI
import EMDesignSystem

/// La griglia dei piatti di una categoria.
///
/// Estratta da ``OrderTakingView``, che era il file più grande del repository e
/// da cui passa ogni modifica alla presa comanda. Qui dipende solo da cosa
/// mostra e da chi avvisare: si può guardare in preview senza montare la
/// schermata intera.
struct MenuDishGrid: View {
    let items: [MenuItem]
    let selectedCategoryID: UUID?
    let isSending: Bool
    @Binding var configuringItem: MenuItem?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)],
                      spacing: 12) {
                ForEach(items.filter { $0.categoryId == selectedCategoryID }) { item in
                    Button { configuringItem = item } label: {
                        VStack(spacing: 4) {
                            Text(item.name).font(.headline).multilineTextAlignment(.center)
                            EMMoneyText(cents: item.priceCents)
                            if !item.variants.isEmpty {
                                Text("\(item.variants.count) varianti", bundle: .module)
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            if !item.allergens.isEmpty {
                                // Il simbolo accanto al nome: in servizio si
                                // scorre la griglia, e un'icona si prende con
                                // la coda dell'occhio prima di una parola.
                                HStack(spacing: 2) {
                                    ForEach(item.allergens) { allergene in
                                        Image(systemName: allergene.symbol)
                                            .accessibilityLabel(allergene.label)
                                    }
                                }
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                Text(item.allergens.map(\.label).joined(separator: " · "))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, minHeight: 90)
                        .background(EMPalette.fondo(.neutro))
                        .clipShape(RoundedRectangle(cornerRadius: EMTheme.cornerRadius))
                    }
                    .buttonStyle(.plain)
                    .disabled(item.isSoldOut || isSending)
                    .opacity(item.isSoldOut ? 0.4 : 1)
                }
            }
            .padding()
        }
    }
}
