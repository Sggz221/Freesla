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
    /// Dispositivos que macOS da por desconectados (nombres en minúsculas), según `system_profiler`.
    @ObservationIgnored private var disconnected: Set<String> = []
    @ObservationIgnored private var alerted: [String: Set<Int>] = [:]
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var isPolling = false
    /// Algo cambió durante una lectura: su resultado puede ser antiguo, así que se repite al acabar.
    @ObservationIgnored private var pollAgain = false
    @ObservationIgnored private var changeTask: Task<Void, Never>?
    @ObservationIgnored private let connections = BluetoothConnectionObserver()
    @ObservationIgnored private let gattReader = GATTBatteryReader()
    @ObservationIgnored private let nothingReader = NothingBatteryReader()

    /// Empieza a leer (al activarlo en ajustes o encenderse la pantalla). Si ya estaba en marcha, no hace nada.
    func start() {
        guard timer == nil else { return }
        gattReader.onUpdate = { [weak self] devices in
            self?.gatt = devices
            self?.merge()
        }
        gattReader.onPowerChange = { [weak self] in self?.refresh() }
        gattReader.start()
        nothingReader.onUpdate = { [weak self] devices in
            self?.nothing = devices
            self?.merge()
        }
        connections.onChange = { [weak self] in self?.connectionsChanged() }
        connections.start()
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 10 // margen para que macOS agrupe despertares
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    /// Deja de leer (desactivado en ajustes o pantalla apagada).
    func stop() {
        timer?.invalidate()
        timer = nil
        changeTask?.cancel()
    }

    /// Se ha conectado o desconectado algo: se quita ya lo que falte y se relee todo cuando la conexión se asiente.
    private func connectionsChanged() {
        guard timer != nil else { return }
        refresh()
        changeTask?.cancel()
        changeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.refresh(force: true)
        }
    }

    /// Vuelve a leer las fuentes (cada minuto, al expandir la isla y al conectar o desconectar algo).
    func refresh(force: Bool = false) {
        guard timer != nil else { return }
        gattReader.rescan()
        nothingReader.refresh(force: force)
        guard !isPolling else { pollAgain = true; return }
        isPolling = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let registry = Self.readRegistry()
            let profiler = Self.readSystemProfiler()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.pollFinished(registry + profiler.devices, disconnected: profiler.disconnected)
                }
            }
        }
    }

    private func pollFinished(_ devices: [BluetoothBattery], disconnected: Set<String>) {
        polled = devices
        self.disconnected = disconnected
        isPolling = false
        merge()
        if pollAgain {
            pollAgain = false
            refresh()
        }
    }

    private func merge() {
        let merged = Self.merge(gatt: gatt, polled: polled, nothing: nothing, disconnected: disconnected)
        if merged != devices { devices = merged }
        checkLow()
    }

    /// Une las fuentes: si un dispositivo sale en varias, gana la última. Lo que macOS da por desconectado no se
    /// muestra aunque una fuente aún lo recuerde.
    nonisolated static func merge(gatt: [BluetoothBattery], polled: [BluetoothBattery], nothing: [BluetoothBattery],
                                  disconnected: Set<String>) -> [BluetoothBattery] {
        var byID: [String: BluetoothBattery] = [:]
        for device in gatt where !disconnected.contains(device.id) { byID[device.id] = device }
        for device in polled { byID[device.id] = device } // estas fuentes solo listan lo conectado
        for device in nothing where !disconnected.contains(device.id) { byID[device.id] = device }
        return byID.values.sorted { $0.name < $1.name }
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
    nonisolated private static func readSystemProfiler() -> (devices: [BluetoothBattery], disconnected: Set<String>) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return ([], []) }
        let data = pipe.fileHandleForReading.readDataToEndOfFile() // antes de waitUntilExit, para no bloquear la tubería
        process.waitUntilExit()
        return parseSystemProfiler(data)
    }

    /// Dispositivos conectados con batería, y los nombres (en minúsculas) de los que no están conectados.
    nonisolated static func parseSystemProfiler(_ data: Data) -> (devices: [BluetoothBattery], disconnected: Set<String>) {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]],
              let section = sections.first else { return ([], []) }
        // Con nada conectado, la clave `device_connected` no aparece.
        let connected = section["device_connected"] as? [[String: Any]] ?? []
        let notConnected = section["device_not_connected"] as? [[String: Any]] ?? []
        // Dos dispositivos iguales comparten nombre: si uno está conectado, el nombre cuenta como conectado.
        let connectedNames = Set(connected.flatMap(\.keys).map { $0.lowercased() })
        let disconnected = Set(notConnected.flatMap(\.keys).map { $0.lowercased() }).subtracting(connectedNames)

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
        return (result, disconnected)
    }
}

// MARK: - GATT (CoreBluetooth)

/// Busca dispositivos ya conectados al Mac que ofrezcan el servicio estándar de batería (0x180F),
/// se conecta, lee la característica "Battery Level" (0x2A19) y **suelta la conexión**.
/// Si nos quedáramos conectados, nuestra propia conexión podría mantener vivo el enlace BLE: al desconectar el
/// dispositivo no llegaría `didDisconnectPeripheral` y su batería se quedaría en la isla hasta reiniciar la app.
/// CoreBluetooth pide permiso de Bluetooth la primera vez (ver NSBluetoothAlwaysUsageDescription).
final class GATTBatteryReader: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    private static let batteryService = CBUUID(string: "180F")
    private static let batteryLevel = CBUUID(string: "2A19")
    /// Mínimo entre lecturas de un dispositivo, y tiempo máximo que se espera una respuesta.
    private static let readInterval: TimeInterval = 20

    var onUpdate: (([BluetoothBattery]) -> Void)?
    /// El Bluetooth se ha encendido o apagado.
    var onPowerChange: (() -> Void)?
    private var central: CBCentralManager?
    /// Lecturas en curso (hay que retener el `CBPeripheral` mientras tanto).
    private var reading: [UUID: CBPeripheral] = [:]
    private var lastRead: [UUID: Date] = [:]
    private var levels: [UUID: BluetoothBattery] = [:]

    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main) // callbacks en el hilo principal
    }

    /// Quita los que ya no están conectados y lee el nivel de los demás.
    func rescan() {
        guard let central, central.state == .poweredOn else { return }
        let connected = central.retrieveConnectedPeripherals(withServices: [Self.batteryService])
        let ids = Set(connected.map(\.identifier))
        for (id, peripheral) in reading {
            // Desconectado a medias, o no contesta: se suelta.
            let isStuck = Date.now.timeIntervalSince(lastRead[id] ?? .distantPast) > Self.readInterval
            if !ids.contains(id) || isStuck { release(peripheral) }
        }
        lastRead = lastRead.filter { ids.contains($0.key) }
        let present = levels.filter { ids.contains($0.key) }
        if present.count != levels.count {
            levels = present
            publish()
        }

        for peripheral in connected where reading[peripheral.identifier] == nil {
            let id = peripheral.identifier
            guard Date.now.timeIntervalSince(lastRead[id] ?? .distantPast) > Self.readInterval else { continue }
            lastRead[id] = .now
            reading[id] = peripheral
            peripheral.delegate = self
            central.connect(peripheral)
        }
    }

    /// Termina una lectura y suelta nuestra conexión. Si el sistema u otra app lo usan, el dispositivo sigue conectado.
    private func release(_ peripheral: CBPeripheral) {
        reading[peripheral.identifier] = nil
        central?.cancelPeripheralConnection(peripheral)
    }

    /// La conexión se perdió a media lectura. (Tras `release` ya no está en `reading`: ese aviso es el nuestro.)
    private func connectionLost(_ peripheral: CBPeripheral) {
        guard reading.removeValue(forKey: peripheral.identifier) != nil else { return }
        if levels.removeValue(forKey: peripheral.identifier) != nil { publish() }
    }

    private func publish() { onUpdate?(Array(levels.values)) }

    // MARK: CBCentralManagerDelegate (se llaman en la cola principal, por eso `assumeIsolated`)

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            if central.state != .poweredOn {
                // Al apagar el Bluetooth no llega un aviso por dispositivo: se olvida todo de golpe.
                reading = [:]
                lastRead = [:]
                levels = [:]
                publish()
            }
            onPowerChange?()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated { peripheral.discoverServices([Self.batteryService]) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { connectionLost(peripheral) }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { connectionLost(peripheral) }
    }

    // MARK: CBPeripheralDelegate

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            let services = (peripheral.services ?? []).filter { $0.uuid == Self.batteryService }
            if services.isEmpty { release(peripheral) }
            for service in services { peripheral.discoverCharacteristics([Self.batteryLevel], for: service) }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for characteristic in service.characteristics ?? [] where characteristic.uuid == Self.batteryLevel {
                peripheral.readValue(for: characteristic)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        MainActor.assumeIsolated {
            guard characteristic.uuid == Self.batteryLevel, reading[peripheral.identifier] != nil else { return }
            release(peripheral) // ya tenemos la respuesta (o un error): no nos quedamos conectados
            guard error == nil, let byte = characteristic.value?.first else { return }
            let name = peripheral.name ?? String(localized: "Dispositivo Bluetooth")
            levels[peripheral.identifier] = BluetoothBattery(
                name: name, percent: Int(min(byte, 100)),
                symbol: BluetoothBattery.symbol(name: name, minorType: nil)
            )
            publish()
        }
    }
}
