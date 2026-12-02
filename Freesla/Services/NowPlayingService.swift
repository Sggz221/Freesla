//
//  NowPlayingService.swift
//  Freesla
//
//  Lee lo que se está reproduciendo (TIDAL o cualquier app que publique "Now Playing")
//  y permite controlarlo. Desde macOS 15.4 Apple solo deja usar MediaRemote a procesos
//  con un entitlement especial; mediaremote-adapter lo esquiva ejecutándose dentro de
//  /usr/bin/perl, que sí lo tiene. Lanzamos `perl adapter.pl framework stream` y leemos
//  una línea JSON por cada cambio.
//

import AppKit

nonisolated struct NowPlayingInfo: Equatable {
    var title: String
    var artist: String?
    var album: String?
    var isPlaying: Bool
    var duration: TimeInterval?
    var elapsed: TimeInterval?
    /// Momento en el que `elapsed` era cierto (para calcular el progreso sin preguntar cada segundo).
    var timestamp: Date?
    var playbackRate: Double
    var bundleIdentifier: String
    var artwork: NSImage?

    /// Posición estimada de la canción en `date`.
    func elapsed(at date: Date) -> TimeInterval? {
        guard let elapsed else { return nil }
        var value = elapsed
        if isPlaying, let timestamp {
            value += date.timeIntervalSince(timestamp) * playbackRate
        }
        if let duration { value = min(value, duration) }
        return max(0, value)
    }

    /// Nombre de la app que reproduce ("TIDAL", "Música"...).
    var playerName: String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundleIdentifier
    }
}

/// `@Observable`: cuando cambia una propiedad, SwiftUI vuelve a pintar las vistas que la leen
/// (similar a INotifyPropertyChanged, pero sin escribir los eventos a mano).
@Observable
final class NowPlayingService {
    private(set) var info: NowPlayingInfo?
    /// false si el adaptador no se pudo preparar o lanzar, o si se cae una y otra vez al arrancar.
    private(set) var isAvailable = true
    /// Por qué no está disponible, para mostrarlo en la categoría Música.
    private(set) var unavailableReason: String?

    // `@ObservationIgnored`: estado interno que no debe provocar repintados.
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var frameworkURL: URL?
    @ObservationIgnored private var state: [String: Any] = [:]
    @ObservationIgnored private var artwork: NSImage?
    @ObservationIgnored private var stopped = false
    /// Cuándo se lanzó el adaptador actual y si ya ha mandado algún dato válido.
    @ObservationIgnored private var launchedAt: Date?
    @ObservationIgnored private var receivedData = false
    /// Decide si relanzar el adaptador cuando muere, y cuándo.
    @ObservationIgnored private var restartPolicy = AdapterRestartPolicy()
    /// Últimas líneas de error del adaptador (para el log; ver `processEnded`).
    @ObservationIgnored private var errorOutput = ErrorTail()

    private static let perl = URL(fileURLWithPath: "/usr/bin/perl")
    private var scriptURL: URL? { Bundle.main.url(forResource: "mediaremote-adapter", withExtension: "pl") }

    // MARK: - Ciclo de vida

    func start() {
        stopped = false
        isAvailable = true
        unavailableReason = nil
        restartPolicy = AdapterRestartPolicy()
        guard let script = scriptURL, let framework = Self.installFramework() else {
            markUnavailable(String(localized: "No se pudo preparar el adaptador de música"))
            return
        }
        frameworkURL = framework
        Self.killOrphan()
        launch(script: script, framework: framework)
    }

    func stop() {
        stopped = true
        process?.terminate()
        process = nil
        try? FileManager.default.removeItem(at: Self.pidFile)
    }

    /// Vuelve a intentarlo desde cero (botón "Reintentar" de la categoría Música).
    func retry() {
        stop()
        start()
    }

    private func markUnavailable(_ reason: String) {
        isAvailable = false
        unavailableReason = reason
        info = nil
    }

    /// PID del adaptador en marcha. Si Freesla se cae, el proceso perl seguiría vivo;
    /// al volver a arrancar lo buscamos aquí y lo cerramos.
    private static let pidFile = URL.applicationSupportDirectory.appending(path: "Freesla/adapter.pid")

    private static func killOrphan() {
        guard let text = try? String(contentsOf: pidFile, encoding: .utf8),
              let pid = pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        // Solo si ese PID sigue siendo nuestro adaptador (los PID se reutilizan).
        let ps = Process()
        ps.executableURL = URL(fileURLWithPath: "/bin/ps")
        ps.arguments = ["-o", "command=", "-p", String(pid)]
        let pipe = Pipe()
        ps.standardOutput = pipe
        guard (try? ps.run()) != nil else { return }
        let command = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        ps.waitUntilExit()
        if command.contains("mediaremote-adapter.pl") { kill(pid, SIGTERM) }
        try? FileManager.default.removeItem(at: pidFile)
    }

    // MARK: - Controles (IDs de comando de MediaRemote: 2 = play/pausa, 4 = siguiente, 5 = anterior)

    func togglePlayPause() {
        info?.isPlaying.toggle() // respuesta inmediata en la UI; el adaptador confirmará después
        if let current = info { info?.elapsed = current.elapsed(at: .now); info?.timestamp = .now }
        run(["send", "2"])
    }

    func nextTrack() { run(["send", "4"]) }
    func previousTrack() { run(["send", "5"]) }

    /// Reinicia la canción actual (vuelve al segundo 0).
    func restartTrack() { seek(to: 0) }

    /// Avanza (o retrocede, con un valor negativo) `seconds` segundos dentro de la canción.
    func skip(by seconds: TimeInterval) {
        guard let position = info?.elapsed(at: .now) else { return }
        seek(to: position + seconds)
    }

    /// Salta a una posición de la canción, en segundos.
    func seek(to seconds: TimeInterval) {
        guard info != nil else { return }
        var target = max(0, seconds)
        if let duration = info?.duration { target = min(target, max(duration - 1, 0)) }
        // Respuesta inmediata en la UI; el adaptador confirmará la posición real después.
        info?.elapsed = target
        info?.timestamp = .now
        // La posición va en microsegundos. OJO: "0" lo ignora el reproductor (TIDAL no se mueve),
        // así que el mínimo es 1 µs, que a efectos prácticos es el principio de la canción.
        run(["seek", String(max(1, Int(target * 1_000_000)))])
    }

    // MARK: - Proceso del adaptador

    private func launch(script: URL, framework: URL) {
        let process = Process()
        process.executableURL = Self.perl
        process.arguments = [
            script.path, framework.path, "stream", "--micros", "--debounce=50",
            // TIDAL publica a veces metadatos mezclados de dos canciones; el adaptador lo corrige con esto.
            "--experimental-peculiar-debounce:com.tidal.desktop=1000",
        ]
        let pipe = Pipe()
        process.standardOutput = pipe
        // Los errores se guardan (solo las últimas líneas) para dejar constancia en el log si el adaptador muere.
        let errorPipe = Pipe()
        process.standardError = errorPipe
        let errorOutput = ErrorTail()
        self.errorOutput = errorOutput
        errorPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            errorOutput.append(data)
        }

        // La salida llega a trozos en un hilo de fondo. Partimos en líneas allí y mandamos
        // cada línea completa al hilo principal (DispatchQueue.main mantiene el orden).
        let splitter = LineSplitter()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            for line in splitter.append(data) {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.handle(line: line) } }
            }
        }
        // `ObjectIdentifier` identifica este proceso: si ya se ha lanzado otro (p. ej. al reintentar),
        // el aviso del viejo se ignora.
        let id = ObjectIdentifier(process)
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.processEnded(id) } }
        }

        do {
            try process.run()
            self.process = process
            launchedAt = .now
            receivedData = false
            try? String(process.processIdentifier).write(to: Self.pidFile, atomically: true, encoding: .utf8)
        } catch {
            markUnavailable(String(localized: "No se pudo lanzar el adaptador de música (/usr/bin/perl)"))
        }
    }

    /// Si el adaptador muere, lo relanzamos con espera creciente (1 s, 2 s, 4 s... hasta 60 s).
    /// Si muere una y otra vez nada más arrancar, se da por roto y se deja de intentar.
    private func processEnded(_ id: ObjectIdentifier) {
        guard let process, ObjectIdentifier(process) == id else { return }
        self.process = nil
        guard !stopped else { return }
        // Lo que estuviera sonando ya no es fiable: mejor "no suena nada" que una canción congelada.
        info = nil
        state = [:]

        let uptime = Date.now.timeIntervalSince(launchedAt ?? .distantPast)
        let decision = restartPolicy.processEnded(receivedData: receivedData, uptime: uptime)
        let lastError = errorOutput.text
        NSLog("Freesla: el adaptador de música terminó tras \(Int(uptime)) s\(lastError.isEmpty ? "" : ": \(lastError)")")

        let delay: TimeInterval
        switch decision {
        case .giveUp:
            markUnavailable(String(localized: "El adaptador de música deja de funcionar al arrancar. Puede que una actualización de macOS lo haya roto."))
            return
        case .restart(let after):
            delay = after
        }
        guard let script = scriptURL, let framework = frameworkURL else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.stopped, self.process == nil else { return }
                self.launch(script: script, framework: framework)
            }
        }
    }

    private func handle(line: Data) {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let payload = object["payload"] as? [String: Any] else { return }
        if !receivedData { restartPolicy.receivedData() }
        receivedData = true

        // Con `diff = true` solo llegan los campos que cambian (y NSNull = campo eliminado).
        if object["diff"] as? Bool == true {
            for (key, value) in payload {
                if value is NSNull { state.removeValue(forKey: key) } else { state[key] = value }
            }
        } else {
            state = payload
        }
        // Solo decodificamos la carátula cuando llega una nueva (son cientos de KB en base64).
        if object["diff"] as? Bool != true || payload.keys.contains("artworkData") {
            artwork = (state["artworkData"] as? String)
                .flatMap { Data(base64Encoded: $0) }
                .flatMap { NSImage(data: $0) }
        }
        info = Self.makeInfo(from: state, artwork: artwork)
    }

    private static func makeInfo(from state: [String: Any], artwork: NSImage?) -> NowPlayingInfo? {
        guard let title = state["title"] as? String, !title.isEmpty,
              let bundle = state["bundleIdentifier"] as? String else { return nil }
        func seconds(_ key: String) -> TimeInterval? { (state[key] as? NSNumber).map { $0.doubleValue / 1_000_000 } }
        let isPlaying = state["playing"] as? Bool ?? false
        return NowPlayingInfo(
            title: title,
            artist: state["artist"] as? String,
            album: state["album"] as? String,
            isPlaying: isPlaying,
            duration: seconds("durationMicros"),
            elapsed: seconds("elapsedTimeMicros"),
            timestamp: seconds("timestampEpochMicros").map { Date(timeIntervalSince1970: $0) },
            playbackRate: (state["playbackRate"] as? NSNumber)?.doubleValue ?? (isPlaying ? 1 : 0),
            bundleIdentifier: bundle,
            artwork: artwork
        )
    }

    /// Ejecuta un comando puntual del adaptador (send/seek) en un proceso aparte.
    private func run(_ arguments: [String]) {
        guard let script = scriptURL, let framework = frameworkURL else { return }
        let process = Process()
        process.executableURL = Self.perl
        process.arguments = [script.path, framework.path] + arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }

    /// El framework viaja comprimido dentro de la app (si no, Xcode lo enlazaría con Freesla).
    /// Lo descomprimimos en ~/Library/Application Support/Freesla la primera vez o si cambia.
    private static func installFramework() -> URL? {
        guard let zip = Bundle.main.url(forResource: "MediaRemoteAdapter.framework", withExtension: "zip") else { return nil }
        let fileManager = FileManager.default
        let support = URL.applicationSupportDirectory.appending(path: "Freesla", directoryHint: .isDirectory)
        let framework = support.appending(path: "MediaRemoteAdapter.framework", directoryHint: .isDirectory)
        let stampURL = support.appending(path: "MediaRemoteAdapter.stamp")

        let attributes = try? fileManager.attributesOfItem(atPath: zip.path)
        let size = (attributes?[.size] as? NSNumber)?.intValue ?? 0
        let modified = (attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let stamp = "\(size)-\(modified)"

        if fileManager.fileExists(atPath: framework.appending(path: "MediaRemoteAdapter").path),
           (try? String(contentsOf: stampURL, encoding: .utf8)) == stamp {
            return framework
        }

        try? fileManager.removeItem(at: framework)
        try? fileManager.createDirectory(at: support, withIntermediateDirectories: true)
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-x", "-k", zip.path, support.path]
        do {
            try ditto.run()
            ditto.waitUntilExit()
        } catch {
            return nil
        }
        guard ditto.terminationStatus == 0 else { return nil }
        try? stamp.write(to: stampURL, atomically: true, encoding: .utf8)
        return framework
    }
}

/// Qué hacer cuando muere el adaptador de música. Es un `struct` sin dependencias para poder probarlo sin procesos.
/// - Se relanza con espera creciente: 1 s, 2 s, 4 s... hasta 60 s. Cuando vuelve a mandar datos, la espera vuelve a 1 s.
/// - Si muere `maxEarlyFailures` veces seguidas nada más arrancar (antes de `earlyFailureWindow` y sin mandar nada),
///   se da por roto: lo normal es que una actualización de macOS haya cerrado la API privada, y relanzarlo
///   solo gastaría recursos.
nonisolated struct AdapterRestartPolicy {
    enum Decision: Equatable {
        case restart(after: TimeInterval)
        case giveUp
    }

    static let maxEarlyFailures = 5
    static let earlyFailureWindow: TimeInterval = 10
    static let maxDelay: TimeInterval = 60

    private(set) var earlyFailures = 0
    private var nextDelay: TimeInterval = 1

    /// El adaptador ha mandado su primer dato válido: funciona, así que se olvidan los fallos.
    mutating func receivedData() {
        earlyFailures = 0
        nextDelay = 1
    }

    mutating func processEnded(receivedData: Bool, uptime: TimeInterval) -> Decision {
        let diedEarly = !receivedData && uptime < Self.earlyFailureWindow
        earlyFailures = diedEarly ? earlyFailures + 1 : 0
        if earlyFailures >= Self.maxEarlyFailures { return .giveUp }
        let delay = nextDelay
        nextDelay = min(nextDelay * 2, Self.maxDelay)
        return .restart(after: delay)
    }
}

/// Guarda solo el final de la salida de errores del adaptador (como mucho 500 caracteres).
/// Se escribe desde el hilo del readabilityHandler y se lee en el principal al morir el proceso: el `NSLock`
/// evita que las dos cosas pasen a la vez (por eso puede ser `@unchecked Sendable`).
nonisolated final class ErrorTail: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()
    private static let limit = 500

    func append(_ chunk: Data) {
        lock.withLock {
            data.append(chunk)
            if data.count > Self.limit { data = data.suffix(Self.limit) }
        }
    }

    var text: String {
        lock.withLock { String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
    }
}

/// Acumula bytes y devuelve las líneas completas. Solo se usa desde el hilo del readabilityHandler,
/// que AppKit llama de uno en uno; por eso `@unchecked Sendable` es seguro aquí.
nonisolated final class LineSplitter: @unchecked Sendable {
    private var buffer = Data()

    func append(_ data: Data) -> [Data] {
        buffer.append(data)
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let line = buffer[buffer.startIndex..<newline]
            if !line.isEmpty { lines.append(Data(line)) }
            buffer.removeSubrange(buffer.startIndex...newline)
        }
        return lines
    }
}
