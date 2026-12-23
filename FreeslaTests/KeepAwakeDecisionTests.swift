//
//  KeepAwakeDecisionTests.swift
//  FreeslaTests
//
//  Cuándo se mantiene despierto el Mac y cuándo se deja dormir.
//

import Foundation
import Testing
@testable import Freesla

struct KeepAwakeDecisionTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func decide(_ manual: KeepAwakeDecision.Manual, agentsUntil: Date? = nil, batteryLow: Bool = false) -> KeepAwakeDecision {
        .make(manual: manual, agentsUntil: agentsUntil, batteryLow: batteryLow, now: now)
    }

    @Test func manualLastsUntilItsTime() {
        let end = now.addingTimeInterval(60)
        #expect(decide(.until(end)) == KeepAwakeDecision(manual: .until(end), reason: .manual, nextCheck: end))
        #expect(decide(.until(now)) == KeepAwakeDecision(manual: .off))
        #expect(decide(.indefinite).reason == .manual)
    }

    @Test func workingAgentsKeepItAwakeUntilTheyGoStale() {
        let end = now.addingTimeInterval(7200)
        #expect(decide(.off, agentsUntil: end) == KeepAwakeDecision(manual: .off, reason: .agents, nextCheck: end))
        #expect(decide(.off, agentsUntil: now).reason == nil)
        #expect(decide(.until(now), agentsUntil: end).reason == .agents) // vence el manual y sigue el agente
    }

    @Test func lowBatteryAlwaysWins() {
        #expect(decide(.indefinite, agentsUntil: now.addingTimeInterval(60), batteryLow: true) == KeepAwakeDecision(manual: .off))
    }
}
