//
//  TestSupport.swift
//  FreeslaTests
//
//  Utilidades comunes de los tests.
//

import Foundation

/// Carpeta temporal propia de un test; se borra sola al terminar (`deinit`, como un `IDisposable` que se libera
/// al salir del ámbito: ARC destruye el objeto en cuanto deja de usarse).
final class TemporaryDirectory {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appending(path: "FreeslaTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    func file(_ name: String) -> URL { url.appending(path: name) }
}

/// Lee un JSON como diccionario (para comparar lo que deja el instalador en el archivo).
func readJSON(_ url: URL) throws -> [String: Any] {
    let data = try Data(contentsOf: url)
    return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
}

func writeJSON(_ object: [String: Any], to url: URL) throws {
    let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    try data.write(to: url)
}
