public import SwiftUI

/// Un colore del design system, come **dato**: un valore per ciascuna delle
/// quattro combinazioni di tema e contrasto che il sistema può presentare.
///
/// Non è un asset catalog per una ragione precisa: `colorSchemeContrast` non è
/// scrivibile in `EnvironmentValues`, quindi un colore che esce da un catalogo
/// non si può interrogare in un test, e la variante ad alto contrasto resterebbe
/// una dichiarazione senza prova. Qui i valori sono numeri, e il rapporto di
/// contrasto è aritmetica che gira in `swift test`.
///
/// Conforma a `ShapeStyle`: si usa direttamente come `.foregroundStyle(token)` o
/// `.fill(token)`, e la risoluzione dall'ambiente avviene al momento di disegnare.
public struct EMColorToken: Sendable, Equatable {
    /// Una terna sRGB in scala 0-1, senza opacità.
    public struct RGB: Sendable, Equatable {
        public let red: Double
        public let green: Double
        public let blue: Double

        public init(red: Double, green: Double, blue: Double) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        /// Il canale linearizzato, come lo definisce la specifica WCAG.
        private static func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }

        /// La luminanza relativa WCAG: 0 per il nero, 1 per il bianco.
        public var relativeLuminance: Double {
            0.2126 * Self.linear(red) + 0.7152 * Self.linear(green) + 0.0722 * Self.linear(blue)
        }

        /// Il rapporto di contrasto WCAG fra due colori, da 1:1 a 21:1.
        ///
        /// Misura **luminanza**, non tinta: due colori di tinta diversa e uguale
        /// chiarezza — rosso e magenta, per dire — danno 1:1. Per sapere se due
        /// colori si distinguono serve ``deltaE(to:)``.
        public func contrastRatio(to other: RGB) -> Double {
            let a = relativeLuminance, b = other.relativeLuminance
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }

        /// Le coordinate CIELAB (bianco di riferimento D65).
        public var lab: (l: Double, a: Double, b: Double) {
            let rl = Self.linear(red), gl = Self.linear(green), bl = Self.linear(blue)
            let x = rl * 0.4124 + gl * 0.3576 + bl * 0.1805
            let y = rl * 0.2126 + gl * 0.7152 + bl * 0.0722
            let z = rl * 0.0193 + gl * 0.1192 + bl * 0.9505
            func f(_ t: Double) -> Double {
                t > 0.008856 ? pow(t, 1.0 / 3.0) : (7.787 * t) + (16.0 / 116.0)
            }
            let fx = f(x / 0.95047), fy = f(y / 1.0), fz = f(z / 1.08883)
            return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
        }

        /// Quanto il colore è *colorato*: 0 per ogni grigio.
        public var chroma: Double {
            let l = lab
            return (l.a * l.a + l.b * l.b).squareRoot()
        }

        /// La distanza percettiva fra due colori (ΔE76 in CIELAB).
        ///
        /// È la misura giusta per «questi due si distinguono?», mentre
        /// ``contrastRatio(to:)`` risponde a «questo si legge sopra quello?».
        public func deltaE(to other: RGB) -> Double {
            let a = lab, b = other.lab
            let dl = a.l - b.l, da = a.a - b.a, db = a.b - b.b
            return (dl * dl + da * da + db * db).squareRoot()
        }

        /// Il colore SwiftUI corrispondente.
        public var color: Color {
            Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
        }
    }

    public let chiaro: RGB
    public let scuro: RGB
    public let chiaroAltoContrasto: RGB
    public let scuroAltoContrasto: RGB

    public init(chiaro: RGB, scuro: RGB, chiaroAltoContrasto: RGB, scuroAltoContrasto: RGB) {
        self.chiaro = chiaro
        self.scuro = scuro
        self.chiaroAltoContrasto = chiaroAltoContrasto
        self.scuroAltoContrasto = scuroAltoContrasto
    }

    /// Tutte e quattro le varianti, nell'ordine chiaro, scuro, chiaro AC, scuro AC.
    /// Comoda ai test, che devono attraversarle tutte senza dimenticarne una.
    public var tutteLeVarianti: [RGB] {
        [chiaro, scuro, chiaroAltoContrasto, scuroAltoContrasto]
    }

    /// La terna da usare per una data combinazione di tema e contrasto.
    public func rgb(scheme: ColorScheme, contrast: ColorSchemeContrast) -> RGB {
        switch (scheme, contrast) {
        case (.dark, .increased): scuroAltoContrasto
        case (.dark, _): scuro
        case (_, .increased): chiaroAltoContrasto
        default: chiaro
        }
    }

    /// Il colore SwiftUI per una data combinazione di tema e contrasto.
    public func color(scheme: ColorScheme, contrast: ColorSchemeContrast) -> Color {
        rgb(scheme: scheme, contrast: contrast).color
    }
}

extension EMColorToken: ShapeStyle {
    public func resolve(in environment: EnvironmentValues) -> Color {
        color(scheme: environment.colorScheme, contrast: environment.colorSchemeContrast)
    }
}
