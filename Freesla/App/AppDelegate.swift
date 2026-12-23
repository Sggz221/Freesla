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
        claude: ClaudeProvider(),
        codex: CodexProvider(),
        agent: AgentEventWatcher(),
        shelf: ShelfStore(),
        battery: BatteryService(),
        bluetooth: BluetoothBatteryService(),
        clipboard: ClipboardStore(),
        timer: TimerService(),
        permission: PermissionService(),
        system: SystemMonitorService(),
        keepAwake: KeepAwakeService()
    )

    // Propiedades: viven mientras viva el AppDelegate. Swift usa ARC (Automatic Reference Counting):
    // cuando las referencias fuertes llegan a 0, el objeto se libera al instante.
    private var panel: NotchPanel?
    private var observers: [NSObjectProtocol] = [] // tokens para poder desuscribirse
    /// Monitores de eventos del ratón (los tokens que devuelve `NSEvent`, para poder quitarlos).
    private var mouseMonitors: [Any] = []
    /// Comprobación pendiente para cuando venza un plazo (cierre retrasado o fin de `pinDeadline`).
    private var deadlineTimer: Timer?
    private var termSource: DispatchSourceSignal?
    private var collapseDeadline: Date?
    private var hotKey: GlobalHotKey?
    private var hotKeyConfig: [Int] = [] // [activado, tecla, modificadores]: para re-registrar solo si cambia
    private var settingsWindow: NSWindow?
    private var welcomeWindow: NSWindow?
    /// Actualizaciones automáticas (Sparkle). nil mientras se pasan los tests: no se arranca.
    private(set) var updater: AppUpdater?
    /// La isla se abrió sin el ratón (atajo o aviso de batería): no se cierra al estar el ratón fuera,
    /// solo cuando pasas el ratón por encima y lo sacas, repites el atajo o vence `pinDeadline`.
    private var pinnedOpen = false
    private var pinDeadline: Date?
    /// Pantalla en la que está la isla.
    private var currentScreen: NSScreen?
    /// La isla está escondida porque hay algo a pantalla completa en su pantalla.
    private var hiddenForFullScreen = false
    private var lastFullScreenCheck = Date.distantPast
    /// Pantalla apagada: nadie mira la isla, así que se paran los sondeos (ver `updatePolling`).
    private var screensAsleep = false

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

    /// true si la app se ha lanzado para pasar los tests (Xcode la usa de anfitrión: ver el target FreeslaTests).
    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || ProcessInfo.processInfo.environment["XCTestSessionIdentifier"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // En los tests no se arranca nada: ni el panel ni el adaptador de música (que mataría al de la Freesla
        // que tengas abierta) ni los scripts de los hooks.
        guard !Self.isRunningTests else { return }
        updater = AppUpdater()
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

        model.agent.onEvent = { [weak self] kind, name, event in
            guard let self else { return }
            model.permission.resolvedElsewhere(by: name, event: event)
            guard name == "Stop" else { return }
            model.provider(kind).refreshUsage(force: false)
        }
        model.nowPlaying.start()
        model.claude.start()
        model.codex.start()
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
        model.permission.onRequest = { [weak self] _ in self?.openForPermission() }
        model.permission.start()
        AgentHookInstaller.writeScripts(waitSeconds: UserDefaults.standard.value(Setting.permissionWaitSeconds))
        registerHotKey()
        updatePolling()
        observeKeepAwake()
        // Cambios en la ventana de ajustes (p. ej. otro atajo): UserDefaults avisa con esta notificación.
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.registerHotKey()
                self?.updatePolling()
                self?.updateKeepAwake()
            }
        })

        // Salta cuando OTRA app pasa a ser la activa (clic en otra app, ⌘Tab...):
        // la isla se va a la pantalla donde está el ratón.
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.place(on: NSScreen.underMouse)
                self?.recheckFullScreenAfterTransition()
            }
        })
        // Cambio de Space: entrar o salir de una app a pantalla completa (botón verde, vídeo de YouTube...).
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateFullScreenVisibility()
                self?.recheckFullScreenAfterTransition()
            }
        })
        // La pantalla se apaga o se enciende.
        for (name, asleep) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.screensAsleep = asleep
                    self?.updatePolling()
                }
            })
        }
        // Monitor conectado/desconectado o cambio de resolución.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.place(on: NSScreen.underMouse ?? NSScreen.screens.first) }
        })

        startMouseMonitoring()
        observeIslandState()

        // SIGTERM (pkill, botón Stop de Xcode) mataría la app sin pasar por applicationWillTerminate.
        // Lo convertimos en un cierre ordenado para parar también el adaptador de música.
        showWelcomeIfNeeded()

        signal(SIGTERM, SIG_IGN)
        let termSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        termSource.setEventHandler { NSApp.terminate(nil) }
        termSource.resume()
        self.termSource = termSource
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard !Self.isRunningTests else { return } // borraría el PID del adaptador de tu Freesla
        model.nowPlaying.stop()
        if Uninstaller.isUninstalling { Uninstaller.removePreferences() }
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

    /// Pone en marcha o para todo lo que se lee cada cierto tiempo, según los ajustes y si la pantalla está encendida.
    /// Se puede llamar las veces que haga falta: lo que ya está como debe no cambia.
    private func updatePolling() {
        let defaults = UserDefaults.standard
        model.clipboard.update(enabled: defaults.value(Setting.showClipboard), paused: screensAsleep)
        if defaults.value(Setting.showBluetoothBattery) && !screensAsleep { model.bluetooth.start() } else { model.bluetooth.stop() }
        model.claude.setPaused(screensAsleep)
        model.codex.setPaused(screensAsleep)
        updateSystemMonitor()
    }

    /// Le cuenta a `KeepAwakeService` si hay agentes trabajando y cómo va la batería.
    private func updateKeepAwake() {
        let withAgents = UserDefaults.standard.value(Setting.keepAwakeWithAgents)
        model.keepAwake.update(agentsUntil: withAgents ? model.agent.workingUntil : nil, batteryLow: model.battery.isLow)
    }

    /// Repite `updateKeepAwake` cada vez que cambian las sesiones o la batería (mismo patrón que `observeIslandState`).
    private func observeKeepAwake() {
        withObservationTracking {
            _ = model.agent.sessions
            _ = model.battery.isLow
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeKeepAwake() }
        }
        updateKeepAwake()
    }

    /// El monitor del sistema muestrea siempre que esté activado en ajustes, para que las gráficas
    /// ya tengan historial al abrir la isla: cada 5 s con la isla cerrada y cada segundo abierta
    /// (eso lo cambia `IslandModel.expand/collapse`).
    private func updateSystemMonitor() {
        let enabled = UserDefaults.standard.value(Setting.showSystem) && !screensAsleep
        if enabled && !model.system.isRunning {
            model.system.setLive(model.isExpanded) // por si se activa con la isla ya abierta
            model.system.start()
        }
        if !enabled && model.system.isRunning { model.system.stop() }
    }

    /// Abre la isla sola (batería baja, temporizador terminado) y la deja abierta unos segundos.
    private func openForAlert() {
        guard !hiddenForFullScreen else { return } // en pantalla completa solo interrumpen los permisos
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
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model, updater: updater) { [weak self] in self?.showWelcome() }))
            window.title = String(localized: "Ajustes de Freesla")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false // la memoria la gestiona ARC (esta propiedad la mantiene viva)
            window.center()
            settingsWindow = window
        }
        NSApp.activate() // la app es "agent" (sin Dock): hay que activarla a mano para que la ventana pase al frente
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    /// La bienvenida sale una sola vez, en el primer arranque. Quien ya usaba Freesla antes de que existiera
    /// (tiene algún agente conectado) no la ve: ya lo tiene configurado.
    private func showWelcomeIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.value(Setting.welcomeShown) else { return }
        if AgentHookInstaller.all.contains(where: \.isConnected) {
            defaults.set(true, forKey: Setting.welcomeShown.name)
            return
        }
        showWelcome()
    }

    /// Abre la bienvenida (también desde Ajustes → "Ver la bienvenida").
    func showWelcome() {
        // Se marca al mostrarla: si la cierras sin pulsar "Empezar", tampoco vuelve a salir.
        UserDefaults.standard.set(true, forKey: Setting.welcomeShown.name)
        if welcomeWindow == nil {
            let view = WelcomeView(model: model) { [weak self] in self?.welcomeWindow?.close() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = String(localized: "Bienvenido a Freesla")
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            welcomeWindow = window
        }
        NSApp.activate() // app sin Dock: hay que activarla para que la ventana pase al frente
        welcomeWindow?.makeKeyAndOrderFront(nil)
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
        trackMouse() // programa el cierre para cuando venza `pinDeadline`
    }

    private func place(on screen: NSScreen?) {
        guard let screen, let panel else { return }
        currentScreen = screen
        model.notchSize = screen.notchSize
        model.hasNotch = screen.hasNotch
        panel.move(to: screen)
        updateFullScreenVisibility()
        trackMouse()
    }

    // MARK: - Pantalla completa

    /// Esconde la isla si hay algo a pantalla completa en su pantalla (vídeo, presentación, juego...).
    /// Sigue viéndose mientras esté abierta: así aparece si llega un permiso de un agente (se abre sola)
    /// o si la abres con el atajo, y se vuelve a esconder al cerrarse.
    private func updateFullScreenVisibility() {
        guard let panel, let screen = currentScreen else { return }
        lastFullScreenCheck = .now
        let hide = !model.isExpanded && FullScreenDetector.isFullScreen(on: screen)
        guard hide != hiddenForFullScreen else { return }
        hiddenForFullScreen = hide
        if hide {
            panel.orderOut(nil) // fuera de pantalla: ni se dibuja ni recibe clics
        } else {
            panel.orderFrontRegardless()
            trackMouse()
        }
    }

    /// Las transiciones de pantalla completa (y de Space) tardan casi un segundo en terminar: hasta entonces
    /// la lista de ventanas aún no refleja el resultado. Se vuelve a mirar al acabar.
    private func recheckFullScreenAfterTransition() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(0.9))
            self?.updateFullScreenVisibility()
        }
    }

    /// Hay casos sin aviso del sistema (una presentación que empieza o acaba sin cambiar de Space o de app):
    /// los cubre el ratón. Al moverlo se vuelve a mirar, como mucho una vez por segundo.
    private func updateFullScreenVisibilityIfStale() {
        guard Date.now.timeIntervalSince(lastFullScreenCheck) >= 1 else { return }
        updateFullScreenVisibility()
    }

    // MARK: - Ratón

    /// Antes se miraba la posición del ratón 30 veces por segundo, siempre. Ahora solo se mira cuando
    /// el sistema avisa de que el ratón se ha movido (o ha cambiado algo de la isla), así que en reposo
    /// la app no hace nada.
    /// - Monitor **global**: eventos que van a otras apps (incluido arrastrar un archivo desde Finder).
    ///   Para eventos de ratón no hace falta ningún permiso (para el teclado sí).
    /// - Monitor **local**: eventos que llegan a nuestra propia app (el ratón sobre la isla), que el global
    ///   no recibe. Tiene que devolver el evento para que siga su camino hasta SwiftUI.
    private func startMouseMonitoring() {
        // Sin esto, el panel (que nunca es ventana activa) no recibe `mouseMoved` y el monitor local no se entera.
        panel?.acceptsMouseMovedEvents = true
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
                                             .leftMouseDown, .leftMouseUp]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: events, handler: { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateFullScreenVisibilityIfStale()
                self?.trackMouse()
            }
        }) {
            mouseMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.trackMouse() }
            return event
        }) {
            mouseMonitors.append(local)
        }
    }

    /// La isla puede cambiar de tamaño sin que se mueva el ratón (se expande con el atajo, se contrae,
    /// aparece una oreja, llega un permiso, se pone el candado...). Entonces hay que volver a mirar
    /// si el ratón queda dentro o fuera.
    /// `withObservationTracking` apunta qué propiedades `@Observable` se leen dentro del primer bloque
    /// y llama a `onChange` una sola vez, *antes* del cambio: por eso se comprueba en la siguiente vuelta
    /// del bucle principal (`Task`) y se vuelve a suscribir.
    private func observeIslandState() {
        withObservationTracking {
            _ = model.currentSize
            _ = model.shoulder
            _ = model.isLocked
            _ = model.isDropTargeted
            _ = model.permission.current
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.updateFullScreenVisibility() // p. ej. se cierra la isla con un vídeo a pantalla completa
                self?.trackMouse()
                self?.observeIslandState()
            }
        }
    }

    /// Vuelve a comprobar el ratón en `date` (un solo temporizador; programar otro anula el anterior).
    private func scheduleCheck(at date: Date) {
        deadlineTimer?.invalidate()
        let timer = Timer(fire: date, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.trackMouse() }
        }
        RunLoop.main.add(timer, forMode: .common) // `.common`: también durante menús y arrastres
        deadlineTimer = timer
    }

    /// Rectángulo de la isla en coordenadas de pantalla (Y hacia arriba), centrado arriba del panel.
    private func islandRect(in panelFrame: NSRect) -> NSRect {
        let size = model.currentSize
        let width = size.width + 2 * model.shoulder
        return NSRect(x: panelFrame.midX - width / 2, y: panelFrame.maxY - size.height, width: width, height: size.height)
    }

    private func trackMouse() {
        guard let panel, !hiddenForFullScreen else { return }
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
        deadlineTimer?.invalidate()
        deadlineTimer = nil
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
                guard let pinDeadline else { return } // abierta hasta que se conteste o se repita el atajo
                guard now >= pinDeadline else { return scheduleCheck(at: pinDeadline) }
                pinnedOpen = false
                self.pinDeadline = nil
            }
            if let collapseDeadline {
                if now >= collapseDeadline {
                    model.collapse()
                    self.collapseDeadline = nil
                } else {
                    scheduleCheck(at: collapseDeadline)
                }
            } else {
                // Se cierra a los 0,25 s si el ratón sigue fuera; si no se mueve más, lo comprueba el temporizador.
                let deadline = now.addingTimeInterval(0.25)
                collapseDeadline = deadline
                scheduleCheck(at: deadline)
            }
        }
    }
}
