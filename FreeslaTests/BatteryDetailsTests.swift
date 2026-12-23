//
//  BatteryDetailsTests.swift
//  FreeslaTests
//
//  Salud, ciclos y vatios a partir de las propiedades del driver de la batería.
//

import Foundation
import Testing
@testable import Freesla

struct BatteryDetailsTests {
    @Test func readsBothLevelsAndTheSignedCurrent() throws {
        let details = BatteryDetails(properties: [
            "CycleCount": 13, "Voltage": 12_000,
            "Amperage": NSNumber(value: UInt64(bitPattern: -500)), // así llega una corriente negativa
            "BatteryData": ["NominalChargeCapacity": 4000, "DesignCapacity": 5000],
        ])
        #expect(details.health == 80)
        #expect(details.cycles == 13)
        #expect(abs(try #require(details.watts) - 6) < 0.001)
    }

    @Test func healthNeverGoesOver100() {
        #expect(BatteryDetails(properties: ["NominalChargeCapacity": 4705, "DesignCapacity": 4629]).health == 100)
    }

    @Test func missingDataStaysEmpty() {
        let details = BatteryDetails(properties: [:])
        #expect(details.health == nil && details.cycles == nil && details.watts == nil)
    }
}
