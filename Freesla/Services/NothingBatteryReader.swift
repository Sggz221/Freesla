//
//  NothingBatteryReader.swift
//  Freesla
//
//  Lee la batería de auriculares Nothing / CMF conectados. Abre el canal RFCOMM propio del fabricante
//  (ver NothingProtocol), pide la batería, espera la respuesta y cierra. No dejamos el canal abierto:
//  estos dispositivos solo admiten una app a la vez y así no bloqueamos a Nothing X.
//
//  Requiere el permiso de Bluetooth (NSBluetoothAlwaysUsageDescription). Sin él, macOS no devuelve dispositivos.
//

import Foundation
import IOBluetooth
import OSLog

final class NothingBatteryReader: NSObject, IOBluetoothRFCOMMChannelDelegate {
    var onUpdate: (([BluetoothBattery]) -> Void)?

    private let log = Logger(subsystem: "com.sggz221.Freesla", category: "NothingBattery")
    private var results: [String: BluetoothBattery] = [:] // por dirección Bluetooth
    private var queue: [IOBluetoothDevice] = []
    private var current: Session?
    private var lastRun = Date.distantPast

    /// Una conversación con un dispositivo: canal abierto + datos recibidos hasta ahora.
    private final class Session {
        let device: IOBluetoothDevice
        var channel: IOBluetoothRFCOMMChannel?
        var buffer: [UInt8] = []
        var timeout: Task<Void, Never>?
        init(device: IOBluetoothDevice) { self.device = device }
    }

    /// Lee todos los dispositivos Nothing conectados. No se repite la lectura si se hizo hace menos de 20 s
    /// (salvo con `force`), pero los desconectados se quitan siempre.
    func refresh(force: Bool = false) {
        let connected = ((IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []).filter { $0.isConnected() }
        let addresses = Set(connected.compactMap(\.addressString))
        let stale = results.keys.filter { !addresses.contains($0) } // desconectados desde la última vez
        stale.forEach { results[$0] = nil }
        if !stale.isEmpty { publish() }

        guard current == nil, force || Date.now.timeIntervalSince(lastRun) > 20 else { return }
        lastRun = .now
        queue = connected.filter { channelID(of: $0) != nil }
        startNext()
    }

    // MARK: - Sesiones

    private func startNext() {
        guard current == nil, !queue.isEmpty else { return }
        let device = queue.removeFirst()
        guard let id = channelID(of: device) else { return startNext() }

        let session = Session(device: device)
        current = session
        var channel: IOBluetoothRFCOMMChannel?
        let status = device.openRFCOMMChannelAsync(&channel, withChannelID: id, delegate: self)
        guard status == kIOReturnSuccess else {
            log.error("No se pudo abrir RFCOMM con \(device.name ?? "?", privacy: .public): \(status)")
            return finish(session)
        }
        session.channel = channel
        session.timeout = Task { [weak self, weak session] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled, let self, let session else { return }
            log.error("Sin respuesta de batería de \(session.device.name ?? "?", privacy: .public)")
            finish(session)
        }
    }

    private func finish(_ session: Session) {
        session.timeout?.cancel()
        session.channel?.setDelegate(nil)
        _ = session.channel?.close()
        if current === session { current = nil }
        startNext()
    }

    /// Canal RFCOMM del servicio Nothing, o nil si el dispositivo no lo anuncia (no es Nothing/CMF).
    private func channelID(of device: IOBluetoothDevice) -> BluetoothRFCOMMChannelID? {
        let uuid = NothingProtocol.serviceUUID.uuid
        let sdpUUID = IOBluetoothSDPUUID(data: withUnsafeBytes(of: uuid) { Data($0) })
        guard let record = device.getServiceRecord(for: sdpUUID) else {
            // El registro SDP puede no estar en caché: lo pedimos para la próxima lectura (solo marcas del fabricante).
            let name = (device.name ?? "").lowercased()
            if name.contains("nothing") || name.contains("cmf") { device.performSDPQuery(nil) }
            return nil
        }
        var id: BluetoothRFCOMMChannelID = 0
        return record.getRFCOMMChannelID(&id) == kIOReturnSuccess ? id : nil
    }

    private func publish() { onUpdate?(Array(results.values)) }

    // MARK: - IOBluetoothRFCOMMChannelDelegate (llegan en el hilo principal)

    nonisolated func rfcommChannelOpenComplete(_ rfcommChannel: IOBluetoothRFCOMMChannel!, status error: IOReturn) {
        MainActor.assumeIsolated {
            guard let session = current, session.channel === rfcommChannel else { return }
            guard error == kIOReturnSuccess else {
                log.error("RFCOMM no se abrió: \(error)")
                return finish(session)
            }
            var packet = NothingProtocol.packet(type: NothingProtocol.batteryGet, sequence: 1)
            if rfcommChannel.writeSync(&packet, length: UInt16(packet.count)) != kIOReturnSuccess {
                finish(session)
            }
        }
    }

    nonisolated func rfcommChannelData(_ rfcommChannel: IOBluetoothRFCOMMChannel!, data dataPointer: UnsafeMutableRawPointer!, length dataLength: Int) {
        MainActor.assumeIsolated {
            guard let session = current, session.channel === rfcommChannel else { return }
            session.buffer += UnsafeBufferPointer(start: dataPointer.assumingMemoryBound(to: UInt8.self), count: dataLength)

            while let message = NothingProtocol.extractMessage(from: &session.buffer) {
                guard NothingProtocol.batteryReplies.contains(message.type) else { continue }
                let readings = NothingProtocol.batteryReadings(from: message.payload)
                if let battery = Self.battery(for: session.device, readings: readings),
                   let address = session.device.addressString, session.device.isConnected() {
                    results[address] = battery
                    publish()
                    return finish(session)
                }
            }
        }
    }

    nonisolated func rfcommChannelClosed(_ rfcommChannel: IOBluetoothRFCOMMChannel!) {
        MainActor.assumeIsolated {
            if let session = current, session.channel === rfcommChannel { finish(session) }
        }
    }

    // MARK: - Conversión

    /// Un solo porcentaje por dispositivo: el "single" (auriculares de diadema) o el menor de izq./der. (earbuds).
    private static func battery(for device: IOBluetoothDevice, readings: [NothingProtocol.BatteryReading]) -> BluetoothBattery? {
        func reading(_ part: NothingProtocol.BatteryReading.Part) -> NothingProtocol.BatteryReading? {
            readings.first { $0.part == part }
        }
        let earbuds = [reading(.left), reading(.right)].compactMap { $0 }
        guard let percent = reading(.single)?.percent ?? earbuds.map(\.percent).min() else { return nil }

        var parts: [String] = []
        if let left = reading(.left) { parts.append(String(localized: "Izq. \(left.percent) %")) }
        if let right = reading(.right) { parts.append(String(localized: "Der. \(right.percent) %")) }
        if let box = reading(.case) { parts.append(String(localized: "Estuche \(box.percent) %")) }
        if readings.contains(where: \.isCharging) { parts.append(String(localized: "Cargando")) }

        let name = device.name ?? "Nothing"
        return BluetoothBattery(
            name: name, percent: percent,
            symbol: BluetoothBattery.symbol(name: name, minorType: nil),
            detail: parts.isEmpty ? nil : parts.joined(separator: " · ")
        )
    }
}
