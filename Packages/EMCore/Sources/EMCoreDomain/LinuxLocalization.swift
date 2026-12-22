#if !canImport(Darwin)
internal import Foundation

// Su Linux girano solo le prove d'integrazione della CI, e Foundation non ha i
// cataloghi di stringhe: la chiave e' gia' la frase italiana.
extension String {
    init(localized value: String, bundle: Bundle) { self = value }
}
#endif
