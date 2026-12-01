//
//  AppDelegate.swift
//  Freesla
//
//  Created by Samuel Gómez Gutiérrez on 02/11/2026.
//
//  Raíz de composición: crea los servicios y el panel, y decide cuándo se expande la isla.
//

import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = IslandModel(
        nowPlaying: NowPlayingService(),
        usage: ClaudeUsageService(),
        stats: ClaudeLogStats(),
        agent: AgentEventWatcher(),
        shelf: ShelfStore(),
        battery: BatteryService(),
        bluetooth: BluetoothBatteryService(),
        clipboard: ClipboardStore(),
        timer: TimerService(),
        permission: PermissionService(),
        system: SystemMonitorService()
    )

    // Propiedades: viven mientras viva el AppDelegate. Swift usa ARC (Automatic Reference Counting):
    // cuando las referencias fuertes llegan a 0, el objeto se libera al instante.
    private var panel: NotchPanel?
    private var observers: [NSObjectProtocol] = [] // tokens para poder desuscribirse
    private var mouseTimer: Timer?
    private var termSource: DispatchSourceSignal?
    private var collapseDeadline: Date?
    private var hotKey: GlobalHotKey?
    private var hotKeyConfig: [Int] = [] // [activado, tecla, modificadores]: para re-registrar solo si cambia
    private var settingsWindow: NSWindow?
    /// La isla se abrió sin el ratón (atajo o aviso de batería): no se cierra al estar el ratón fuera,
    /// solo cuando pasas el ratón por encima y lo sacas, repites el atajo o vence `pinDeadline`.
    private var pinnedOpen = false
    private var pinDeadline: Date?

    /// SMAppService no dice a qué ruta apunta el registro, así que guardamos la ruta con la que
    /// nos registramos. Si la app ahora corre desde otra (p. ej. se movió a /Applications) y el
    /// inicio de sesión estaba activo, se vuelve a registrar para que no apunte a una ruta muerta.
    /// Los builds de Xcode (DerivedData) se ignoran para no registrar una ruta temporal.
    private func refreshLoginItemRegistration() {
        let path = Bundle.main.bundleURL.path
        guard !path.contains("/DerivedData/"), !path.hasPrefix("/private/") else { return }
        let key = "loginItemRegisteredPath"
        guard SMAppService.mainApp.status == .enabled,
              UserDefaults.standard.string(forKey: key) != path else { return }
        try? SMAppService.mainApp.unregister()
        do {
            try SMAppService.mainApp.register()
            UserDefaults.standard.set(path, forKey: key)
        } catch {
            NSLog("Freesla: no se pudo re-registrar el inicio de sesión: \(error)")
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        refreshLoginItemRegistration()
        let panel = NotchPanel()
        let hostingView = FirstMouseHostingView(rootView: IslandView().environment(model))
        hostingView.sizingOptions = [] // que SwiftUI no intente redimensionar el panel
        panel.contentView = hostingView
        // Un clic sobre la isla contraída la expande (el hover ya no lo hace).
        panel.onLeftMouseDown = { [weak self] in
            guard let self, !model.isExpanded else { return }
            model.expand()
        }
        self.panel = panel
        place(on: NSScreen.main ?? NSScreen.screens.first)
        panel.orderFrontRegardless() // mostrar sin activar la app ni robar el foco

        model.agent.onEvent = { [weak self] name, event in
            guard let self else { return }
            model.permission.resolvedElsewhere(by: name, event: event)
            guard name == "Stop" else { return }
            model.usage.refresh()
            model.stats.refresh()
        }
        model.nowPlaying.start()
        model.usage.start()
        model.stats.start()
        model.agent.start()
        model.battery.onLow = { [weak self] _ in self?.openForAlert() }
        model.battery.start()
        model.bluetooth.onLow = { [weak self] _ in self?.openForAlert() }
        model.timer.onFinish = { [weak self] _ in
            guard let self else { return }
            model.category = .tools
            openForAlert()
            if UserDefaults.standard.value(Setting.timerSound) { NSSound(named: "Glass")?.play() }
        }
        model.bluetooth.start()
        model.clipboard.start()
        model.permission.onRequest = { [weak self] _ in self?.openForPermission() }
        model.permission.start()
        ClaudeHookInstaller.writeScript(waitSeconds: UserDefaults.standard.value(Setting.permissionWaitSeconds))
        registerHotKey()
        updateSystemMonitor()
        // Cambios en la ventana de ajustes (p. ej. otro atajo): UserDefaults avisa con esta notificación.
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.registerHotKey()
                self?.updateSystemMonitor()
            }
        })

        // Salta cuando OTRA app pasa a ser la activa (clic en otra app, ⌘Tab...):
        // la isla se va a la pantalla donde está el ratón.
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.place(on: NSScreen.underMouse) }
        })
        // Monitor conectado/desconectado o cambio de resolución.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.place(on: NSScreen.underMouse ?? NSScreen.screens.first) }
        })

        // Comprobamos la posición del ratón 30 veces por segundo. Es más fiable que los eventos
        // de hover de SwiftUI en una ventana que nunca está activa, y funciona también mientras
        // arrastras un archivo desde Finder. `.common` hace que siga corriendo durante menús y arrastres.
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackMouse() }
        }
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer

        // SIGTERM (pkill, botón Stop de Xcode) mataría la app sin pasar por applicationWillTerminate.
        // Lo convertimos en un cierre ordenado para parar también el adaptador de música.
        signal(SIGTERM, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler { NSApp.terminate(nil) }
        termSource.resume()
        self.termSource = termSource
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.nowPlaying.stop()
    }

    /// Registra el atajo según los ajustes. No hace nada si la configuración no ha cambiado.
    private func registerHotKey() {
        let defaults = UserDefaults.standard
        let config = [defaults.value(Setting.hotKeyEnabled) ? 1 : 0, defaults.value(Setting.hotKeyCode), defaults.value(Setting.hotKeyModifiers)]
        guard config != hotKeyConfig else { return }
        hotKeyConfig = config

        hotKey = nil // al liberarlo se desregistra el anterior
        guard config[0] == 1 else {
            defaults.set(false, forKey: Setting.hotKeyConflict.name)
            return
        }
        hotKey = GlobalHotKey(keyCode: config[1], modifiers: config[2]) { [weak self] in self?.toggleIsland() }
        defaults.set(hotKey == nil, forKey: Setting.hotKeyConflict.name) // nil = macOS lo rechazó
    }

    /// El monitor del sistema muestrea siempre que esté activado en ajustes, para que las gráficas
    /// ya tengan historial al abrir la isla: cada 5 s con la isla cerrada y cada segundo abierta
    /// (eso lo cambia `IslandModel.expand/collapse`).
    private func updateSystemMonitor() {
        let enabled = UserDefaults.standard.value(Setting.showSystem)
        if enabled && !model.system.isRunning {
            model.system.setLive(model.isExpanded) // por si se activa con la isla ya abierta
            model.system.start()
        }
        if !enabled && model.system.isRunning { model.system.stop() }
    }

    /// Abre la isla sola (batería baja, temporizador terminado) y la deja abierta unos segundos.
    private func openForAlert() {
        model.expand()
        pin(for: TimeInterval(UserDefaults.standard.value(Setting.autoOpenSeconds)))
    }

    /// Llega un permiso de Claude Code: abre la isla y la deja abierta hasta que se conteste.
    private func openForPermission() {
        model.expand()
        pin(for: nil)
        if UserDefaults.standard.value(Setting.permissionSound) { NSSound(named: "Ping")?.play() }
    }

    func showSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
            window.title = "Ajustes de Freesla"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false // la memoria la gestiona ARC (esta propiedad la mantiene viva)
            window.center()
            settingsWindow = window
        }
        NSApp.activate() // la app es "agent" (sin Dock): hay que activarla a mano para que la ventana pase al frente
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// Expande la isla (y la deja abierta) o la contrae. Lo usan el atajo global y el menú de la barra.
    func toggleIsland() {
        if model.isExpanded {
            model.collapse()
            pinnedOpen = false
            pinDeadline = nil
        } else {
            model.expand()
            pin(for: nil)
        }
    }

    private func pin(for seconds: TimeInterval?) {
        pinnedOpen = true
        pinDeadline = seconds.map { Date.now.addingTimeInterval($0) }
        collapseDeadline = nil
    }

    private func place(on screen: NSScreen?) {
        guard let screen, let panel else { return }
        model.notchSize = screen.notchSize
        model.hasNotch = screen.hasNotch
        panel.move(to: screen)
    }

    /// Rectángulo de la isla en coordenadas de pantalla (Y hacia arriba), centrado arriba del panel.
    private func islandRect(in panelFrame: NSRect) -> NSRect {
        let size = model.currentSize
        let width = size.width + 2 * model.shoulder
        return NSRect(x: panelFrame.midX - width / 2, y: panelFrame.maxY - size.height, width: width, height: size.height)
    }

    private func trackMouse() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        var rect = islandRect(in: panel.frame)
        rect.size.height += 2 // incluye el borde superior de la pantalla (contains() lo excluye)
        if model.isExpanded {
            rect = rect.insetBy(dx: -8, dy: -8) // pequeño margen para que no se cierre al rozar el borde
        }
        let inside = rect.contains(mouse)

        // Fuera de la isla el panel es "atravesable": los clics llegan a lo que haya debajo.
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        let now = Date.now
        if inside {
            collapseDeadline = nil
            pinnedOpen = false // el ratón ya manda: al salir se cerrará como siempre
            pinDeadline = nil
            // La isla ya no se expande con el hover: solo con clic (ver IslandView) o al soltar archivos.
        } else {
            // Mientras haya un permiso sin contestar, la isla no se cierra sola.
            // Con el candado puesto, tampoco.
            guard model.isExpanded, !model.isDropTargeted, !model.isLocked, model.permission.current == nil else { return }
            if pinnedOpen {
                guard let pinDeadline, now >= pinDeadline else { return }
                pinnedOpen = false
                self.pinDeadline = nil
            }
            if let collapseDeadline {
                if now >= collapseDeadline {
                    model.collapse()
                    self.collapseDeadline = nil
                }
            } else {
                collapseDeadline = now.addingTimeInterval(0.25)
            }
        }
    }
}
