//
//  BluetoothBatteryService.swift
//  Freesla
//
//  Batería de dispositivos Bluetooth conectados. macOS no tiene una API pública para esto, así que
//  combinamos cuatro fuentes (de menos a más fiable; si un dispositivo sale en varias, gana la última):
//    1. GATT "Battery Service" (0x180F) vía CoreBluetooth: la mayoría de dispositivos BLE (pide permiso de Bluetooth).
//    2. Registro de IOKit (`BatteryPercent`): teclados, ratones y mandos HID.
//    3. `system_profiler SPBluetoothDataType`: AirPods (con izquierdo/derecho/estuche) y otros Apple.
//    4. Protocolo propio de Nothing / CMF por RFCOMM (ver NothingBatteryReader).
//  Un dispositivo que no publique su batería por ninguna vía simplemente no aparece.
//

import CoreBluetooth
import Foundation
import IOKit

nonisolated struct BluetoothBattery: Identifiable, Equatable, Sendable {
    var id: String { name.lowercased() }
    let name: String
    let percent: Int
    let symbol: String
    /// Detalle para el tooltip (p. ej. "Izq. 80 % · Der. 75 % · Estuche 50 %").
    var detail: String?

    var isLow: Bool { percent <= BatteryService.lowThreshold }

    /// Icono según el tipo de dispositivo (por el tipo que informa macOS o, si no, por el nombre).
    static func symbol(name: String, minorType: String?) -> String {
        let text = "\(minorType ?? "") \(name)".lowercased()
        if text.contains("airpods") { return text.contains("max") ? "airpods.max" : "airpods" }
        if text.contains("headphone") || text.contains("headset") || text.contains("buds") { return "headphones" }
        if text.contains("keyboard") || text.contains("teclado") { return "keyboard" }
        if text.contains("trackpad") { return "rectangle.and.hand.point.up.left" }
        if text.contains("mouse") || text.contains("ratón") { return "computermouse" }
        if text.contains("gamepad") || text.contains("controller") || text.contains("joystick") { return "gamecontroller" }
        if text.contains("speaker") { return "hifispeaker" }
        return "dot.radiowaves.left.and.right"
    }
}

@Observable
final class BluetoothBatteryService {
    private(set) var devices: [BluetoothBattery] = []

    /// Se llama al cruzar el 20 % / 10 % de un dispositivo (una vez por umbral y descarga).
    @ObservationIgnored var onLow: ((BluetoothBattery) -> Void)?

    @ObservationIgnored private var polled: [BluetoothBattery] = []
    @ObservationIgnored private var gatt: [BluetoothBattery] = []
    @ObservationIgnored private var nothing: [BluetoothBattery] = []
    @ObservationIgnored private var alerted: [String: Set<Int>] = [:]
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isPolling = false
    @ObservationIgnored private let gattReader = GATTBatteryReader()
    @ObservationIgnored private let nothingReader = NothingBatteryReader()

    func start() {
        gattReader.onUpdate = { [weak self] devices in
            self?.gatt = devices
            self?.merge()
        }
        gattReader.start()
        nothingReader.onUpdate = { [weak self] devices in
            self?.nothing = devices
            self?.merge()
        }
        refresh()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Vuelve a leer las fuentes (cada minuto y cada vez que se expande la isla).
    func refresh() {
        gattReader.rescan()
        nothingReader.refresh()
        guard !isPolling else { return }
        isPolling = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = Self.readRegistry() + Self.readSystemProfiler()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.polled = found
                    self?.isPolling = false
                    self?.merge()
                }
            }
        }
    }

    private func merge() {
        var byID: [String: BluetoothBattery] = [:]
        for device in gatt + polled + nothing { byID[device.id] = device } // las fuentes posteriores pisan a las anteriores
        let merged = byID.values.sorted { $0.name < $1.name }
        if merged != devices { devices = merged }
        checkLow()
    }

    private func checkLow() {
        let present = Set(devices.map(\.id))
        alerted = alerted.filter { present.contains($0.key) } // si se desconecta, se rearma
        for device in devices {
            let done = alerted[device.id, default: []].filter { device.percent <= $0 } // si subió, se rearma
            let crossed = [BatteryService.lowThreshold, BatteryService.criticalThreshold]
                .filter { device.percent <= $0 && !done.contains($0) }
            alerted[device.id] = done.union(crossed)
            if !crossed.isEmpty, UserDefaults.standard.value(Setting.lowBatteryAutoOpen),
               UserDefaults.standard.value(Setting.showBluetoothBattery) { onLow?(device) }
        }
    }

    // MARK: - Fuentes sondeadas (se ejecutan en segundo plano)

    /// Teclados, ratones y mandos HID: `BatteryPercent` en el registro de IOKit.
    nonisolated private static func readRegistry() -> [BluetoothBattery] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AppleDeviceManagementHIDEventService"), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }

        var result: [BluetoothBattery] = []
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            var unmanaged: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(entry, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let properties = unmanaged?.takeRetainedValue() as? [String: Any],
               let percent = (properties["BatteryPercent"] as? NSNumber)?.intValue,
               let name = properties["Product"] as? String {
                result.append(BluetoothBattery(
                    name: name, percent: percent,
                    symbol: BluetoothBattery.symbol(name: name, minorType: nil)
                ))
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return result
    }

    /// AirPods y demás: `system_profiler` lista los conectados con sus niveles ("85%").
    nonisolated private static func readSystemProfiler() -> [BluetoothBattery] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile() // antes de waitUntilExit, para no bloquear la tubería
        process.waitUntilExit()

        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]],
              let connected = sections.first?["device_connected"] as? [[String: Any]] else { return [] }

        func level(_ info: [String: Any], _ key: String) -> Int? {
            (info[key] as? String).flatMap { Int($0.trimmingCharacters(in: CharacterSet(charactersIn: "% "))) }
        }

        var result: [BluetoothBattery] = []
        for device in connected {
            for (name, value) in device {
                guard let info = value as? [String: Any] else { continue }
                let main = level(info, "device_batteryLevelMain")
                let left = level(info, "device_batteryLevelLeft")
                let right = level(info, "device_batteryLevelRight")
                let box = level(info, "device_batteryLevelCase")
                guard let percent = main ?? [left, right].compactMap({ $0 }).min() else { continue }

                let parts = [left.map { String(localized: "Izq. \($0) %") }, right.map { String(localized: "Der. \($0) %") }, box.map { String(localized: "Estuche \($0) %") }]
                let detail = parts.compactMap { $0 }.joined(separator: " · ")
                result.append(BluetoothBattery(
                    name: name, percent: percent,
                    symbol: BluetoothBattery.symbol(name: name, minorType: info["device_minorType"] as? String),
                    detail: detail.isEmpty ? nil : detail
                ))
            }
        }
        return result
    }
}

// MARK: - GATT (CoreBluetooth)

/// Busca dispositivos ya conectados al Mac que ofrezcan el servicio estándar de batería (0x180F),
/// se conecta y lee/escucha la característica "Battery Level" (0x2A19).
/// CoreBluetooth pide permiso de Bluetooth la primera vez (ver NSBluetoothAlwaysUsageDescription).
final class GATTBatteryReader: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")

    var onUpdate: (([BluetoothBattery]) -> Void)?
    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var levels: [UUID: BluetoothBattery] = [:]

    func start() {
        central = CBCentralManager(delegate: self, queue: .main) // callbacks en el hilo principal
    }

    /// Conecta con los que aún no hemos visto (los ya conectados nos avisan solos de los cambios).
    func rescan() {
        guard let central, central.state == .poweredOn else { return }
        for peripheral in central.retrieveConnectedPeripherals(withServices: [Self.batteryService])
        where peripherals[peripheral.identifier] == nil {
            peripherals[peripheral.identifier] = peripheral
            peripheral.delegate = self
            central.connect(peripheral)
        }
    }

    private func forget(_ peripheral: CBPeripheral) {
        peripherals[peripheral.identifier] = nil
        if levels.removeValue(forKey: peripheral.identifier) != nil { onUpdate?(Array(levels.values)) }
    }

    // MARK: CBCentralManagerDelegate (se llaman en la cola principal, por eso `assumeIsolated`)

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated { rescan() }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated { peripheral.discoverServices([Self.batteryService]) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { forget(peripheral) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { forget(peripheral) }
    }

    // MARK: CBPeripheralDelegate

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for service in peripheral.services ?? [] where service.uuid == Self.batteryService {
                peripheral.discoverCharacteristics([Self.batteryLevel], for: service)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for characteristic in service.characteristics ?? [] where characteristic.uuid == Self.batteryLevel {
                peripheral.readValue(for: characteristic)
                if characteristic.properties.contains(.notify) { peripheral.setNotifyValue(true, for: characteristic) }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard characteristic.uuid == Self.batteryLevel, let byte = characteristic.value?.first else { return }
            let name = peripheral.name ?? String(localized: "Dispositivo Bluetooth")
            levels[peripheral.identifier] = BluetoothBattery(
                name: name, percent: Int(min(byte, 100)),
                symbol: BluetoothBattery.symbol(name: name, minorType: nil)
            )
            onUpdate?(Array(levels.values))
        }
    }
}
