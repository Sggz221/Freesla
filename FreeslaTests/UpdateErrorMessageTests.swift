//
//  UpdateErrorMessageTests.swift
//  FreeslaTests
//
//  Mensajes propios para los errores de Sparkle (los de serie son genéricos y en inglés).
//

import Foundation
import Sparkle
import Testing
@testable import Freesla

@MainActor
struct UpdateErrorMessageTests {
    private func sparkleError(_ code: Int, offline: Bool = false) -> NSError {
        let underlying = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        return NSError(domain: SUSparkleErrorDomain, code: code,
                       userInfo: offline ? [NSUnderlyingErrorKey: underlying] : [:])
    }

    @Test func offlineFeedOrDownloadSaysNoConnection() {
        #expect(FreeslaUserDriver.describe(sparkleError(1002, offline: true)).0 == String(localized: "Sin conexión"))
        #expect(FreeslaUserDriver.describe(sparkleError(2001, offline: true)).0 == String(localized: "Sin conexión"))
    }

    @Test func unreadableFeedOffersManualDownload() {
        let (title, _, offerDownload) = FreeslaUserDriver.describe(sparkleError(1002))
        #expect(title == String(localized: "No se pudo consultar si hay versiones nuevas"))
        #expect(offerDownload)
    }

    @Test func badSignatureIsExplained() {
        #expect(FreeslaUserDriver.describe(sparkleError(3001)).0 == String(localized: "La actualización no se ha instalado"))
    }

    @Test func runningFromTheDiskImageAsksToMoveTheApp() {
        let (title, _, offerDownload) = FreeslaUserDriver.describe(sparkleError(1003))
        #expect(title == String(localized: "Mueve Freesla a Aplicaciones"))
        #expect(!offerDownload)
    }
}
