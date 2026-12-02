//
//  FullScreenDetectorTests.swift
//  FreeslaTests
//
//  ¿Cuándo se esconde la isla por pantalla completa? Con listas de ventanas inventadas, como las que da
//  `CGWindowListCopyWindowInfo` en una pantalla de 1710×1112 con un notch de 38 pt.
//

import CoreGraphics
import Foundation
import Testing
@testable import Freesla

struct FullScreenDetectorTests {
    private let display = CGRect(x: 0, y: 0, width: 1710, height: 1112)
    private let notch: CGFloat = 38
    private let ownPID: Int32 = 1

    private func window(_ owner: String, layer: Int, _ rect: CGRect, pid: Int32 = 99) -> [String: Any] {
        [kCGWindowOwnerName as String: owner,
         kCGWindowLayer as String: layer,
         kCGWindowOwnerPID as String: pid,
         kCGWindowAlpha as String: 1.0,
         kCGWindowBounds as String: rect.dictionaryRepresentation as NSDictionary]
    }

    private var menuBar: [String: Any] { window("Window Server", layer: 24, CGRect(x: 0, y: 0, width: 1710, height: 39)) }

    private func isFullScreen(_ windows: [[String: Any]]) -> Bool {
        FullScreenDetector.isFullScreen(windows: windows, display: display, notchHeight: notch, ownPID: ownPID)
    }

    @Test func maximizedWindowUnderVisibleMenuBarIsNotFullScreen() {
        // Discord maximizado: su ventana ocupa también el hueco de la barra de menús, pero la barra sigue encima.
        #expect(!isFullScreen([menuBar, window("Discord", layer: 0, display)]))
        // Una ventana maximizada normal, que empieza bajo la barra.
        #expect(!isFullScreen([menuBar, window("Safari", layer: 0, CGRect(x: 0, y: 39, width: 1710, height: 1073))]))
    }

    @Test func appInFullScreenHidesTheMenuBar() {
        // Pantalla completa con el botón verde: la app se queda bajo el notch y no hay barra de menús.
        #expect(isFullScreen([window("Safari", layer: 0, CGRect(x: 0, y: 38, width: 1710, height: 1074))]))
        #expect(isFullScreen([window("Discord", layer: 0, display)]))
    }

    @Test func windowAboveTheMenuBarCoversEverything() {
        // Presentaciones y juegos: una capa por encima de la barra de menús, que sigue en la lista aunque no se vea.
        #expect(isFullScreen([window("Keynote", layer: 1000, display), menuBar]))
    }

    @Test func ignoresOwnPanelAndPartialWindows() {
        #expect(!isFullScreen([menuBar, window("Freesla", layer: 0, display, pid: ownPID)]))
        #expect(!isFullScreen([window("Notas", layer: 0, CGRect(x: 100, y: 100, width: 800, height: 600))]))
    }
}
