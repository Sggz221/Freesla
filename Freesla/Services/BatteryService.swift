//
//  BatteryService.swift
//  Freesla
//
//  Nivel y estado de la batería interna. IOKit avisa con un "run loop source" cada vez que
//  cambia algo (porcentaje, enchufar/desenchufar), así que no hace falta sondear con un timer.
//  En un Mac de sobremesa no hay batería interna: `percent` se queda en nil y la UI no muestra nada.
//

import Foundation
import IOKit.ps

/// Salud, ciclos y potencia: no están en la API pública de energía, salen del driver de la batería (IOKit).
nonisolated struct BatteryDetails: Equatable {
    /// Capacidad máxima actual respecto a la de fábrica, en % (la "capacidad máxima" de Ajustes del Sistema).
    var health: Int?
    var cycles: Int?
    /// Vatios que entran (cargando) o salen (con batería), siempre en positivo.
    var watts: Double?

    init(properties: [String: Any]) {
        let data = properties["BatteryData"] as? [String: Any] ?? [:]
        // Según el modelo y la versión de macOS, la clave está en un nivel o en el otro.
        func number(_ key: String) -> NSNumber? { (properties[key] ?? data[key]) as? NSNumber }

        if let full = number("NominalChargeCapacity")?.doubleValue,
           let design = number("DesignCapacity")?.doubleValue, design > 0 {
            health = min(100, Int((full / design * 100).rounded())) // nueva, puede superar un poco la de fábrica
        }
        cycles = number("CycleCount")?.intValue
        // mV × mA = µW. La corriente es negativa al descargar (`int64Value` recupera el signo).
        if let voltage = number("Voltage")?.doubleValue, let amperage = number("Amperage")?.int64Value {
            watts = abs(voltage * Double(amperage)) / 1_000_000
        }
    }
}

@Observable
final class BatteryService {
    private(set) var percent: Int?
    private(set) var isCharging = false
    private(set) var isPluggedIn = false
    /// Minutos hasta agotarse o hasta la carga completa; nil mientras macOS lo calcula.
    private(set) var minutesRemaining: Int?
    /// Se lee solo con la categoría Sistema a la vista (ver `refreshDetails`).
    private(set) var details: BatteryDetails?

    /// Umbral de "batería baja" (y el aviso más urgente).
    nonisolated static var lowThreshold: Int { UserDefaults.standard.value(Setting.lowBatteryThreshold) }
    nonisolated static var criticalThreshold: Int { Setting.criticalBatteryThreshold }

    var hasBattery: Bool { percent != nil }
    var isLow: Bool { (percent ?? 100) <= Self.lowThreshold && !isPluggedIn }

    /// Se llama una vez al cruzar cada umbral (20 % y 10 %) con el Mac desenchufado.
    @ObservationIgnored var onLow: ((Int) -> Void)?

    @ObservationIgnored private var source: CFRunLoopSource?
    /// Umbrales que ya avisaron en esta descarga; se reinician al enchufar o al recargar por encima.
    @ObservationIgnored private var alerted: Set<Int> = []

    func start() {
        refresh()
        // Callback de C: no puede capturar variables, así que pasamos `self` como puntero opaco.
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let service = Unmanaged<BatteryService>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { service.refresh() }
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
    }

    func refresh() {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else { return }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let max = description[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }

            percent = current * 100 / max
            isCharging = description[kIOPSIsChargingKey] as? Bool ?? false
            isPluggedIn = description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            let key = isCharging ? kIOPSTimeToFullChargeKey : kIOPSTimeToEmptyKey
            minutesRemaining = (description[key] as? Int).flatMap { $0 > 0 ? $0 : nil } // -1: calculando
            checkLow()
            return
        }
        percent = nil // sin batería interna
    }

    func refreshDetails() {
        guard hasBattery else { return }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let properties = unmanaged?.takeRetainedValue() as? [String: Any] else { return }
        details = BatteryDetails(properties: properties)
    }

    private func checkLow() {
        guard let percent else { return }
        if isPluggedIn { alerted.removeAll(); return }
        alerted = alerted.filter { percent <= $0 } // si subió por encima de un umbral, se rearma

        let crossed = [Self.lowThreshold, Self.criticalThreshold].filter { percent <= $0 && !alerted.contains($0) }
        guard !crossed.isEmpty else { return }
        alerted.formUnion(crossed)
        if UserDefaults.standard.value(Setting.lowBatteryAutoOpen), UserDefaults.standard.value(Setting.showMacBattery) {
            onLow?(percent)
        }
    }
}
