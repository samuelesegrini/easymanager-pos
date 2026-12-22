import Foundation
public import EMHardwareKit
import EMFiscalIT
import EMMoney

/// Il traduttore da `PrintDocument` al dialetto ePOS-Print di Epson (serie TM).
///
/// Costruito a stringa: il documento è piccolo e piatto, e una libreria XML qui
/// sarebbe una dipendenza in più per zero vantaggio. Usato da ``EpsonPrintDevice``.
public enum EPOSPrintXML {
    /// Rende un documento di stampa nell'XML ePOS-Print completo di envelope SOAP.
    /// - Parameter job: Il documento da stampare.
    /// - Returns: Il corpo XML pronto per il POST alla stampante.
    public static func body(for job: PrintDocument) -> String {
        var content = text(job.title, emphasis: .big)
        if let subtitle = job.subtitle {
            content += text(subtitle, emphasis: .small)
        }
        content += "<feed line=\"1\"/>"
        for line in job.lines {
            let prefix = line.indented ? "  " : ""
            let quantity = line.quantity.map { "\($0) x " } ?? ""
            content += text(prefix + quantity + line.text, emphasis: line.emphasis)
        }
        content += "<feed line=\"3\"/>"
        if job.cutAtEnd { content += "<cut type=\"feed\"/>" }
        return envelope(content)
    }

    /// L'impulso che apre il cassetto collegato alla stampante, senza stampare.
    /// - Returns: Il corpo XML pronto per il POST alla stampante.
    public static func openDrawer() -> String {
        envelope("<pulse drawer=\"drawer_1\" time=\"pulse_100\"/>")
    }

    private static func envelope(_ content: String) -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
        <s:Body>
        <epos-print xmlns="http://www.epson-pos.com/schemas/2011/03/epos-print">
        \(content)
        </epos-print>
        </s:Body>
        </s:Envelope>
        """
    }

    private static func text(_ value: String, emphasis: PrintDocument.Emphasis) -> String {
        let escaped = escape(value)
        switch emphasis {
        case .big:    return "<text width=\"2\" height=\"2\">\(escaped)&#10;</text>"
        case .small:  return "<text>\(escaped)&#10;</text>"
        case .normal: return "<text>\(escaped)&#10;</text>"
        }
    }

    /// L'ordine conta: la & va sostituita per prima, altrimenti si ri-escapa
    /// il punto e virgola delle entità appena inserite.
    public static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
         .replacingOccurrences(of: "<", with: "&lt;")
         .replacingOccurrences(of: ">", with: "&gt;")
         .replacingOccurrences(of: "\"", with: "&quot;")
    }
}
