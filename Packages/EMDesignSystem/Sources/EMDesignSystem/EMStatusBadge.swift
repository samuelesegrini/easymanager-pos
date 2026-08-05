import SwiftUI

/// Il simbolo di uno stato dentro la forma del suo ruolo, con l'accessibilità
/// già a posto.
///
/// È il solo modo previsto per disegnare uno stato. Nasce con
/// `accessibilityLabel` presa da ``EMStatus/label``: un badge muto — com'era il
/// pallino d'attesa del KDS, che il lettore saltava del tutto — non è
/// costruibile da qui.
public struct EMStatusBadge: View {
    /// La misura del badge. Segue il Dynamic Type: non è un numero di punti fisso.
    public enum Size: Sendable {
        case compatto, riga, grande

        var base: CGFloat {
            switch self {
            case .compatto: 16
            case .riga: 24
            case .grande: 36
            }
        }
    }

    private let status: EMStatus
    private let size: Size
    @ScaledMetric private var scala: CGFloat = 1

    public init(_ status: EMStatus, size: Size = .riga) {
        self.status = status
        self.size = size
    }

    private var lato: CGFloat { size.base * scala }

    public var body: some View {
        ZStack {
            forma.fill(EMPalette.fondo(status.role))
            forma.stroke(EMPalette.accento(status.role), lineWidth: max(1.5, lato / 12))
            Image(systemName: status.symbol)
                .font(.system(size: lato * 0.5, weight: .bold))
                .foregroundStyle(EMPalette.accento(status.role))
        }
        .frame(width: lato, height: lato)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(status.label))
    }

    // `AnyShape` e non `some Shape`: i rami restituiscono tipi concreti diversi,
    // che un tipo opaco non ammette, e `@ViewBuilder` qui non aiuta perche'
    // costruisce View e non Shape.
    private var forma: AnyShape {
        switch EMPalette.forma(status.role) {
        case .cerchio: AnyShape(Circle())
        case .quadrato: AnyShape(RoundedRectangle(cornerRadius: lato * 0.22))
        case .rombo: AnyShape(EMRegularPolygon(sides: 4, rotation: .zero))
        case .triangolo: AnyShape(EMRegularPolygon(sides: 3, rotation: .zero))
        case .esagono: AnyShape(EMRegularPolygon(sides: 6, rotation: .degrees(30)))
        case .goccia: AnyShape(EMRegularPolygon(sides: 8, rotation: .degrees(22.5)))
        case .capsula: AnyShape(Capsule())
        }
    }
}

/// Un poligono regolare inscritto, per le forme che SwiftUI non ha già.
struct EMRegularPolygon: Shape {
    let sides: Int
    let rotation: Angle

    func path(in rect: CGRect) -> Path {
        let centro = CGPoint(x: rect.midX, y: rect.midY)
        let raggio = min(rect.width, rect.height) / 2
        var path = Path()
        for i in 0..<sides {
            let angolo = rotation.radians - .pi / 2 + (2 * .pi * Double(i) / Double(sides))
            let punto = CGPoint(x: centro.x + raggio * cos(angolo),
                                y: centro.y + raggio * sin(angolo))
            if i == 0 { path.move(to: punto) } else { path.addLine(to: punto) }
        }
        path.closeSubpath()
        return path
    }
}

#if DEBUG
private let esempi: [EMStatus] = [
    EMStatus(role: .quiete, symbol: "checkmark", label: "Libero"),
    EMStatus(role: .attesa, symbol: "clock", label: "In attesa"),
    EMStatus(role: .urgenza, symbol: "exclamationmark", label: "In ritardo"),
    EMStatus(role: .corso, symbol: "person.2.fill", label: "Occupato"),
    EMStatus(role: .programmato, symbol: "calendar", label: "Prenotato"),
    EMStatus(role: .richiamo, symbol: "bell.badge.fill", label: "Da servire"),
    EMStatus(role: .neutro, symbol: "archivebox", label: "Chiuso"),
]

// @MainActor: una proprietà globale è nonisolated, e costruire una view da lì
// fa scattare «call to main actor-isolated initializer in a synchronous
// nonisolated context» sotto Swift 6.
@MainActor private var griglia: some View {
    HStack(spacing: 12) {
        ForEach(esempi) { EMStatusBadge($0, size: .grande) }
    }.padding()
}

#Preview("Chiaro") { griglia }
#Preview("Scuro") { griglia.preferredColorScheme(.dark) }
// Il contesto in cui i badge devono restare distinguibili senza il colore:
// se qui due ruoli si somigliano, la forma non sta facendo il suo lavoro.
#Preview("Senza colore") { griglia.grayscale(1) }
#Preview("Dynamic Type massimo") {
    griglia.environment(\.dynamicTypeSize, .accessibility5)
}
#endif
