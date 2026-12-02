//
//  PermissionView.swift
//  Freesla
//
//  Pantalla de la isla para contestar un permiso de un agente de código: qué quiere hacer y hasta cuatro salidas
//  (permitir, permitir siempre —solo Claude Code, cuando sugiere una regla—, denegar o decidirlo en el terminal).
//

import SwiftUI

struct PermissionView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        if let request = model.permission.current {
            VStack(spacing: 10) {
                // Fila a la altura del notch: el centro queda libre porque el notch lo tapa.
                HStack {
                    Label {
                        Text("\(request.kind.displayName)\(request.project.map { " · \($0)" } ?? "") pide permiso")
                    } icon: {
                        AgentLogoImage(kind: request.kind).frame(width: 12, height: 12)
                    }
                    .foregroundStyle(request.kind.color)
                    .lineLimit(1)
                    Spacer(minLength: model.notchSize.width + 24)
                    if model.permission.pending.count > 1 {
                        Text("1 de \(model.permission.pending.count)").foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .frame(height: model.notchSize.height)

                RequestCard(request: request)

                HStack(spacing: 8) {
                    ActionButton(title: String(localized: "Denegar"), systemImage: "xmark", tint: .red) { model.permission.deny(request) }
                    ActionButton(title: String(localized: "En el terminal"), systemImage: "terminal", tint: .white.opacity(0.7)) {
                        model.permission.askInTerminal(request)
                    }
                    Spacer(minLength: 0)
                    if let rule = request.alwaysRule {
                        ActionButton(title: String(localized: "Permitir siempre"), systemImage: "checkmark.seal", tint: .green, help: String(localized: "Añade la regla \(rule)")) {
                            model.permission.allowAlways(request)
                        }
                    }
                    ActionButton(title: String(localized: "Permitir"), systemImage: "checkmark", tint: .green, prominent: true) {
                        model.permission.allow(request)
                    }
                }
                .frame(height: 34)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 12)
        }
    }
}

/// Qué herramienta quiere usar y con qué (el comando, el archivo, la URL...).
private struct RequestCard: View {
    let request: PermissionRequest

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: request.symbol)
                .font(.system(size: 16))
                .frame(width: 36, height: 36)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 5) {
                Text(request.toolName.replacingOccurrences(of: "mcp__", with: "").replacingOccurrences(of: "__", with: " · "))
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(request.primary)
                    .font(.system(size: 12, design: .monospaced))
                    .lineLimit(4)
                    .truncationMode(.tail)
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                if let secondary = request.secondary {
                    Text(secondary)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

private struct ActionButton: View {
    let title: String
    let systemImage: String
    let tint: Color
    var prominent = false
    var help: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(title, systemImage: systemImage)
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity)
                .foregroundStyle(prominent ? .black : tint)
                .background(prominent ? tint : tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help ?? title)
    }
}
