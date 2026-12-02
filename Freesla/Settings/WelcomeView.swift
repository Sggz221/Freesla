//
//  WelcomeView.swift
//  Freesla
//
//  Bienvenida del primer arranque: qué es la isla y cómo se abre, conectar los agentes de código instalados
//  y abrir al iniciar sesión. Sale una sola vez (ver `AppDelegate.showWelcomeIfNeeded`); después se puede
//  volver a ver desde Ajustes.
//

import SwiftUI

struct WelcomeView: View {
    let model: IslandModel
    /// Cierra la ventana (lo pone el AppDelegate, que es quien la creó).
    let onFinish: () -> Void

    @State private var launchAtLogin = LoginItem.isEnabled
    @AppStorage(Setting.hotKeyEnabled.name) private var hotKeyEnabled = Setting.hotKeyEnabled.fallback
    @AppStorage(Setting.hotKeyLabel.name) private var hotKeyLabel = Setting.hotKeyLabel.fallback

    /// Solo los agentes instalados en este Mac (existe su carpeta de configuración).
    private var installedAgents: [AgentHookInstaller] {
        AgentHookInstaller.all.filter {
            FileManager.default.fileExists(atPath: $0.settingsURL.deletingLastPathComponent().path)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Bienvenido a Freesla").font(.title.bold())
                Text("Tu notch se convierte en una isla: música, archivos, temporizador, estado del Mac y tus agentes de código, siempre a mano.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            step(number: 1, title: "Cómo se usa") {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Haz clic en el notch para abrir la isla.", systemImage: "cursorarrow.click")
                    if hotKeyEnabled {
                        Label("O pulsa \(hotKeyLabel) desde cualquier app.", systemImage: "keyboard")
                    }
                    Label("Al apartar el puntero se cierra sola; el candado la deja abierta.", systemImage: "lock.open")
                    Label("Arrastra archivos al notch para guardarlos en el estante.", systemImage: "tray.and.arrow.down")
                }
            }

            step(number: 2, title: "Agentes de código") {
                if installedAgents.isEmpty {
                    Text("No hay ningún agente instalado (Claude Code o Codex). Si instalas uno, conéctalo en Ajustes → Agentes de código.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Ve en la isla qué hacen tus agentes y contesta sus permisos sin volver al terminal.")
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        // La misma fila que en Ajustes: los interruptores escriben en la configuración del agente.
                        ForEach(installedAgents, id: \.kind) { installer in
                            AgentIntegrationRow(installer: installer, lastEvent: model.agent.lastEventAt[installer.kind])
                        }
                    }
                }
            }

            step(number: 3, title: "Siempre lista") {
                Toggle("Abrir Freesla al iniciar sesión", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in launchAtLogin = LoginItem.set(enabled) }
            }

            HStack {
                Text("Todo esto se puede cambiar después en Ajustes.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Empezar", action: onFinish)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
        }
        .padding(28)
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// Un paso numerado. `@ViewBuilder` permite pasarle varias vistas como contenido (como un RenderFragment en Blazor).
    private func step<Content: View>(number: Int, title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(number)")
                .font(.headline)
                .frame(width: 26, height: 26)
                .background(Color.accentColor.opacity(0.2), in: Circle())
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.headline)
                content()
            }
        }
    }
}
