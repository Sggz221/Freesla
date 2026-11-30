//
//  AirDropSender.swift
//  Freesla
//
//  Envío por AirDrop. macOS no deja elegir el destinatario por código: `NSSharingService` abre el selector
//  de AirDrop del sistema con los archivos ya cargados y es el usuario quien elige el dispositivo.
//

import AppKit

enum AirDropSender {
    /// Abre el selector de AirDrop con `urls`. Devuelve false si no hay nada que enviar o AirDrop no está disponible
    /// (Wi-Fi o Bluetooth apagados, por ejemplo).
    @discardableResult
    static func send(_ urls: [URL]) -> Bool {
        let files = urls.filter { $0.isFileURL && FileManager.default.fileExists(atPath: $0.path) }
        guard !files.isEmpty,
              let service = NSSharingService(named: .sendViaAirDrop),
              service.canPerform(withItems: files) else {
            NSSound.beep()
            return false
        }
        // La app es "agent" (sin Dock) y la isla nunca es la ventana activa: sin activarla, el selector podría quedar detrás.
        NSApp.activate()
        service.perform(withItems: files)
        return true
    }
}
