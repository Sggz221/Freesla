//
//  Fmt.swift
//  Freesla
//
//  Pequeñas utilidades de formato para las vistas.
//

import Foundation

nonisolated enum Fmt {
    /// 1234567 → "1,2 M" (según el idioma del sistema).
    static func tokens(_ value: Int) -> String {
        value.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
    }

    /// 125 → "2:05"
    static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Tiempo que falta hasta `date`: "2 h 10 min", "3 d 4 h", "ahora".
    static func remaining(until date: Date?) -> String {
        guard let date else { return "—" }
        let seconds = date.timeIntervalSinceNow
        return seconds > 60 ? duration(seconds) : String(localized: "ahora")
    }

    /// Duración aproximada: "2 h 10 min", "3 d 4 h", "5 min".
    static func duration(_ interval: TimeInterval) -> String {
        let seconds = Int(interval)
        let days = seconds / 86_400
        let hours = seconds % 86_400 / 3600
        let minutes = seconds % 3600 / 60
        // Con `String(localized:)` cada idioma decide el formato ("2 d 4 h" en español, "2d 4h" en inglés).
        if days > 0 { return String(localized: "\(days) d \(hours) h") }
        if hours > 0 { return String(localized: "\(hours) h \(minutes) min") }
        return String(localized: "\(minutes) min")
    }

    /// Bytes con la unidad que toque: "512 KB", "12,3 GB" (base 1024, como Monitor de Actividad).
    static func bytes(_ value: UInt64) -> String {
        Int64(clamping: value).formatted(.byteCount(style: .memory))
    }
}
