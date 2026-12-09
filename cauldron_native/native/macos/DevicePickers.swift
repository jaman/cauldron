import AppKit
import UniformTypeIdentifiers

extension Device {
    func openURL(_ url: URL) { NSWorkspace.shared.open(url) }

    func haptic(_ style: String) {
        NSHapticFeedbackManager.defaultPerformer.perform(pattern(style), performanceTime: .now)
    }

    private func pattern(_ style: String) -> NSHapticFeedbackManager.FeedbackPattern {
        switch style {
        case "selection": .alignment
        case "light", "soft": .generic
        default: .levelChange
        }
    }

    func pickPhotos(_ id: String, limit: Int, videos: Bool) {
        let types: [UTType] = videos ? [.image, .movie] : [.image]
        open(id, types: types, many: limit != 1, folder: "picked")
    }

    func capture(_ id: String, video: Bool) { answer(id, "error", "unsupported") }

    func pickFiles(_ id: String, types: [String], many: Bool) {
        open(id, types: types.map(contentType), many: many, folder: "files")
    }

    private func open(_ id: String, types: [UTType], many: Bool, folder: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = types
        panel.allowsMultipleSelection = many
        panel.canChooseDirectories = false
        let finished: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            guard response == .OK else { return self.answer(id, "cancelled", nil) }
            self.answer(id, "ok", panel.urls.compactMap { self.kept($0, in: folder) })
        }
        if let window = NSApp.keyWindow ?? NSApp.windows.first {
            panel.beginSheetModal(for: window, completionHandler: finished)
        } else {
            panel.begin(completionHandler: finished)
        }
    }

    func share(text: String?, file: String?) {
        guard let view = (NSApp.keyWindow ?? NSApp.windows.first)?.contentView else { return }
        let picker = NSSharingServicePicker(items: [sharedItem(text: text, file: file)])
        picker.show(relativeTo: NSRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1), of: view, preferredEdge: .minY)
    }

    private func sharedItem(text: String?, file: String?) -> Any {
        if let file { return URL(fileURLWithPath: file) }
        let text = text ?? ""
        if text.hasPrefix("http://") || text.hasPrefix("https://"), let url = URL(string: text) { return url }
        return text
    }

    func clipboardWrite(_ id: String, text: String) {
        NSPasteboard.general.clearContents()
        let ok = NSPasteboard.general.setString(text, forType: .string)
        if !id.isEmpty { answer(id, ok ? "ok" : "error", ok ? true : "unavailable") }
    }

    func clipboardRead(_ id: String) {
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        answer(id, "ok", text)
    }

    func desktopOpenFile(_ id: String, request: [String: Any]) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = request["files"] as? Bool ?? true
        panel.canChooseDirectories = request["folders"] as? Bool ?? false
        panel.canCreateDirectories = panel.canChooseDirectories
        panel.allowsMultipleSelection = request["multiple"] as? Bool ?? false
        panel.message = request["message"] as? String ?? ""
        if let directory = request["directory"] as? String, !directory.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: directory)
        }
        let types = request["types"] as? [String] ?? []
        if panel.canChooseFiles && !types.isEmpty && !types.contains("any") {
            panel.allowedContentTypes = types.compactMap { typeName -> UTType? in
                let mapped = contentType(typeName)
                if mapped != .item || typeName == "any" { return mapped }
                return UTType(filenameExtension: typeName.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
            }
        }
        let finished: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            guard response == .OK else { return self.answer(id, "cancelled", nil) }
            self.answer(id, "ok", panel.urls.map(\.path))
        }
        if let window = NSApp.keyWindow ?? NSApp.windows.first {
            panel.beginSheetModal(for: window, completionHandler: finished)
        } else {
            panel.begin(completionHandler: finished)
        }
    }

    func desktopSaveFile(_ id: String, request: [String: Any]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = request["filename"] as? String ?? ""
        panel.canCreateDirectories = true
        panel.message = request["message"] as? String ?? ""
        if let directory = request["directory"] as? String, !directory.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: directory)
        }
        let types = request["types"] as? [String] ?? []
        if !types.isEmpty && !types.contains("any") {
            panel.allowedContentTypes = types.compactMap { typeName -> UTType? in
                let mapped = contentType(typeName)
                if mapped != .item || typeName == "any" { return mapped }
                return UTType(filenameExtension: typeName.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
            }
        }
        let finished: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            guard response == .OK, let url = panel.url else { return self.answer(id, "cancelled", nil) }
            self.answer(id, "ok", url.path)
        }
        if let window = NSApp.keyWindow ?? NSApp.windows.first {
            panel.beginSheetModal(for: window, completionHandler: finished)
        } else {
            panel.begin(completionHandler: finished)
        }
    }

    func desktopReveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}
