//
//  BluetoothBatteryTests.swift
//  FreeslaTests
//
//  Un dispositivo desconectado no puede seguir mostrando su batería, aunque una fuente aún lo recuerde.
//

import Foundation
import Testing
@testable import Freesla

struct BluetoothBatteryTests {
    private func device(_ name: String, _ percent: Int) -> BluetoothBattery {
        BluetoothBattery(name: name, percent: percent, symbol: "headphones")
    }

    @Test func disconnectedDevicesAreDroppedFromEverySourceThatRemembersThem() {
        let merged = BluetoothBatteryService.merge(
            gatt: [device("Auriculares", 80), device("Mando", 50)], polled: [],
            nothing: [device("Nothing Headphone (a)", 70)],
            disconnected: ["auriculares", "nothing headphone (a)"]
        )
        #expect(merged.map(\.name) == ["Mando"])
    }

    @Test func laterSourcesWin() {
        let merged = BluetoothBatteryService.merge(
            gatt: [device("A", 10)], polled: [device("A", 20)], nothing: [device("A", 30)], disconnected: []
        )
        #expect(merged.map(\.percent) == [30])
    }

    @Test func parsesConnectedAndDisconnected() {
        let json = """
        {"SPBluetoothDataType": [{
          "device_connected": [{"AirPods": {"device_batteryLevelLeft": "80%", "device_batteryLevelRight": "75%"}}, {"Mando": {}}],
          "device_not_connected": [{"Nothing Headphone (a)": {}}, {"Mando": {}}]
        }]}
        """
        let result = BluetoothBatteryService.parseSystemProfiler(Data(json.utf8))
        #expect(result.devices.map(\.percent) == [75])
        #expect(result.disconnected == ["nothing headphone (a)"]) // hay otro «Mando» conectado
    }

    /// Con nada conectado, `system_profiler` no incluye la clave `device_connected`.
    @Test func parsesWithNothingConnected() {
        let json = #"{"SPBluetoothDataType": [{"device_not_connected": [{"Teclado": {}}]}]}"#
        let result = BluetoothBatteryService.parseSystemProfiler(Data(json.utf8))
        #expect(result.devices.isEmpty)
        #expect(result.disconnected == ["teclado"])
    }
}
