//
//  ClaudeUsageResponseTests.swift
//  FreeslaTests
//
//  El uso de Claude sale de un endpoint no documentado: si cambia, la isla tiene que decirlo con un mensaje claro.
//  Se prueba la interpretación de la respuesta, sin red.
//

import Foundation
import Testing
@testable import Freesla

struct ClaudeUsageResponseTests {
    private func interpret(_ status: Int, _ body: String, retryAfter: String? = nil) throws -> [UsageWindow] {
        try ClaudeUsageService.interpret(status: status, retryAfter: retryAfter, data: Data(body.utf8))
    }

    /// Mensaje del error que lanza `body`, o nil si no lanza.
    private func errorMessage(_ body: () throws -> Void) -> String? {
        do { try body(); return nil } catch let error as UsageError { return error.message } catch { return "\(error)" }
    }

    @Test func validResponseGivesSortedWindows() throws {
        let body = #"""
        {"seven_day": {"utilization": 10, "resets_at": null},
         "five_hour": {"utilization": 42.5, "resets_at": "2026-12-02T15:00:00.123456+00:00"},
         "seven_day_opus": {"utilization": null},
         "extra_usage": {"is_enabled": false}}
        """#

        let windows = try interpret(200, body)

        #expect(windows.map(\.id) == ["five_hour", "seven_day"]) // la de 5 h primero; las nulas se descartan
        #expect(windows.first?.title == "5 h")
        #expect(windows.first?.utilization == 42.5)
        #expect(windows.first?.resetsAt != nil)
    }

    @Test func planWithoutActiveWindowsIsNotAnError() throws {
        #expect(try interpret(200, #"{"five_hour": {"utilization": null}}"#).isEmpty)
    }

    @Test func unknownFormatIsReported() {
        #expect(errorMessage { _ = try interpret(200, #"{"usage": 42}"#) }?.contains("no reconocida") == true)
        #expect(errorMessage { _ = try interpret(200, "<html>error</html>") }?.contains("no reconocida") == true)
    }

    @Test func removedEndpointIsReported() {
        #expect(errorMessage { _ = try interpret(404, "") }?.contains("ha cambiado") == true)
        #expect(errorMessage { _ = try interpret(410, "") }?.contains("ha cambiado") == true)
    }

    @Test func serverErrorsAndExpiredTokens() {
        #expect(errorMessage { _ = try interpret(503, "") }?.contains("no responde") == true)
        #expect(errorMessage { _ = try interpret(401, "") }?.contains("Token caducado") == true)
    }

    @Test func rateLimitKeepsTheRequestedWait() {
        do {
            _ = try interpret(429, "", retryAfter: "120")
            Issue.record("debería lanzar")
        } catch let error as UsageError {
            #expect(error.retryAfter == 120)
        } catch {
            Issue.record("error inesperado: \(error)")
        }
    }
}
