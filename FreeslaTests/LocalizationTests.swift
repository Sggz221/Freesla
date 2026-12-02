//
//  LocalizationTests.swift
//  FreeslaTests
//
//  Idiomas de la app: inglés (también para cualquier idioma sin traducción), español neutro y variantes para
//  Latinoamérica (es-419) donde macOS usa otras palabras ("Configuración" en vez de "Ajustes").
//  Las claves del catálogo son el texto en español del código.
//
//  Para probar un idioma concreto: xcodebuild test … -testLanguage en   (o es, es-MX…)
//

import Foundation
import Testing
@testable import Freesla

struct LocalizationTests {
    /// El catálogo, leído del código fuente (no del producto compilado) para revisar lo que se escribe a mano.
    private static let catalogURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Freesla/Localizable.xcstrings")

    private static func catalog() throws -> [String: [String: String]] {
        let json = try JSONSerialization.jsonObject(with: Data(contentsOf: catalogURL)) as? [String: Any] ?? [:]
        let strings = json["strings"] as? [String: [String: Any]] ?? [:]
        return strings.mapValues { entry in
            let localizations = entry["localizations"] as? [String: [String: Any]] ?? [:]
            return localizations.compactMapValues { ($0["stringUnit"] as? [String: Any])?["value"] as? String }
        }
    }

    /// Cada texto tiene inglés y español: si Xcode añade una clave nueva al compilar, este test avisa de que falta traducirla.
    @Test func everyStringHasEnglishAndSpanish() throws {
        for (key, values) in try Self.catalog() {
            #expect(!(values["en"] ?? "").isEmpty, "falta el inglés de «\(key)»")
            #expect(!(values["es"] ?? "").isEmpty, "falta el español de «\(key)»")
        }
    }

    /// Las traducciones conservan los huecos de formato (%lld, %@): si no, el texto saldría con datos cambiados o roto.
    @Test func translationsKeepFormatSpecifiers() throws {
        let specifier = /%(?:\d+\$)?(?:lld|@|%)/
        func specifiers(_ text: String) -> [String] { text.matches(of: specifier).map { String($0.output) }.sorted() }
        for (key, values) in try Self.catalog() {
            for (language, value) in values {
                #expect(specifiers(value) == specifiers(key), "«\(key)» en \(language): «\(value)»")
            }
        }
    }

    /// Lo que de verdad ve la app con el idioma del sistema (el de la prueba, con -testLanguage).
    @Test func lookupFollowsTheSystemLanguage() {
        let language = Bundle.main.preferredLocalizations.first ?? "en"
        let settings = String(localized: "Ajustes…")
        let music = String(localized: "Música")
        switch language {
        case "es-419":
            #expect(settings == "Configuración…")
            #expect(music == "Música")
        case "es":
            #expect(settings == "Ajustes…")
            #expect(music == "Música")
        default: // inglés y cualquier idioma sin traducción
            #expect(settings == "Settings…")
            #expect(music == "Music")
        }
    }
}
