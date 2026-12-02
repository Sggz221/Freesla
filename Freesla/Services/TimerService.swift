//
//  TimerService.swift
//  Freesla
//
//  Temporizador / pomodoro. Guardamos el instante final (`endDate`) en vez de ir restando segundos:
//  así el tiempo restante es exacto aunque la app se retrase, y las vistas lo calculan con un `TimelineView`.
//

import Foundation

nonisolated enum TimerKind: Sendable {
    case focus
    case rest
    case custom

    var title: String {
        switch self {
        case .focus: String(localized: "Enfoque")
        case .rest: String(localized: "Descanso")
        case .custom: String(localized: "Temporizador")
        }
    }
}

nonisolated enum TimerState: Sendable {
    case idle
    case running
    case paused
    /// Recién terminado: se queda unos segundos para que se vea el aviso y vuelve solo a `idle`.
    case finished
}

@Observable
final class TimerService {
    private(set) var state: TimerState = .idle
    private(set) var kind: TimerKind = .focus
    /// Duración total de la cuenta actual (para el anillo de progreso).
    private(set) var total: TimeInterval = 0

    /// Se llama una vez al llegar a cero.
    @ObservationIgnored var onFinish: ((TimerKind) -> Void)?

    @ObservationIgnored private var endDate: Date?
    @ObservationIgnored private var pausedRemaining: TimeInterval = 0
    @ObservationIgnored private var finishTask: Task<Void, Never>?
    @ObservationIgnored private var clearTask: Task<Void, Never>?

    var isActive: Bool { state != .idle }

    /// Segundos que faltan en el instante `date`.
    func remaining(at date: Date) -> TimeInterval {
        switch state {
        case .running: max(0, (endDate ?? date).timeIntervalSince(date))
        case .paused: pausedRemaining
        case .idle, .finished: 0
        }
    }

    func progress(at date: Date) -> Double {
        guard total > 0, state != .idle else { return 0 }
        return 1 - remaining(at: date) / total
    }

    func start(minutes: Int, kind: TimerKind) {
        clearTask?.cancel()
        self.kind = kind
        total = TimeInterval(max(1, minutes) * 60)
        run(for: total)
    }

    func pause() {
        guard state == .running else { return }
        pausedRemaining = remaining(at: .now)
        finishTask?.cancel()
        endDate = nil
        state = .paused
    }

    func resume() {
        guard state == .paused else { return }
        run(for: pausedRemaining)
    }

    func addMinute() {
        switch state {
        case .running:
            total += 60
            run(for: remaining(at: .now) + 60)
        case .paused:
            total += 60
            pausedRemaining += 60
        default: break
        }
    }

    func reset() {
        finishTask?.cancel()
        clearTask?.cancel()
        endDate = nil
        state = .idle
    }

    private func run(for seconds: TimeInterval) {
        let end = Date.now.addingTimeInterval(seconds)
        endDate = end
        state = .running
        finishTask?.cancel()
        finishTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds)) // el reloj continuo sigue contando con el Mac dormido
            guard !Task.isCancelled else { return }
            self?.finish()
        }
    }

    private func finish() {
        endDate = nil
        state = .finished
        onFinish?(kind)
        clearTask?.cancel()
        clearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(30))
            guard !Task.isCancelled, self?.state == .finished else { return }
            self?.state = .idle
        }
    }
}

nonisolated extension Fmt {
    /// Cuenta atrás compacta para la "oreja": "24:59" o, a partir de una hora, "1h25".
    static func countdown(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        if total >= 3600 { return String(format: "%dh%02d", total / 3600, total % 3600 / 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// Cuenta atrás completa para la pantalla: "24:59" o "1:25:00".
    static func countdownLong(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        if total >= 3600 { return String(format: "%d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60) }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
