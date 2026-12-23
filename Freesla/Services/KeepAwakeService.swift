//
//  KeepAwakeService.swift
//  Freesla
//
//  Evita que el Mac entre en reposo por inactividad: a mano (un rato o hasta quitarlo) o mientras un agente trabaja.
//  Usa una "aserción" de energía de IOKit, lo mismo que el comando `caffeinate -i`. La pantalla sí puede apagarse,
//  y cerrar la tapa duerme el Mac igualmente. Si Freesla se cierra, macOS retira la aserción solo.
//

import Foundation
import IOKit.pwr_mgt

/// Qué hacer según la situación. Es lógica pura (sin IOKit ni temporizadores), para poder probarla.
nonisolated struct KeepAwakeDecision: Equatable {
    enum Manual: Equatable {
        case off
        case until(Date)
        case indefinite
    }
    enum Reason: Equatable { case manual, agents }

    /// Modo manual que queda (se apaga al vencer o con batería baja).
    var manual: Manual
    /// Por qué se mantiene despierto; nil = puede dormirse.
    var reason: Reason?
    /// Cuándo hay que volver a decidir aunque no cambie nada.
    var nextCheck: Date?

    /// - Parameter agentsUntil: hasta cuándo cuenta el trabajo de los agentes; nil si no trabaja ninguno o el modo está apagado.
    static func make(manual: Manual, agentsUntil: Date?, batteryLow: Bool, now: Date) -> KeepAwakeDecision {
        guard !batteryLow else { return KeepAwakeDecision(manual: .off) }
        switch manual {
        case .indefinite:
            return KeepAwakeDecision(manual: manual, reason: .manual)
        case .until(let date) where date > now:
            return KeepAwakeDecision(manual: manual, reason: .manual, nextCheck: date)
        case .off, .until:
            guard let agentsUntil, agentsUntil > now else { return KeepAwakeDecision(manual: .off) }
            return KeepAwakeDecision(manual: .off, reason: .agents, nextCheck: agentsUntil)
        }
    }
}

@Observable
final class KeepAwakeService {
    private(set) var manual = KeepAwakeDecision.Manual.off
    /// Por qué está despierto ahora mismo; nil = el Mac puede dormirse con normalidad.
    private(set) var reason: KeepAwakeDecision.Reason?

    @ObservationIgnored private var agentsUntil: Date?
    @ObservationIgnored private var batteryLow = false
    @ObservationIgnored private var assertion: IOPMAssertionID?
    @ObservationIgnored private var timer: Timer?

    /// Mantiene el Mac despierto `minutes` minutos, o hasta que se quite si es nil.
    func keep(minutes: Int?) {
        manual = minutes.map { .until(Date.now.addingTimeInterval(TimeInterval($0 * 60))) } ?? .indefinite
        evaluate()
    }

    /// Quita el modo manual (el de los agentes se apaga con su interruptor).
    func stop() {
        manual = .off
        evaluate()
    }

    /// Lo llama el AppDelegate cuando cambian las sesiones de los agentes, la batería o los ajustes.
    func update(agentsUntil: Date?, batteryLow: Bool) {
        self.agentsUntil = agentsUntil
        self.batteryLow = batteryLow
        evaluate()
    }

    private func evaluate() {
        let decision = KeepAwakeDecision.make(manual: manual, agentsUntil: agentsUntil, batteryLow: batteryLow, now: .now)
        if manual != decision.manual { manual = decision.manual }
        setAssertion(decision.reason != nil)
        let newReason = assertion == nil ? nil : decision.reason
        if reason != newReason { reason = newReason }

        timer?.invalidate()
        timer = nil
        guard let next = decision.nextCheck else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func setAssertion(_ active: Bool) {
        if active, assertion == nil {
            var id = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertPreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Freesla: mantener despierto" as CFString, &id
            )
            guard result == kIOReturnSuccess else {
                NSLog("Freesla: no se pudo mantener despierto el Mac: \(result)")
                manual = .off
                return
            }
            assertion = id
        } else if !active, let id = assertion {
            IOPMAssertionRelease(id)
            assertion = nil
        }
    }
}
