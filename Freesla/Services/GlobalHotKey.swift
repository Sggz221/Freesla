//
//  GlobalHotKey.swift
//  Freesla
//
//  Atajo de teclado global (funciona aunque Freesla no sea la app activa). Usa la API Carbon
//  `RegisterEventHotKey`: es antigua pero sigue siendo la forma estándar, y a diferencia de
//  los "event monitors" no necesita permisos de Accesibilidad ni de Monitorización de entrada.
//

import Carbon.HIToolbox

final class GlobalHotKey {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private let action: () -> Void

    /// - Parameters:
    ///   - keyCode: código de tecla virtual (p. ej. `kVK_ANSI_N`).
    ///   - modifiers: máscara Carbon (`controlKey`, `optionKey`, `cmdKey`, `shiftKey`).
    init?(keyCode: Int, modifiers: Int, action: @escaping () -> Void) {
        self.action = action

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        // Igual que en BatteryService: callback de C sin capturas; `self` viaja como puntero opaco.
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            let hotKey = Unmanaged<GlobalHotKey>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { hotKey.action() }
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
        guard installed == noErr else { return nil }

        let id = EventHotKeyID(signature: OSType(0x46_52_4C_41), id: 1) // "FRLA"
        let registered = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &hotKeyRef)
        guard registered == noErr else { return nil } // normalmente: otra app ya usa esa combinación
    }

    deinit {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
