import Foundation

/// L'ultima copia buona di ciò che la postazione legge dal server.
///
/// Non è un database offline: è la fotografia dell'ultima lettura riuscita, che
/// si mostra quando la rete non risponde. Prezzi, esauriti e tavoli li decide
/// comunque il server quando la comanda arriva.
protocol LocalCache: Sendable {
    func data(for key: String) -> Data?
    func store(_ data: Data, for key: String)
}

extension LocalCache {
    /// Una copia illeggibile (formato cambiato da un aggiornamento) vale come
    /// una copia che non c'è.
    func read<Value: Decodable>(_ type: Value.Type, for key: String) -> Value? {
        data(for: key).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }

    func write(_ value: some Encodable, for key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        store(data, for: key)
    }
}

/// La copia su disco: un file per voce in Application Support.
struct FileCache: LocalCache {
    let directory: URL

    static let app = FileCache(
        directory: URL.applicationSupportDirectory
            .appending(path: "EasyManager", directoryHint: .isDirectory)
            .appending(path: "last-known", directoryHint: .isDirectory)
    )

    func data(for key: String) -> Data? {
        try? Data(contentsOf: file(key))
    }

    /// Se il disco non scrive si resta con la copia di prima: non è un errore
    /// da mostrare a chi sta servendo.
    func store(_ data: Data, for key: String) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file(key), options: .atomic)
    }

    private func file(_ key: String) -> URL {
        directory.appending(path: "\(key).json", directoryHint: .notDirectory)
    }
}
