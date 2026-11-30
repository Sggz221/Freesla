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

@Observable
final class BatteryService {
    private(set) var percent: Int?
    private(set) var isCharging = false
    private(set) var isPluggedIn = false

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
            checkLow()
            return
        }
        percent = nil // sin batería interna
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
