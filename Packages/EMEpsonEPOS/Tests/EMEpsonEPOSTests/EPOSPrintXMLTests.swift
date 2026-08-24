import Testing
import EMHardwareKit
import EMFiscalIT
import EMMoney
@testable import EMEpsonEPOS

@Test func wrapsContentInTheEposSoapEnvelope() {
    let xml = EPOSPrintXML.body(for: PrintDocument(title: "TAVOLO 12", lines: []))
    #expect(xml.contains("<s:Envelope"))
    #expect(xml.contains("xmlns=\"http://www.epson-pos.com/schemas/2011/03/epos-print\""))
    #expect(xml.contains("</s:Envelope>"))
}

@Test func printsTitleQuantitiesAndIndentedNotes() {
    let job = PrintDocument(
        title: "TAVOLO 12",
        subtitle: "Mario - 20:14",
        lines: [
            .init(text: "Margherita", quantity: 2),
            .init(text: "senza basilico", indented: true),
        ])
    let xml = EPOSPrintXML.body(for: job)
    #expect(xml.contains("TAVOLO 12"))
    #expect(xml.contains("Mario - 20:14"))
    #expect(xml.contains("2 x Margherita"))
    #expect(xml.contains("  senza basilico"))
}

@Test func escapesCharactersThatWouldBreakTheXML() {
    // Un piatto chiamato "Pane & burro <casa>" non deve rompere la comanda.
    let job = PrintDocument(title: "T1", lines: [.init(text: "Pane & burro <casa>")])
    let xml = EPOSPrintXML.body(for: job)
    #expect(xml.contains("Pane &amp; burro &lt;casa&gt;"))
    #expect(!xml.contains("burro <casa>"))
}

@Test func escapesAmpersandFirstSoEntitiesAreNotDoubled() {
    #expect(EPOSPrintXML.escape("a & <b>") == "a &amp; &lt;b&gt;")
    #expect(!EPOSPrintXML.escape("a & b").contains("&amp;amp;"))
}

@Test func cutsOnlyWhenAsked() {
    let cutting = EPOSPrintXML.body(for: PrintDocument(title: "T", lines: [], cutAtEnd: true))
    let notCutting = EPOSPrintXML.body(for: PrintDocument(title: "T", lines: [], cutAtEnd: false))
    #expect(cutting.contains("<cut"))
    #expect(!notCutting.contains("<cut"))
}
