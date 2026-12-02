//
//  AdapterRestartPolicyTests.swift
//  FreeslaTests
//
//  Cuándo se relanza el adaptador de música (API privada de macOS) y cuándo se da por roto.
//

import Testing
@testable import Freesla

struct AdapterRestartPolicyTests {
    @Test func restartsWithGrowingDelay() {
        var policy = AdapterRestartPolicy()
        // Muere tras funcionar un rato: no cuenta como fallo al arrancar, solo se relanza con espera creciente.
        let delays = (0..<8).map { _ in policy.processEnded(receivedData: true, uptime: 300) }

        #expect(delays == [1, 2, 4, 8, 16, 32, 60, 60].map { .restart(after: $0) })
    }

    @Test func givesUpAfterFiveEarlyDeathsInARow() {
        var policy = AdapterRestartPolicy()

        let decisions = (0..<5).map { _ in policy.processEnded(receivedData: false, uptime: 1) }

        #expect(decisions.prefix(4).allSatisfy { $0 != .giveUp })
        #expect(decisions.last == .giveUp)
    }

    @Test func aWorkingRunResetsTheEarlyDeaths() {
        var policy = AdapterRestartPolicy()
        for _ in 0..<4 { _ = policy.processEnded(receivedData: false, uptime: 1) }

        policy.receivedData() // vuelve a mandar datos: funciona

        #expect(policy.earlyFailures == 0)
        #expect(policy.processEnded(receivedData: false, uptime: 1) == .restart(after: 1))
    }

    @Test func slowDeathsWithoutDataAreNotEarly() {
        var policy = AdapterRestartPolicy()

        for _ in 0..<10 {
            #expect(policy.processEnded(receivedData: false, uptime: 30) != .giveUp)
        }
    }
}
