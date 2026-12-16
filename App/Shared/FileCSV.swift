import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Un CSV da condividere come file, con il suo nome.
///
/// `ShareLink` con una `String` condividerebbe del testo: Mail lo incollerebbe
/// nel corpo e Files non saprebbe che farne. Come file `.csv` si apre in
/// Numbers o Excel e si allega com'è.
struct FileCSV: Transferable, Equatable {
    let nome: String
    let testo: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { file in
            Data(file.testo.utf8)
        }
        .suggestedFileName { $0.nome }
    }
}
