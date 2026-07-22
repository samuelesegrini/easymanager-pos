import Foundation
import EMHardwareKit

/// Legge la risposta di una stampante Epson e la traduce in un errore tipizzato.
/// La risposta è un singolo elemento `<response success=… code=… status=…/>`.
public enum EPOSResponse {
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
