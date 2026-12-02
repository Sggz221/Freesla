//
//  ClaudeLogScannerTests.swift
//  FreeslaTests
//
//  Lectura de los logs de Claude Code (~/.claude/projects/**/*.jsonl): tokens por respuesta, sin contar dos veces
//  las líneas repetidas, y lectura incremental. Cada test escribe sus logs en una carpeta temporal.
//

import Foundation
import Testing
@testable import Freesla

struct ClaudeLogScannerTests {
    private static let formatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// Base de tiempo reciente (el escáner descarta lo de hace más de 8 días).
    private let start = Date.now.addingTimeInterval(-600)

    private func stamp(_ seconds: TimeInterval) -> String {
        Self.formatter.string(from: start.addingTimeInterval(seconds))
    }

    private func userLine(at seconds: TimeInterval) -> String {
        #"{"type":"user","timestamp":"\#(stamp(seconds))","sessionId":"s1","cwd":"/Users/yo/Proyecto"}"#
    }

    private func assistantLine(at seconds: TimeInterval, request: String, input: Int, output: Int,
                               cacheCreation: Int = 0, cacheRead: Int = 0) -> String {
        #"{"type":"assistant","timestamp":"\#(stamp(seconds))","requestId":"\#(request)","sessionId":"s1","cwd":"/Users/yo/Proyecto","message":{"id":"m-\#(request)","usage":{"input_tokens":\#(input),"output_tokens":\#(output),"cache_creation_input_tokens":\#(cacheCreation),"cache_read_input_tokens":\#(cacheRead)}}}"#
    }

    private func write(_ lines: [String], to url: URL, append: Bool = false) throws {
        let text = lines.joined(separator: "\n") + "\n"
        if append, let handle = try? FileHandle(forWritingTo: url) {
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
            try handle.close()
        } else {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
    }

    @Test func repeatedLinesOfOneResponseAreCountedOnce() async throws {
        let dir = try TemporaryDirectory()
        let log = dir.file("proyecto/sesion.jsonl")
        // Claude Code escribe una línea por bloque de contenido con el mismo requestId; el uso final es el mayor.
        try write([
            userLine(at: 0),
            assistantLine(at: 2, request: "r1", input: 10, output: 5, cacheCreation: 100, cacheRead: 1000),
            assistantLine(at: 3, request: "r1", input: 10, output: 20, cacheCreation: 100, cacheRead: 1000),
            userLine(at: 10), // resultado de una herramienta: aquí empieza la respuesta siguiente
            assistantLine(at: 12, request: "r2", input: 1, output: 7),
        ], to: log)

        let snapshot = await LogScanner(root: dir.url).scan()

        let session = try #require(snapshot.session)
        #expect(session.input == 11)
        #expect(session.output == 27)
        #expect(session.cacheCreation == 100)
        #expect(session.cacheRead == 1000)
        #expect(session.project == "Proyecto")
        // Última respuesta: 7 tokens en 2 s (de la línea "user" a la respuesta).
        #expect(session.lastResponseRate == 3.5)
        #expect(snapshot.weekTokens == session.total)
    }

    @Test func readsOnlyNewCompleteLines() async throws {
        let dir = try TemporaryDirectory()
        let log = dir.file("proyecto/sesion.jsonl")
        try write([userLine(at: 0), assistantLine(at: 2, request: "r1", input: 1, output: 1)], to: log)
        let scanner = LogScanner(root: dir.url)
        #expect(await scanner.scan().session?.output == 1)

        // Una línea a medio escribir (sin salto de línea) se ignora hasta que esté completa.
        let partial = assistantLine(at: 5, request: "r2", input: 1, output: 50)
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(partial.prefix(40).utf8))
        try handle.close()
        #expect(await scanner.scan().session?.output == 1)

        let rest = try FileHandle(forWritingTo: log)
        try rest.seekToEnd()
        try rest.write(contentsOf: Data((partial.dropFirst(40) + "\n").utf8))
        try rest.close()
        #expect(await scanner.scan().session?.output == 51)
    }

    @Test func ignoresBrokenAndUnrelatedLines() async throws {
        let dir = try TemporaryDirectory()
        let log = dir.file("proyecto/sesion.jsonl")
        try write([
            "esto no es JSON",
            #"{"type":"summary","summary":"sin fecha"}"#,
            assistantLine(at: 1, request: "r1", input: 3, output: 4),
        ], to: log)

        let snapshot = await LogScanner(root: dir.url).scan()

        #expect(snapshot.session?.total == 7)
    }

    @Test func noLogsGiveAnEmptyWeek() async throws {
        let dir = try TemporaryDirectory()

        let snapshot = await LogScanner(root: dir.url.appending(path: "no-existe")).scan()

        #expect(snapshot.session == nil)
        #expect(snapshot.days.count == 7)
        #expect(snapshot.weekTokens == 0)
    }
}
