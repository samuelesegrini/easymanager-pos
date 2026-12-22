public import SwiftUI

/// Un tastierino numerico per il PIN, senza stato proprio.
///
/// Disegna i pallini di avanzamento e i tasti; la logica — quante cifre servono,
/// come si compone il codice — vive nel chiamante, di norma un `PinPadModel` di
/// `EMCore`. La vista comunica solo i tocchi tramite ``init(digitsCount:onDigit:onDelete:)``.
///
/// I tasti usano il materiale Liquid Glass interattivo (iOS 26+): un unico
/// `GlassEffectContainer` li fa fondere e rispondere al tocco insieme.
public struct PinPadView: View {
    let digitsCount: Int
    let onDigit: (Int) -> Void
    let onDelete: () -> Void

    /// Crea il tastierino.
    /// - Parameters:
    ///   - digitsCount: Quante cifre sono già state inserite, per riempire i pallini.
    ///   - onDigit: Chiamata a ogni cifra premuta.
    ///   - onDelete: Chiamata quando si preme cancella.
    public init(digitsCount: Int, onDigit: @escaping (Int) -> Void,
                onDelete: @escaping () -> Void) {
        self.digitsCount = digitsCount
        self.onDigit = onDigit
        self.onDelete = onDelete
    }

    public var body: some View {
        Group {
            if #available(iOS 26.0, macOS 26.0, *) {
                GlassEffectContainer(spacing: 12) { keypad }
            } else {
                keypad
            }
        }
    }

    private var keypad: some View {
        VStack(spacing: 16) {
            HStack(spacing: 12) {
                ForEach(0..<4, id: \.self) { i in
                    Circle()
                        .fill(i < digitsCount ? Color.primary : Color.secondary.opacity(0.25))
                        .frame(width: 14, height: 14)
                }
            }
            let rows: [[Int?]] = [[1, 2, 3], [4, 5, 6], [7, 8, 9], [nil, 0, -1]]
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                ForEach(rows.indices, id: \.self) { r in
                    GridRow {
                        ForEach(rows[r].indices, id: \.self) { c in
                            switch rows[r][c] {
                            case .some(-1):
                                key("⌫", action: onDelete)
                            case .some(let d):
                                key("\(d)") { onDigit(d) }
                            case nil:
                                // Un tasto invisibile, non `Color.clear`: un colore
                                // si allarga a tutto lo spazio e scompone la griglia.
                                Text("0").font(.title)
                                    .emTapTarget(.primario)
                                    .hidden()
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func key(_ label: String, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            Text(label).font(.title)
                .emTapTarget(.primario)
        }
        .buttonStyle(.plain)
        if #available(iOS 26.0, macOS 26.0, *) {
            button.glassEffect(.regular.interactive(), in: .circle)
        } else {
            button.background(.regularMaterial, in: .circle)
        }
    }
}

// Playground: la vista è senza stato, lo tiene il chiamante. Qui lo simuliamo
// per pigiare i tasti nel canvas e vedere pallini, ⌫ e limite di 4 cifre
// senza dover far girare l'app e sbloccare una postazione vera.
#Preview("Interattivo") {
    @Previewable @State var digits: [Int] = []
    VStack(spacing: 24) {
        PinPadView(digitsCount: digits.count,
                   onDigit: { if digits.count < 4 { digits.append($0) } },
                   onDelete: { _ = digits.popLast() })
        Text(digits.isEmpty ? "—" : digits.map(String.init).joined())
            .font(.title2.monospaced())
            .foregroundStyle(.secondary)
    }
}

// I tasti seguono emTapTarget(.primario), che scala col Dynamic Type: qui si
// vede che reggono anche al testo più grande, invece di restare tagliati nei
// 72×72 fissi di prima.
#Preview("Dynamic Type massimo") {
    PinPadView(digitsCount: 2, onDigit: { _ in }, onDelete: {})
        .environment(\.dynamicTypeSize, .accessibility5)
}
