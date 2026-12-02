//
//  NothingProtocolTests.swift
//  FreeslaTests
//
//  Tramas del protocolo de los auriculares Nothing / CMF: construir, leer (con basura y tramas a medias) y la batería.
//

import Testing
@testable import Freesla

struct NothingProtocolTests {
    /// CRC-16/MODBUS de "123456789" es 0x4B37 (valor de referencia del algoritmo).
    @Test func crcMatchesTheModbusReference() {
        #expect(NothingProtocol.crc16(Array("123456789".utf8)) == 0x4B37)
    }

    @Test func builtPacketIsReadBack() {
        var buffer = NothingProtocol.packet(type: NothingProtocol.batteryGet, payload: [1, 2, 3], sequence: 7)

        let message = NothingProtocol.extractMessage(from: &buffer)

        #expect(message == NothingProtocol.Message(type: NothingProtocol.batteryGet, payload: [1, 2, 3], sequence: 7))
        #expect(buffer.isEmpty)
    }

    @Test func garbageBeforeTheFrameIsSkipped() {
        var buffer: [UInt8] = [0x00, 0xFF, 0x12] + NothingProtocol.packet(type: 0xE001, sequence: 1)

        #expect(NothingProtocol.extractMessage(from: &buffer)?.type == 0xE001)
    }

    @Test func incompleteFrameWaitsForMoreBytes() {
        let packet = NothingProtocol.packet(type: 0xE001, payload: [1, 2, 80], sequence: 1)
        var buffer = Array(packet.prefix(6))

        #expect(NothingProtocol.extractMessage(from: &buffer) == nil)
        #expect(buffer.count == 6) // no se tira lo recibido: el resto llegará después

        buffer += packet.dropFirst(6)
        #expect(NothingProtocol.extractMessage(from: &buffer)?.payload == [1, 2, 80])
    }

    @Test func frameWithBadCRCIsDiscarded() {
        var corrupted = NothingProtocol.packet(type: 0xE001, payload: [9], sequence: 1)
        corrupted[corrupted.count - 1] ^= 0xFF
        var buffer = corrupted + NothingProtocol.packet(type: 0x4007, sequence: 2)

        // La trama mala se salta y sale la buena que va detrás.
        #expect(NothingProtocol.extractMessage(from: &buffer)?.type == 0x4007)
    }

    @Test func batteryPayloadIsDecoded() {
        // 3 lecturas: izquierdo 80 %, derecho 70 % cargando (bit alto), estuche 100 %.
        let readings = NothingProtocol.batteryReadings(from: [3, 2, 80, 3, 0x80 | 70, 4, 100])

        #expect(readings == [
            .init(part: .left, percent: 80, isCharging: false),
            .init(part: .right, percent: 70, isCharging: true),
            .init(part: .case, percent: 100, isCharging: false),
        ])
    }

    @Test func batteryPayloadToleratesUnknownPartsAndTruncation() {
        // Pieza desconocida (9) y una tercera lectura cortada: se ignoran sin fallar.
        let readings = NothingProtocol.batteryReadings(from: [3, 9, 50, 6, 40, 4])

        #expect(readings == [.init(part: .single, percent: 40, isCharging: false)])
        #expect(NothingProtocol.batteryReadings(from: []).isEmpty)
    }
}
