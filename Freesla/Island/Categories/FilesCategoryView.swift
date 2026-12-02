//
//  FilesCategoryView.swift
//  Freesla
//
//  Categoría Archivos: estante (+ AirDrop) y portapapeles, con pestañas arriba.
//

import SwiftUI

/// Pestañas dentro de la categoría Archivos.
enum FilesTab {
    case shelf
    case clipboard
}

struct FilesCategoryView: View {
    @Environment(IslandModel.self) private var model
    @AppStorage(Setting.showClipboard.name) private var showClipboard = Setting.showClipboard.fallback
    @AppStorage(Setting.showAirDrop.name) private var showAirDrop = Setting.showAirDrop.fallback

    var body: some View {
        // `@Bindable` permite sacar un Binding (`$model.filesTab`) de un objeto @Observable.
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 6) {
            if showClipboard {
                SubTabPicker(selection: $model.filesTab, tabs: [
                    SubTab(value: .shelf, title: String(localized: "Estante"), systemImage: "tray.fill"),
                    SubTab(value: .clipboard, title: String(localized: "Portapapeles"), systemImage: "doc.on.clipboard.fill"),
                ])
            }
            switch model.filesTab {
            case .clipboard where showClipboard: ClipboardView()
            default: // el estante, o el portapapeles si el usuario lo desactivó en ajustes
                HStack(spacing: 8) {
                    ShelfView()
                    if showAirDrop { AirDropZone().frame(width: 78) }
                }
            }
        }
    }
}

struct ClipboardView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let clipboard = model.clipboard
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: clipboard.items.isEmpty ? [5, 4] : []))
                .foregroundStyle(.white.opacity(0.25))

            if clipboard.items.isEmpty {
                Label("Lo que copies aparecerá aquí", systemImage: "doc.on.clipboard")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
            } else {
                HStack(spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(clipboard.items) { entry in
                                ClipboardChip(entry: entry, copied: clipboard.copiedID == entry.id)
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    Button {
                        clipboard.clear()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .frame(width: 32, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Vaciar historial")
                }
            }
        }
    }
}

/// Un elemento del historial: al hacer clic vuelve a quedar copiado.
struct ClipboardChip: View {
    @Environment(IslandModel.self) private var model
    let entry: ClipboardEntry
    let copied: Bool

    var body: some View {
        Button {
            model.clipboard.copy(entry)
        } label: {
            Text(entry.preview)
                .font(.system(size: 10))
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .frame(width: 118, height: 44, alignment: .topLeading)
                .padding(6)
                .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                .overlay {
                    if copied {
                        RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.7))
                        Label("Copiado", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.green)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(entry.text.prefix(300).description)
    }
}

// MARK: - Estante

/// Zona de AirDrop: suelta archivos para enviarlos, o haz clic para enviar todo el estante.
/// Los archivos que se sueltan aquí no se guardan en el estante (este destino tiene prioridad sobre el de la isla).
struct AirDropZone: View {
    @Environment(IslandModel.self) private var model
    @State private var isTargeted = false

    var body: some View {
        let hasItems = !model.shelf.items.isEmpty
        Button {
            AirDropSender.send(model.shelf.items.map(\.url))
        } label: {
            VStack(spacing: 3) {
                Image("AirDropIcon").resizable().scaledToFit().frame(width: 20, height: 20)
                Text("AirDrop").font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(.white.opacity(isTargeted || hasItems ? 0.95 : 0.55))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(isTargeted ? 0.18 : 0.06), in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(.white.opacity(isTargeted ? 0.9 : 0.25), lineWidth: 1.2)
            }
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(!hasItems && !isTargeted)
        .help(hasItems ? String(localized: "Enviar el estante por AirDrop") : String(localized: "Suelta archivos aquí para enviarlos por AirDrop"))
        .dropDestination(for: URL.self) { urls, _ in
            AirDropSender.send(urls)
        } isTargeted: { targeted in
            isTargeted = targeted
            model.isDropTargeted = targeted // que la isla no se cierre mientras arrastras sobre esta zona
        }
    }
}

struct ShelfView: View {
    @Environment(IslandModel.self) private var model

    var body: some View {
        let shelf = model.shelf
        ZStack {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.2, dash: shelf.items.isEmpty ? [5, 4] : []))
                .foregroundStyle(.white.opacity(model.isDropTargeted ? 0.9 : 0.25))
                .background(.white.opacity(model.isDropTargeted ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 14))

            if shelf.items.isEmpty {
                Label("Suelta archivos aquí", systemImage: "tray.and.arrow.down")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
            } else {
                HStack(spacing: 0) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(shelf.items) { item in
                                ShelfItemView(item: item)
                            }
                        }
                        .padding(.horizontal, 10)
                    }
                    Button {
                        shelf.clear()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .frame(width: 32, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Vaciar estante")
                }
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 4)
    }
}

struct ShelfItemView: View {
    @Environment(IslandModel.self) private var model
    let item: ShelfItem

    var body: some View {
        VStack(spacing: 2) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                .resizable()
                .frame(width: 34, height: 34)
            Text(item.url.lastPathComponent)
                .font(.system(size: 9))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: 58)
        }
        .help(item.url.path)
        // Arrastrar hacia fuera: entregamos el archivo real (Finder, Mail, Slack... lo aceptan).
        .onDrag { NSItemProvider(contentsOf: item.url) ?? NSItemProvider() }
        .onTapGesture(count: 2) { NSWorkspace.shared.open(item.url) }
        .contextMenu {
            Button("Abrir") { NSWorkspace.shared.open(item.url) }
            Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Button("Enviar por AirDrop") { AirDropSender.send([item.url]) }
            Divider()
            Button("Quitar del estante") { model.shelf.remove(item) }
        }
    }
}
