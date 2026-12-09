import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#elseif canImport(UIKit)
import UIKit
#endif

struct SidebarRow: Identifiable {
    let id: Int
    let node: String
}

struct SidebarGroup: Identifiable {
    let id: Int
    let title: String?
    let rows: [SidebarRow]
}

struct NodeSplit: View {
    let node: UINode

    var body: some View {
        let parts = node.children.compactMap { UIStore.shared.nodes[$0] }
        NavigationSplitView {
            List(selection: selection) {
                ForEach(groups(parts.first { $0.type == "sidebar" })) { group in
                    if let title = group.title {
                        Section(title) { rows(group) }
                    } else {
                        rows(group)
                    }
                }
            }
            .navigationTitle(node.string("title") ?? "")
            .modifier(SidebarSearch(node: node))
            .safeAreaInset(edge: .bottom) {
                if let footer = parts.first(where: { $0.type == "sidebar_footer" }) {
                    VStack(alignment: .leading, spacing: 8) { Children(node: footer) }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } detail: {
            if let detail = parts.first(where: { $0.type == "detail" }) { Children(node: detail) }
        }
    }

    private func rows(_ group: SidebarGroup) -> some View {
        ForEach(group.rows) { row in NodeView(id: row.node).tag(Optional(row.id)) }
    }

    private var selection: Binding<Int?> {
        Binding(
            get: {
                let index = Int(node.double("selected") ?? -1)
                return index >= 0 ? index : nil
            },
            set: { UIEvents(id: node.id).send("select", $0) }
        )
    }

    private func groups(_ sidebar: UINode?) -> [SidebarGroup] {
        var next = 0
        var groups: [SidebarGroup] = []
        var loose: [SidebarRow] = []
        for id in sidebar?.children ?? [] {
            guard let child = UIStore.shared.nodes[id] else { continue }
            if child.type == "section" {
                if !loose.isEmpty { groups.append(SidebarGroup(id: groups.count, title: nil, rows: loose)) }
                loose = []
                let rows = child.children.map { row -> SidebarRow in
                    defer { next += 1 }
                    return SidebarRow(id: next, node: row)
                }
                groups.append(SidebarGroup(id: groups.count, title: child.string("title"), rows: rows))
            } else {
                loose.append(SidebarRow(id: next, node: id))
                next += 1
            }
        }
        if !loose.isEmpty { groups.append(SidebarGroup(id: groups.count, title: nil, rows: loose)) }
        return groups
    }
}

struct SidebarSearch: ViewModifier {
    let node: UINode
    @State private var text = ""
    @State private var sent: [String] = []

    func body(content: Content) -> some View {
        if let value = node.string("search") {
            content
                .searchable(text: $text, placement: .sidebar, prompt: node.string("search_prompt") ?? "Search")
                .onAppear { text = value }
                .onChange(of: value) { _, value in received(value) }
                .onChange(of: text) { _, value in
                    if value != (node.string("search") ?? ""), value != sent.last {
                        sent.append(value)
                        UIEvents(id: node.id).send("search", value)
                    }
                }
        } else {
            content
        }
    }

    private func received(_ value: String) {
        if let echoed = sent.firstIndex(of: value) {
            sent.removeFirst(echoed + 1)
        } else if value != text {
            sent.removeAll()
            text = value
        }
    }
}

struct TableLine: Identifiable {
    let id: Int
    let cells: [Any]

    func text(_ index: Int) -> String? {
        guard index < cells.count, !(cells[index] is [String: Any]) else { return nil }
        return "\(cells[index])"
    }

    func control(_ index: Int) -> Int? {
        guard index < cells.count else { return nil }
        return ((cells[index] as? [String: Any])?["child"] as? NSNumber)?.intValue
    }
}

struct NodeTable: View {
    let node: UINode
    @State private var chosen: Int?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var size
    #endif

    var body: some View {
        let columns = node.props["columns"] as? [String] ?? []
        let lines = (node.props["rows"] as? [[Any]] ?? []).enumerated().map { entry in
            TableLine(id: entry.offset, cells: entry.element)
        }
        if compact {
            List(lines) { line in compactLine(line) }
        } else {
            wide(lines, columns)
        }
    }

    private var compact: Bool {
        #if os(iOS)
        size == .compact
        #elseif os(tvOS)
        true
        #else
        false
        #endif
    }

    @ViewBuilder private func wide(_ lines: [TableLine], _ columns: [String]) -> some View {
        #if os(tvOS)
        List(lines) { line in compactLine(line) }
        #else
        Table(lines, selection: Binding(get: { chosen }, set: { picked in
            chosen = picked
            if let picked, node.events.contains("select") { UIEvents(id: node.id).send("select", picked) }
        })) {
            TableColumnForEach(columns.indices, id: \.self) { index in
                TableColumn(columns[index]) { line in cell(line, index) }
                    .width(min: width(index), max: width(index))
            }
        }
        #endif
    }

    @ViewBuilder private func cell(_ line: TableLine, _ index: Int) -> some View {
        if let control = line.control(index), control < node.children.count {
            NodeView(id: node.children[control])
        } else {
            Text(line.text(index) ?? "")
        }
    }

    private func width(_ index: Int) -> CGFloat? {
        let widths = node.props["widths"] as? [Any] ?? []
        guard index < widths.count else { return nil }
        return (widths[index] as? NSNumber).map { CGFloat($0.doubleValue) }
    }

    @ViewBuilder private func compactLine(_ line: TableLine) -> some View {
        let rest = line.cells.indices.dropFirst().compactMap { line.text($0) }.filter { !$0.isEmpty }
        let content = VStack(alignment: .leading, spacing: 2) {
            cell(line, 0).font(.headline)
            if !rest.isEmpty {
                Text(rest.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        if node.events.contains("select") {
            Button { UIEvents(id: node.id).send("select", line.id) } label: { content }
                .foregroundStyle(.primary)
        } else {
            content
        }
    }
}

struct NodeTheme: View {
    let node: UINode

    var body: some View {
        Group { Children(node: node) }
            .attachments(node)
            .preferredColorScheme(scheme)
            .tint(hexColor(node.props["accent"]))
    }

    private var scheme: ColorScheme? {
        switch node.string("scheme") {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }
}

struct NodeForm: View {
    let node: UINode

    var body: some View {
        #if os(macOS)
        Form { Children(node: node) }.formStyle(.grouped)
        #else
        Form { Children(node: node) }
        #endif
    }
}

struct DialogContent: View {
    let node: UINode

    var body: some View {
        let parts = node.children.compactMap { UIStore.shared.nodes[$0] }
        let buttons = parts.first { $0.type == "dialog_actions" }?.children.compactMap { UIStore.shared.nodes[$0] } ?? []
        NavigationStack {
            Group {
                if let content = parts.first(where: { $0.type == "dialog_content" }) {
                    if content.children.count == 1, let only = content.children.first {
                        NodeView(id: only)
                    } else {
                        Form { Children(node: content) }
                    }
                }
            }
            .navigationTitle(node.string("title") ?? "")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItemGroup(placement: .cancellationAction) {
                    ForEach(buttons.filter { $0.string("role") == "cancel" }, id: \.id) { NodeView(id: $0.id) }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    ForEach(buttons.filter { $0.string("role") != "cancel" }, id: \.id) { NodeView(id: $0.id) }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }
}

private func copyToClipboard(_ text: String) {
    #if os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    #elseif os(iOS)
    UIPasteboard.general.string = text
    #endif
}

private func resolvedContentTypes(_ names: [String]) -> [UTType] {
    let mapped = names.compactMap { name -> UTType? in
        switch name.lowercased() {
        case "any", "*": return .item
        case "image": return .image
        case "video": return .movie
        case "audio": return .audio
        case "pdf": return .pdf
        case "text": return .text
        case "folder", "directory": return .folder
        default: return UTType(filenameExtension: name.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
        }
    }
    return mapped.isEmpty ? [.item] : mapped
}

struct NodeInspector: View {
    let node: UINode
    @State private var liveWidth: CGFloat?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    private var parts: [UINode] { node.children.compactMap { UIStore.shared.nodes[$0] } }
    private var mainPart: UINode? { parts.first { $0.type == "inspector_main" } }
    private var panePart: UINode? { parts.first { $0.type == "inspector_pane" } }
    private var isOpen: Bool { node.props["open"] as? Bool ?? true }
    private var minW: CGFloat { CGFloat(node.double("min_width") ?? 240) }
    private var maxW: CGFloat { CGFloat(node.double("max_width") ?? 640) }
    private var targetWidth: CGFloat { min(maxW, max(minW, liveWidth ?? CGFloat(node.double("width") ?? 360))) }

    var body: some View {
        #if os(macOS)
        if isOpen {
            HSplitView {
                mainContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                inspectorPane
                    .frame(minWidth: minW, idealWidth: targetWidth, maxWidth: maxW, maxHeight: .infinity)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                        let clamped = min(maxW, max(minW, newWidth))
                        if abs(clamped - targetWidth) > 2 {
                            liveWidth = clamped
                            if node.events.contains("resize") {
                                UIEvents(id: node.id).send("resize", Double(clamped))
                            }
                        }
                    }
            }
        } else {
            mainContent
        }
        #elseif os(iOS)
        if sizeClass == .compact {
            mainContent
                .sheet(isPresented: Binding(
                    get: { isOpen },
                    set: { shown in if !shown && node.events.contains("close") { UIEvents(id: node.id).send("close", nil) } }
                )) {
                    inspectorPane
                }
        } else if isOpen {
            HStack(spacing: 0) {
                mainContent.frame(maxWidth: .infinity, maxHeight: .infinity)
                Rectangle()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(width: 6)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { value in
                                let updated = min(maxW, max(minW, targetWidth - value.translation.width))
                                liveWidth = updated
                            }
                            .onEnded { _ in
                                if let finalWidth = liveWidth, node.events.contains("resize") {
                                    UIEvents(id: node.id).send("resize", Double(finalWidth))
                                }
                            }
                    )
                inspectorPane.frame(width: targetWidth)
            }
        } else {
            mainContent
        }
        #else
        HStack(spacing: 0) {
            mainContent
            if isOpen {
                Divider()
                inspectorPane.frame(width: targetWidth)
            }
        }
        #endif
    }

    @ViewBuilder private var mainContent: some View {
        if let mainPart {
            if mainPart.children.count == 1, let only = mainPart.children.first {
                NodeView(id: only)
            } else {
                VStack(spacing: 0) { Children(node: mainPart) }
            }
        }
    }

    private var inspectorPane: some View {
        let tabs = node.props["tabs"] as? [[String: Any]] ?? []
        let active = Int(node.double("active") ?? 0)
        return VStack(spacing: 0) {
            inspectorHeader(tabs: tabs, active: active)
            Divider()
            inspectorBody(active: active)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(secondaryBackgroundColor)
    }

    @ViewBuilder private func inspectorHeader(tabs: [[String: Any]], active: Int) -> some View {
        HStack(spacing: 6) {
            if !tabs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(tabs.enumerated()), id: \.offset) { index, tab in
                            inspectorTabPill(index: index, tab: tab, selected: index == active)
                        }
                    }
                    .padding(.horizontal, 8)
                }
            } else if let title = node.string("title"), !title.isEmpty {
                Text(title).font(.headline).padding(.horizontal, 12)
                Spacer()
            } else {
                Spacer()
            }
            if node.events.contains("close") {
                Button {
                    UIEvents(id: node.id).send("close", nil)
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.semibold))
                        .padding(6)
                }
                .buttonStyle(.plain)
                .padding(.trailing, 6)
                .accessibilityLabel("Close Inspector")
            }
        }
        .frame(height: 36)
    }

    private func inspectorTabPill(index: Int, tab: [String: Any], selected: Bool) -> some View {
        let title = tab["title"] as? String ?? ""
        let icon = tab["icon"] as? String
        let closable = tab["closable"] as? Bool ?? true
        return HStack(spacing: 4) {
            Button {
                if node.events.contains("select") { UIEvents(id: node.id).send("select", index) }
            } label: {
                HStack(spacing: 4) {
                    if let icon { Image(systemName: symbol(icon)).font(.caption) }
                    Text(title).font(.caption.weight(selected ? .semibold : .regular)).lineLimit(1)
                }
            }
            .buttonStyle(.plain)
            if closable && node.events.contains("close") {
                Button {
                    UIEvents(id: node.id).send("close", index)
                } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(selected ? Color.accentColor.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 6))
        .foregroundStyle(selected ? .primary : .secondary)
    }

    @ViewBuilder private func inspectorBody(active: Int) -> some View {
        if let panePart {
            let children = panePart.children.compactMap { UIStore.shared.nodes[$0] }
            let tabNodes = children.filter { $0.type == "tab" }
            if !tabNodes.isEmpty {
                let index = min(max(0, active), tabNodes.count - 1)
                TabPage(tab: tabNodes[index])
            } else if panePart.children.count == 1, let only = panePart.children.first {
                NodeView(id: only)
            } else {
                VStack(alignment: .leading, spacing: 0) { Children(node: panePart) }
            }
        }
    }
}

struct NodeMarkdown: View {
    let node: UINode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let selectable = node.props["selectable"] as? Bool ?? true
        let muted = node.bool("muted")
        let content = Group {
            if node.bool("raw") {
                Text(node.string("source") ?? "")
                    .font(.system(.callout, design: .monospaced))
                    .foregroundStyle(muted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                let blocks = node.props["blocks"] as? [[String: Any]] ?? []
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                        markdownBlock(block, muted: muted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            if node.events.contains("link") {
                UIEvents(id: node.id).send("link", url.absoluteString)
                return .handled
            }
            return .systemAction
        })

        #if !os(tvOS)
        if selectable {
            content.textSelection(.enabled)
        } else {
            content
        }
        #else
        content
        #endif
    }

    @ViewBuilder private func markdownBlock(_ block: [String: Any], muted: Bool) -> some View {
        let kind = block["kind"] as? String ?? "paragraph"
        let depth = block["depth"] as? Int ?? 0
        switch kind {
        case "heading":
            Text(markdownRuns(block["runs"]))
                .font(headingFont(block["level"] as? Int ?? 3))
                .foregroundStyle(muted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .fixedSize(horizontal: false, vertical: true)
        case "item":
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(block["marker"] as? String ?? "•")
                    .foregroundStyle(.secondary)
                Text(markdownRuns(block["runs"]))
                    .foregroundStyle(muted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth * 16))
        case "quote":
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 3)
                Text(markdownRuns(block["runs"]))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth * 12))
        case "code":
            MarkdownCodeCard(
                code: block["code"] as? String ?? "",
                language: block["language"] as? String,
                title: nil,
                runs: block[scheme == .dark ? "dark" : "light"],
                lineNumbers: false,
                copyable: true,
                onCopy: { copied in
                    if node.events.contains("copy") { UIEvents(id: node.id).send("copy", copied) }
                }
            )
        case "table":
            MarkdownTableView(block: block)
        case "rule":
            Divider().padding(.vertical, 4)
        default:
            Text(markdownRuns(block["runs"]))
                .foregroundStyle(muted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, CGFloat(depth * 12))
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title.bold()
        case 2: return .title2.bold()
        case 3: return .title3.bold()
        default: return .headline
        }
    }
}

struct MarkdownTableView: View {
    let block: [String: Any]

    var body: some View {
        let headers = block["headers"] as? [[[String: Any]]] ?? []
        let rows = block["rows"] as? [[[[String: Any]]]] ?? []
        let alignments = block["alignments"] as? [String] ?? []
        let columns = max(headers.count, rows.map(\.count).max() ?? 0)
        ScrollView(.horizontal, showsIndicators: true) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                if !headers.isEmpty {
                    GridRow {
                        ForEach(0..<columns, id: \.self) { col in
                            let runs = col < headers.count ? headers[col] : []
                            Text(markdownRuns(runs))
                                .font(.callout.bold())
                                .gridColumnAlignment(columnAlignment(col < alignments.count ? alignments[col] : "left"))
                        }
                    }
                    Divider()
                }
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(0..<columns, id: \.self) { col in
                            let runs = col < row.count ? row[col] : []
                            Text(markdownRuns(runs))
                                .font(.callout)
                                .gridColumnAlignment(columnAlignment(col < alignments.count ? alignments[col] : "left"))
                        }
                    }
                }
            }
            .padding(10)
        }
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }

    private func columnAlignment(_ name: String) -> HorizontalAlignment {
        switch name {
        case "center": return .center
        case "right": return .trailing
        default: return .leading
        }
    }
}

struct NodeCodeBlock: View {
    let node: UINode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let selectable = node.props["selectable"] as? Bool ?? true
        let card = MarkdownCodeCard(
            code: node.string("code") ?? "",
            language: node.string("language"),
            title: node.string("title"),
            runs: node.props[scheme == .dark ? "dark" : "light"],
            lineNumbers: node.bool("line_numbers"),
            copyable: node.props["copyable"] as? Bool ?? true,
            onCopy: { copied in
                if node.events.contains("copy") { UIEvents(id: node.id).send("copy", copied) }
            }
        )
        #if !os(tvOS)
        if selectable {
            card.textSelection(.enabled)
        } else {
            card
        }
        #else
        card
        #endif
    }
}

struct MarkdownCodeCard: View {
    let code: String
    let language: String?
    let title: String?
    let runs: Any?
    let lineNumbers: Bool
    let copyable: Bool
    let onCopy: (String) -> Void
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if title != nil || language != nil || copyable {
                HStack(spacing: 8) {
                    if let title, !title.isEmpty {
                        Text(title).font(.caption.weight(.semibold))
                    }
                    if let language, !language.isEmpty {
                        Text(language)
                            .font(.caption2.monospaced())
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if copyable {
                        Button {
                            copyToClipboard(code)
                            onCopy(code)
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                        } label: {
                            Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption)
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.secondary.opacity(0.08))
                Divider()
            }
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(alignment: .top, spacing: 10) {
                    if lineNumbers {
                        let count = max(1, code.components(separatedBy: "\n").count)
                        Text((1...count).map(String.init).joined(separator: "\n"))
                            .font(.system(.callout, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.trailing)
                    }
                    Text(highlightedCode(runs, fallback: code))
                        .font(.system(.callout, design: .monospaced))
                        .fixedSize(horizontal: true, vertical: true)
                }
                .padding(10)
            }
        }
        .background(Color.secondary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.2), lineWidth: 1))
    }
}

func markdownRuns(_ value: Any?) -> AttributedString {
    var result = AttributedString()
    for run in value as? [[String: Any]] ?? [] {
        var piece = AttributedString(run["text"] as? String ?? "")
        var intent: InlinePresentationIntent = []
        if run["bold"] as? Bool == true { intent.insert(.stronglyEmphasized) }
        if run["italic"] as? Bool == true { intent.insert(.emphasized) }
        if run["code"] as? Bool == true { intent.insert(.code) }
        if run["strike"] as? Bool == true { intent.insert(.strikethrough) }
        if !intent.isEmpty { piece.inlinePresentationIntent = intent }
        if let link = run["link"] as? String, let url = URL(string: link) { piece.link = url }
        result += piece
    }
    return result
}

func highlightedCode(_ value: Any?, fallback: String) -> AttributedString {
    let runs = value as? [[String: Any]] ?? []
    if runs.isEmpty { return AttributedString(fallback) }
    var result = AttributedString()
    for run in runs {
        var piece = AttributedString(run["text"] as? String ?? "")
        if let hex = (run["color"] as? String) ?? (run["colour"] as? String), let colour = hexColor(hex) {
            piece.foregroundColor = colour
        }
        var intent: InlinePresentationIntent = []
        if run["bold"] as? Bool == true { intent.insert(.stronglyEmphasized) }
        if run["italic"] as? Bool == true { intent.insert(.emphasized) }
        if !intent.isEmpty { piece.inlinePresentationIntent = intent }
        result += piece
    }
    return result
}

struct NodeComposer: View {
    let node: UINode
    @State private var text = ""
    @State private var sent: [String] = []
    #if !os(tvOS)
    @State private var selection: TextSelection?
    @State private var targeted = false
    #endif

    var body: some View {
        let minH = CGFloat(node.double("min_height") ?? 44)
        let maxH = CGFloat(node.double("max_height") ?? 180)
        #if !os(tvOS)
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(node.string("placeholder") ?? "")
                    .foregroundStyle(.tertiary)
                    .padding(.top, 6)
                    .padding(.leading, 6)
                    .allowsHitTesting(false)
            }
            TextEditor(text: $text, selection: $selection)
                .font(.body)
                .scrollContentBackground(.hidden)
                .onKeyPress(.return, phases: .down) { press in
                    guard node.props["send_on_enter"] as? Bool ?? true else { return .ignored }
                    if press.modifiers.isEmpty {
                        if node.events.contains("send") { UIEvents(id: node.id).send("send", text) }
                        return .handled
                    }
                    insertNewline()
                    return .handled
                }
        }
        .frame(minHeight: minH, maxHeight: maxH)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(targeted ? Color.accentColor : Color.secondary.opacity(0.25), lineWidth: targeted ? 2 : 1)
        )
        .dropDestination(for: URL.self) { items, _ in
            guard node.events.contains("drop"), !items.isEmpty else { return false }
            UIEvents(id: node.id).send("drop", items.map(\.path))
            return true
        } isTargeted: { targeted = $0 }
        .onAppear { text = node.string("value") ?? "" }
        .onChange(of: node.string("value") ?? "") { _, value in received(value) }
        .onChange(of: text) { _, value in
            if node.events.contains("change"), value != (node.string("value") ?? ""), value != sent.last {
                sent.append(value)
                UIEvents(id: node.id).send("change", value)
            }
        }
        #else
        TextField(node.string("placeholder") ?? "", text: $text)
            .onAppear { text = node.string("value") ?? "" }
            .onChange(of: node.string("value") ?? "") { _, value in received(value) }
            .onChange(of: text) { _, value in
                if node.events.contains("change"), value != (node.string("value") ?? ""), value != sent.last {
                    sent.append(value)
                    UIEvents(id: node.id).send("change", value)
                }
            }
            .onSubmit { if node.events.contains("send") { UIEvents(id: node.id).send("send", text) } }
        #endif
    }

    private func received(_ value: String) {
        if let echoed = sent.firstIndex(of: value) {
            sent.removeFirst(echoed + 1)
        } else if value != text {
            sent.removeAll()
            text = value
        }
    }

    #if !os(tvOS)
    private func insertNewline() {
        guard let current = selection, case let .selection(range) = current.indices else {
            text += "\n"
            return
        }
        let offset = text.distance(from: text.startIndex, to: range.lowerBound)
        text.replaceSubrange(range, with: "\n")
        selection = TextSelection(insertionPoint: text.index(text.startIndex, offsetBy: offset + 1))
    }
    #endif
}

struct NodeShortcuts: View {
    let node: UINode

    var body: some View {
        #if !os(tvOS)
        let bindings = node.props["bindings"] as? [[String: Any]] ?? []
        ZStack {
            ForEach(Array(bindings.enumerated()), id: \.offset) { index, binding in
                if let key = keyEquivalent(binding["key"] as? String ?? "") {
                    Button(binding["title"] as? String ?? "") {
                        UIEvents(id: node.id).send("trigger", index)
                    }
                    .keyboardShortcut(key, modifiers: eventModifiers(binding["modifiers"] as? [String] ?? []))
                }
            }
        }
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
        #else
        EmptyView()
        #endif
    }

    #if !os(tvOS)
    private func keyEquivalent(_ raw: String) -> KeyEquivalent? {
        switch raw.lowercased() {
        case "escape", "esc": return .escape
        case "return", "enter": return .return
        case "tab": return .tab
        case "delete", "backspace": return .delete
        case "space": return .space
        case "up": return .upArrow
        case "down": return .downArrow
        case "left": return .leftArrow
        case "right": return .rightArrow
        default:
            guard let first = raw.first else { return nil }
            return KeyEquivalent(first)
        }
    }

    private func eventModifiers(_ list: [String]) -> EventModifiers {
        var result: EventModifiers = []
        for item in list {
            switch item.lowercased() {
            case "command", "cmd", "meta", "primary": result.insert(.command)
            case "control", "ctrl": result.insert(.control)
            case "option", "alt": result.insert(.option)
            case "shift": result.insert(.shift)
            default: break
            }
        }
        return result
    }
    #endif
}

struct NodeFileButton: View {
    let node: UINode
    #if os(iOS)
    @State private var importing = false
    #endif

    var body: some View {
        let base = Button { trigger() } label: {
            Label(node.string("title") ?? "Choose…", systemImage: symbol(node.string("icon") ?? "folder", node))
        }
        styled(base)
            .onChange(of: node.double("request") ?? 0) { previous, request in
                if request > previous { trigger() }
            }
            #if os(iOS)
            .fileImporter(
                isPresented: $importing,
                allowedContentTypes: allowedTypes,
                allowsMultipleSelection: node.bool("multiple")
            ) { result in
                switch result {
                case let .success(urls):
                    let paths = urls.map(\.path)
                    if node.bool("multiple") {
                        UIEvents(id: node.id).send("pick", paths)
                    } else if let first = paths.first {
                        UIEvents(id: node.id).send("pick", first)
                    }
                case .failure:
                    if node.events.contains("cancel") { UIEvents(id: node.id).send("cancel") }
                }
            }
            #endif
    }

    @ViewBuilder private func styled<V: View>(_ button: V) -> some View {
        switch node.string("style") {
        case "prominent": button.buttonStyle(.borderedProminent)
        case "bordered": button.buttonStyle(.bordered)
        case "plain": button.buttonStyle(.plain)
        case "icon": button.labelStyle(.iconOnly).buttonStyle(.borderless)
        default: button
        }
    }

    private var allowedTypes: [UTType] {
        if node.string("mode") == "folder" { return [.folder] }
        return resolvedContentTypes(node.props["types"] as? [String] ?? ["any"])
    }

    private func trigger() {
        #if os(macOS)
        let mode = node.string("mode") ?? "open"
        if mode == "save" {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = node.string("filename") ?? ""
            panel.canCreateDirectories = true
            panel.message = node.string("message") ?? ""
            let types = node.props["types"] as? [String] ?? []
            if !types.isEmpty && !types.contains("any") {
                panel.allowedContentTypes = resolvedContentTypes(types)
            }
            if panel.runModal() == .OK, let url = panel.url {
                UIEvents(id: node.id).send("pick", url.path)
            } else if node.events.contains("cancel") {
                UIEvents(id: node.id).send("cancel")
            }
        } else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = mode != "folder"
            panel.canChooseDirectories = mode == "folder"
            panel.canCreateDirectories = mode == "folder"
            panel.allowsMultipleSelection = node.bool("multiple")
            panel.message = node.string("message") ?? ""
            if mode != "folder" { panel.allowedContentTypes = allowedTypes }
            if panel.runModal() == .OK {
                let paths = panel.urls.map(\.path)
                if node.bool("multiple") {
                    UIEvents(id: node.id).send("pick", paths)
                } else if let first = paths.first {
                    UIEvents(id: node.id).send("pick", first)
                }
            } else if node.events.contains("cancel") {
                UIEvents(id: node.id).send("cancel")
            }
        }
        #elseif os(iOS)
        importing = true
        #endif
    }
}

struct NodeCopyButton: View {
    let node: UINode
    @State private var copied = false

    var body: some View {
        let title = copied ? (node.string("copied_title") ?? "Copied") : (node.string("title") ?? "Copy")
        let iconName = copied ? "checkmark" : symbol(node.string("icon") ?? "copy", node)
        let base = Button {
            let text = node.string("text") ?? ""
            copyToClipboard(text)
            copied = true
            if node.events.contains("copy") { UIEvents(id: node.id).send("copy", text) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
        } label: {
            Label(title, systemImage: iconName)
        }
        switch node.string("style") {
        case "prominent": base.buttonStyle(.borderedProminent)
        case "bordered": base.buttonStyle(.bordered)
        case "plain": base.buttonStyle(.plain)
        case "icon": base.labelStyle(.iconOnly).buttonStyle(.borderless)
        default: base.buttonStyle(.borderless)
        }
    }
}
