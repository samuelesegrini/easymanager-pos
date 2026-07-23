import Foundation
import EMHardwareKit

/// Il lettore delle risposte Epson: le traduce in `HardwareError` tipizzati.
///
/// La risposta di una stampante è un singolo elemento
/// `<response success=… code=… status=…/>`: questo tipo lo interpreta e mappa i
/// codici noti (carta finita, coperchio aperto…) sui casi di `HardwareError`.
public enum EPOSResponse {
    /// Controlla la risposta di un dispositivo Epson e solleva se segnala un errore.
    /// - Parameter xml: Il corpo della risposta del dispositivo.
    /// - Throws: Un `HardwareError` (di `EMHardwareKit`): `paperOut`, `coverOpen`
    ///   o `deviceBusy` secondo il codice riportato, `rejected` per un rifiuto
    ///   generico, `malformedResponse` se la risposta non è interpretabile.
    public static func check(_ xml: String) throws {
        guard let success = attribute("success", in: xml) else {
            throw HardwareError.malformedResponse(String(xml.prefix(200)))
        }
        guard success != "true" else { return }

        let code = attribute("code", in: xml) ?? ""
        switch code {
        case "EPTR_REC_EMPTY": throw HardwareError.paperOut
        case "EPTR_COVER_OPEN": throw HardwareError.coverOpen
        case "DeviceNotFound", "EPTR_AUTOMATICAL": throw HardwareError.deviceBusy
        default:
            throw HardwareError.rejected(code: code.isEmpty ? "sconosciuto" : code,
                                         message: "il dispositivo ha rifiutato il documento")
        }
    }

    /// Estrattore minimo: il documento è un tag solo, XMLParser sarebbe sovrappeso.
    static func attribute(_ name: String, in xml: String) -> String? {
        guard let range = xml.range(of: "\(name)=\"") else { return nil }
        let rest = xml[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }
}
