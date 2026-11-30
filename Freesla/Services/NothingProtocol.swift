//
//  NothingProtocol.swift
//  Freesla
//
//  Protocolo propio de los auriculares Nothing / CMF por RFCOMM (el que usa la app Nothing X).
//  No es público: el formato viene de la ingeniería inversa de proyectos abiertos, sobre todo
//  BudsLink (github.com/maniacx/BudsLink), que a su vez cita ear-web y earctl. Aquí solo implementamos
//  lo mínimo para leer la batería.
//
//  Trama:  55 60 01 | tipo (2 B, little-endian) | longitud de la carga (2 B LE) | secuencia | carga | CRC16 (2 B LE)
//  El CRC16 (el de Modbus: valor inicial 0xFFFF, polinomio 0xA001) cubre cabecera y carga.
//

import Foundation

nonisolated enum NothingProtocol {
    /// UUID del servicio RFCOMM que anuncian estos dispositivos por SDP.
    static let serviceUUID = UUID(uuidString: "AEAC4A03-DFF5-498F-843A-34487CF133EB")!

    static let batteryGet: UInt16 = 0xC007
    /// Respuestas / notificaciones de batería (principal y secundaria).
    static let batteryReplies: Set<UInt16> = [0xE001, 0x4007]

    private static let magic: [UInt8] = [0x55, 0x60, 0x01]
    private static let headerLength = 8
    private static let crcLength = 2

    struct Message: Equatable {
        let type: UInt16
        let payload: [UInt8]
        let sequence: UInt8
    }

    struct BatteryReading: Equatable {
        enum Part: UInt8 { case left = 2, right = 3, `case` = 4, single = 6 }
        let part: Part
        let percent: Int
        let isCharging: Bool
    }

    static func crc16(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte)
            for _ in 0..<8 { crc = crc & 1 != 0 ? (crc >> 1) ^ 0xA001 : crc >> 1 }
        }
        return crc
    }

    static func packet(type: UInt16, payload: [UInt8] = [], sequence: UInt8) -> [UInt8] {
        var bytes = magic + [UInt8(type & 0xFF), UInt8(type >> 8), UInt8(payload.count), 0x00, sequence] + payload
        let crc = crc16(bytes)
        bytes += [UInt8(crc & 0xFF), UInt8(crc >> 8)]
        return bytes
    }

    /// Saca del principio de `buffer` el primer mensaje completo y válido. Descarta basura inicial y
    /// tramas con CRC incorrecto. Devuelve nil si aún falta por llegar parte de la trama.
    static func extractMessage(from buffer: inout [UInt8]) -> Message? {
        while let start = buffer.firstIndex(of: magic[0]) {
            if start > 0 { buffer.removeFirst(start) }
            guard buffer.count >= headerLength else { return nil }

            let hasCRC = (Int(buffer[1]) | Int(buffer[2]) << 8) & 0x20 != 0
            let payloadLength = Int(buffer[5]) | Int(buffer[6]) << 8
            let total = headerLength + payloadLength + (hasCRC ? crcLength : 0)
            guard buffer.count >= total else { return nil }

            let frame = Array(buffer[0..<total])
            if hasCRC {
                let expected = crc16(Array(frame[0..<(total - crcLength)]))
                let received = UInt16(frame[total - 2]) | UInt16(frame[total - 1]) << 8
                guard expected == received else { buffer.removeFirst(); continue } // falso inicio: seguimos buscando
            }
            buffer.removeFirst(total)
            return Message(
                type: UInt16(frame[3]) | UInt16(frame[4]) << 8,
                payload: Array(frame[headerLength..<(headerLength + payloadLength)]),
                sequence: frame[7]
            )
        }
        buffer.removeAll() // sin ningún 0x55: todo basura
        return nil
    }

    /// Carga de batería: [n, (id, nivel) × n]. En `nivel`, los 7 bits bajos son el %, y el bit alto indica "cargando".
    static func batteryReadings(from payload: [UInt8]) -> [BatteryReading] {
        guard let count = payload.first else { return [] }
        var readings: [BatteryReading] = []
        for index in 0..<Int(count) {
            let offset = 1 + index * 2
            guard offset + 1 < payload.count, let part = BatteryReading.Part(rawValue: payload[offset]) else { continue }
            let level = payload[offset + 1]
            readings.append(BatteryReading(part: part, percent: Int(level & 0x7F), isCharging: level & 0x80 != 0))
        }
        return readings
    }
}
