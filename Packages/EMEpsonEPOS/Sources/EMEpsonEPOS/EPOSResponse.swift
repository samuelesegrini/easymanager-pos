import Foundation
import EMHardwareKit
import EMFiscalIT
import EMMoney

/// Il lettore delle risposte Epson: le traduce in `HardwareIssue` tipizzati.
///
/// La risposta di una stampante è un singolo elemento
/// `<response success=… code=… status=…/>`: questo tipo lo interpreta e mappa i
/// codici noti (carta finita, coperchio aperto…) sui casi di `HardwareIssue`.
public enum EPOSResponse {
    /// Controlla la risposta di un dispositivo Epson e solleva se segnala un errore.
    /// - Parameter xml: Il corpo della risposta del dispositivo.
    /// - Throws: Un `HardwareIssue` (di `EMHardwareKit`): `paperOut`, `coverOpen`
    ///   o `busy` secondo il codice riportato, `rejected` per un rifiuto
    ///   generico, `malformedResponse` se la risposta non è interpretabile.
    public static func check(_ xml: String) throws {
        guard let success = attribute("success", in: xml) else {
            throw HardwareIssue.malformedResponse(String(xml.prefix(200)))
        }
        guard success != "true" else { return }

        let code = attribute("code", in: xml) ?? ""
        switch code {
        case "EPTR_REC_EMPTY": throw HardwareIssue.paperOut
        case "EPTR_COVER_OPEN": throw HardwareIssue.coverOpen
        case "DeviceNotFound", "EPTR_AUTOMATICAL": throw HardwareIssue.busy
        default:
            throw HardwareIssue.rejected(code: code.isEmpty ? "sconosciuto" : code,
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
