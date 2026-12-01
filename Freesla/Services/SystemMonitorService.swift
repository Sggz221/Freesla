//
//  SystemMonitorService.swift
//  Freesla
//
//  Uso del sistema en tiempo real: CPU, GPU, memoria y red. Muestrea cada segundo con la isla
//  abierta y cada 5 s con la isla cerrada (nadie mira las gráficas: basta con ir llenando el historial).
//  Guarda los últimos `window` segundos de cada métrica para dibujar las gráficas.
//
//  Todo sale de APIs del sistema sin privilegios:
//  - CPU y memoria: Mach (`host_statistics`), lo mismo que usa Monitor de Actividad.
//  - GPU: IOKit, la clave "PerformanceStatistics" del driver de la gráfica (IOAccelerator).
//  - Red: contadores de bytes de cada interfaz (`getifaddrs`).
//  CPU y red son contadores acumulados: el uso es la diferencia entre dos muestras.
//

import Foundation
import IOKit

/// Un punto de una gráfica. `date` es el eje X; `id` (número de muestra) solo lo identifica.
struct MetricSample: Identifiable {
    let id: Int
    let date: Date
    let value: Double
}

/// Datos fijos del Mac, se leen una vez.
struct SystemInfo {
    let chip: String
    let cores: Int
    let totalMemory: UInt64
    let osVersion: String

    static func current() -> SystemInfo {
        let process = ProcessInfo.processInfo
        let version = process.operatingSystemVersion
        return SystemInfo(
            chip: sysctlString("machdep.cpu.brand_string") ?? "Mac",
            cores: process.activeProcessorCount,
            totalMemory: process.physicalMemory,
            osVersion: "macOS \(version.majorVersion).\(version.minorVersion)"
        )
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
}

@Observable
final class SystemMonitorService {
    /// Segundos de historial que muestran las gráficas.
    static let window: TimeInterval = 60
    /// Intervalo de muestreo con la isla abierta (en vivo) y cerrada (en segundo plano).
    static let liveInterval: TimeInterval = 1
    static let backgroundInterval: TimeInterval = 5

    let info = SystemInfo.current()

    /// Porcentajes (0–100).
    private(set) var cpu: [MetricSample] = []
    private(set) var gpu: [MetricSample] = []
    private(set) var memory: [MetricSample] = []
    /// Bytes por segundo.
    private(set) var networkIn: [MetricSample] = []
    private(set) var networkOut: [MetricSample] = []

    private(set) var memoryUsed: UInt64 = 0
    /// false si no se encontró la GPU (no debería pasar en Apple Silicon).
    private(set) var hasGPU = true
    /// Momento de la última muestra: el eje X de las gráficas va de `lastSampleDate - window` a `lastSampleDate`.
    private(set) var lastSampleDate = Date()

    var isRunning: Bool { timer != nil }
    /// true con la isla abierta: muestreo cada segundo. Ver `setLive`.
    @ObservationIgnored private(set) var isLive = false
    @ObservationIgnored private var tick = 0

    @ObservationIgnored private var timer: Timer?
    // `mach_host_self()` crea un "port" nuevo en cada llamada; lo pedimos una vez y lo reutilizamos.
    @ObservationIgnored private let host = mach_host_self()
    @ObservationIgnored private var previousCPUTicks: (busy: UInt64, total: UInt64)?
    @ObservationIgnored private var previousNetwork: (bytesIn: UInt64, bytesOut: UInt64, date: Date)?
    @ObservationIgnored private var gpuEntry: io_registry_entry_t = 0

    func start() {
        guard timer == nil else { return }
        gpuEntry = Self.findGPU()
        hasGPU = gpuEntry != 0
        sample()
        schedule()
    }

    /// Cambia entre muestreo en vivo (isla abierta) y en segundo plano (isla cerrada).
    /// Al pasar a vivo mide al instante, para que al abrir la isla el dato esté al día.
    func setLive(_ live: Bool) {
        guard live != isLive else { return }
        isLive = live
        guard isRunning else { return } // si está parado, `start()` ya usará el modo nuevo
        if live { sample() }
        schedule()
    }

    /// (Re)crea el timer con el intervalo del modo actual. El intervalo de un `Timer` no se puede
    /// cambiar una vez creado, así que se invalida el anterior y se crea otro.
    private func schedule() {
        timer?.invalidate()
        let interval = isLive ? Self.liveInterval : Self.backgroundInterval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        // Margen para que macOS agrupe despertares con otros procesos: ahorra energía.
        timer.tolerance = interval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Para el muestreo y borra el historial (al reanudar no tendría sentido unir datos con un hueco).
    func stop() {
        timer?.invalidate()
        timer = nil
        if gpuEntry != 0 { IOObjectRelease(gpuEntry); gpuEntry = 0 }
        previousCPUTicks = nil
        previousNetwork = nil
        cpu = []; gpu = []; memory = []; networkIn = []; networkOut = []
    }

    private func sample() {
        tick += 1
        lastSampleDate = Date()
        if let value = readCPU() { append(value, to: &cpu) }
        if let value = readGPU() { append(value, to: &gpu) }
        if let used = readMemoryUsed() {
            memoryUsed = used
            append(Double(used) / Double(info.totalMemory) * 100, to: &memory)
        }
        if let (bytesIn, bytesOut) = readNetwork() {
            append(bytesIn, to: &networkIn)
            append(bytesOut, to: &networkOut)
        }
    }

    private func append(_ value: Double, to series: inout [MetricSample]) {
        series.append(MetricSample(id: tick, date: lastSampleDate, value: value))
        // Fuera lo que ya no se ve, menos el último punto anterior a la ventana: así la línea
        // llega hasta el borde izquierdo en vez de empezar a medio camino.
        let start = lastSampleDate.addingTimeInterval(-Self.window)
        if let firstVisible = series.firstIndex(where: { $0.date >= start }), firstVisible > 1 {
            series.removeFirst(firstVisible - 1)
        }
    }

    // MARK: - Lecturas

    /// % de CPU de todos los núcleos desde la muestra anterior.
    private func readCPU() -> Double? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        // La API de C espera un puntero a enteros: "reinterpretamos" la struct (como un `unsafe` cast en C#).
        let result = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }

        let ticks = load.cpu_ticks // tupla: (user, system, idle, nice)
        let busy = UInt64(ticks.0) + UInt64(ticks.1) + UInt64(ticks.3)
        let total = busy + UInt64(ticks.2)
        defer { previousCPUTicks = (busy, total) }
        guard let previous = previousCPUTicks, total > previous.total else { return nil }
        return Double(busy - previous.busy) / Double(total - previous.total) * 100
    }

    /// Memoria usada como la cuenta Monitor de Actividad: memoria de apps + "wired" + comprimida.
    private func readMemoryUsed() -> UInt64? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        var pageSize: vm_size_t = 0
        guard result == KERN_SUCCESS, host_page_size(host, &pageSize) == KERN_SUCCESS else { return nil }

        let appPages = UInt64(stats.internal_page_count) - UInt64(stats.purgeable_count)
        let pages = appPages + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        return pages * UInt64(pageSize)
    }

    /// Busca el driver de la GPU que publica estadísticas de uso.
    private static func findGPU() -> io_registry_entry_t {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return 0 }
        defer { IOObjectRelease(iterator) }
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            if statistics(of: entry)?["Device Utilization %"] != nil { return entry } // nos lo quedamos (se libera en stop)
            IOObjectRelease(entry)
        }
        return 0
    }

    private static func statistics(of entry: io_registry_entry_t) -> [String: Any]? {
        IORegistryEntryCreateCFProperty(entry, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any]
    }

    private func readGPU() -> Double? {
        guard gpuEntry != 0, let value = Self.statistics(of: gpuEntry)?["Device Utilization %"] as? NSNumber else { return nil }
        return value.doubleValue
    }

    /// Bytes/s recibidos y enviados por todas las interfaces físicas (sin contar la de loopback).
    private func readNetwork() -> (Double, Double)? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return nil }
        defer { freeifaddrs(list) }

        var bytesIn: UInt64 = 0
        var bytesOut: UInt64 = 0
        // Lista enlazada de C: recorremos `ifa_next` hasta nil.
        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee
            guard let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_LINK),
                  interface.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let data = interface.ifa_data?.assumingMemoryBound(to: if_data.self) else { continue }
            bytesIn += UInt64(data.pointee.ifi_ibytes)
            bytesOut += UInt64(data.pointee.ifi_obytes)
        }

        let now = Date()
        defer { previousNetwork = (bytesIn, bytesOut, now) }
        guard let previous = previousNetwork else { return nil }
        let seconds = max(now.timeIntervalSince(previous.date), 0.001)
        // Los contadores son de 32 bits y dan la vuelta a los 4 GB: si baja, descartamos esa muestra.
        guard bytesIn >= previous.bytesIn, bytesOut >= previous.bytesOut else { return (0, 0) }
        return (Double(bytesIn - previous.bytesIn) / seconds, Double(bytesOut - previous.bytesOut) / seconds)
    }
}
