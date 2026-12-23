//
//  BluetoothConnectionObserver.swift
//  Freesla
//
//  Avisa cuando se conecta o desconecta un dispositivo Bluetooth clásico (auriculares, mandos...), para no
//  esperar a la siguiente lectura. IOBluetooth usa el patrón antiguo de Objective-C: un objeto y un "selector"
//  (el nombre del método a llamar), de ahí `NSObject` y `@objc`.
//

import Foundation
import IOBluetooth

final class BluetoothConnectionObserver: NSObject {
    var onChange: (() -> Void)?

    private var connectToken: IOBluetoothUserNotification?
    /// El aviso de desconexión se pide dispositivo a dispositivo (clave: dirección Bluetooth).
    private var disconnectTokens: [String: IOBluetoothUserNotification] = [:]

    func start() {
        guard connectToken == nil else { return }
        connectToken = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(connected(_:device:)))
        // Los que ya estaban conectados antes de abrir Freesla.
        for device in (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? [] where device.isConnected() {
            watch(device)
        }
    }

    private func watch(_ device: IOBluetoothDevice) {
        guard let address = device.addressString else { return }
        disconnectTokens[address]?.unregister()
        disconnectTokens[address] = device.register(forDisconnectNotification: self, selector: #selector(disconnected(_:device:)))
    }

    @objc private func connected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        watch(device)
        onChange?()
    }

    @objc private func disconnected(_ notification: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        notification.unregister()
        if let address = device.addressString { disconnectTokens[address] = nil }
        onChange?()
    }
}
