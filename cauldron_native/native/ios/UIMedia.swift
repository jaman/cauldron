import AVFoundation
import AVKit
import SwiftUI

func mediaURL(_ source: String) -> URL? {
    if source.hasPrefix("http://") || source.hasPrefix("https://") { return URL(string: source) }
    return URL(fileURLWithPath: source)
}

struct NodeVideo: View {
    let node: UINode
    @State private var player: AVPlayer?
    @State private var source: String?

    var body: some View {
        VideoController(player: player, controls: node.props["controls"] as? Bool ?? true)
            .aspectRatio(16 / 9, contentMode: .fit)
            .onAppear(perform: load)
            .onChange(of: node.string("source")) { load() }
            .onChange(of: node.bool("muted")) { player?.isMuted = node.bool("muted") }
            .onDisappear { player?.pause() }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
                guard let item = note.object as? AVPlayerItem, item === player?.currentItem else { return }
                ended()
            }
    }

    private func load() {
        let wanted = node.string("source") ?? ""
        guard wanted != source, let url = mediaURL(wanted) else { return }
        source = wanted
        let created = AVPlayer(url: url)
        created.isMuted = node.bool("muted")
        if node.bool("autoplay") { created.play() }
        player = created
    }

    private func ended() {
        if node.events.contains("end") { UIEvents(id: node.id).send("end") }
        guard node.bool("loop"), let player else { return }
        player.seek(to: .zero)
        player.play()
    }
}

struct NodeCameraPreview: View {
    let node: UINode
    @Environment(\.scenePhase) private var phase
    @State private var granted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized

    var body: some View {
        Group {
            if granted {
                CameraLayer(front: node.string("facing") == "front")
            } else {
                ContentUnavailableView("No access to the camera", systemImage: "camera")
            }
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .onChange(of: phase) { granted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized }
        .onReceive(NotificationCenter.default.publisher(for: .cauldronPermissionsChanged)) { _ in
            granted = AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        }
    }
}

struct AlphaCheckerboard: View {
    let squareSize: CGFloat = 10

    var body: some View {
        Canvas { context, size in
            let cols = Int(ceil(size.width / squareSize))
            let rows = Int(ceil(size.height / squareSize))
            let light = Color.white.opacity(0.88)
            let dark = Color.gray.opacity(0.32)
            for row in 0..<rows {
                for col in 0..<cols {
                    let rect = CGRect(x: CGFloat(col) * squareSize, y: CGFloat(row) * squareSize, width: squareSize, height: squareSize)
                    context.fill(Path(rect), with: .color((row + col).isMultiple(of: 2) ? light : dark))
                }
            }
        }
    }
}

struct WorkbenchImage: View {
    let source: String?
    let asset: String?

    var body: some View {
        if let asset, !asset.isEmpty {
            Image(asset).resizable().aspectRatio(contentMode: .fit)
        } else if let source, (source.hasPrefix("http://") || source.hasPrefix("https://")), let url = URL(string: source) {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable().aspectRatio(contentMode: .fit)
                } else if phase.error != nil {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
        } else if let source, !source.isEmpty, let picture = localImage(source) {
            picture.resizable().aspectRatio(contentMode: .fit)
        } else {
            Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
        }
    }
}

struct NodeImageViewer: View {
    let node: UINode
    @State private var scale: CGFloat = 1.0
    @State private var lastScale: CGFloat = 1.0
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var alphaGrid = false
    @State private var split: Double = 0.5

    private var minZoom: CGFloat { CGFloat(node.double("min_zoom") ?? 0.25) }
    private var maxZoom: CGFloat { CGFloat(node.double("max_zoom") ?? 8.0) }
    private var hasCompare: Bool {
        (node.string("compare_source")?.isEmpty == false) || (node.string("compare_asset")?.isEmpty == false)
    }

    var body: some View {
        VStack(spacing: 0) {
            if node.props["controls"] as? Bool ?? true {
                toolbar
                Divider()
            }
            canvas
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            if let caption = node.string("caption"), !caption.isEmpty {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
            }
        }
        .onAppear { syncFromNode() }
        .onChange(of: node.bool("alpha_grid")) { _, value in alphaGrid = value }
        .onChange(of: node.double("split") ?? 0.5) { _, value in split = min(1, max(0, value)) }
        .onChange(of: node.double("zoom")) { _, value in
            if let value {
                scale = CGFloat(value)
                lastScale = scale
            }
        }
    }

    private func syncFromNode() {
        alphaGrid = node.bool("alpha_grid")
        split = min(1, max(0, node.double("split") ?? 0.5))
        if let z = node.double("zoom") {
            scale = CGFloat(z)
            lastScale = scale
        } else {
            scale = 1.0
            lastScale = 1.0
        }
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            zoomButton("Fit", target: 1.0, action: "fit")
            zoomButton("100%", target: 1.0, action: "100%")
            zoomButton("200%", target: 2.0, action: "200%")
            Divider().frame(height: 16)
            Button {
                alphaGrid.toggle()
                if node.events.contains("action") { UIEvents(id: node.id).send("action", "toggle_alpha") }
            } label: {
                Label("Alpha", systemImage: alphaGrid ? "checkerboard.rectangle" : "square")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .tint(alphaGrid ? .accentColor : .secondary)
            Spacer()
            if node.events.contains("action") {
                Button { UIEvents(id: node.id).send("action", "copy") } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                Button { UIEvents(id: node.id).send("action", "save") } label: {
                    Image(systemName: "square.and.arrow.down")
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(secondaryBackgroundColor)
    }

    private func zoomButton(_ title: String, target: CGFloat, action: String) -> some View {
        Button(title) {
            scale = target
            lastScale = target
            offset = .zero
            lastOffset = .zero
            if node.events.contains("zoom") { UIEvents(id: node.id).send("zoom", Double(target)) }
            if node.events.contains("action") { UIEvents(id: node.id).send("action", action) }
        }
        .font(.caption)
        .buttonStyle(.bordered)
    }

    private var canvas: some View {
        GeometryReader { geo in
            ZStack {
                if alphaGrid {
                    AlphaCheckerboard()
                } else {
                    Color.black.opacity(0.06)
                }
                if hasCompare {
                    CompareWipeLayer(
                        beforeSource: node.string("source"),
                        beforeAsset: node.string("asset"),
                        afterSource: node.string("compare_source"),
                        afterAsset: node.string("compare_asset"),
                        beforeLabel: node.string("before_label"),
                        afterLabel: node.string("after_label"),
                        split: $split,
                        onSplit: { value in
                            if node.events.contains("split") { UIEvents(id: node.id).send("split", value) }
                        }
                    )
                    .scaleEffect(scale)
                    .offset(offset)
                } else {
                    WorkbenchImage(source: node.string("source"), asset: node.string("asset"))
                        .frame(maxWidth: geo.size.width, maxHeight: geo.size.height)
                        .scaleEffect(scale)
                        .offset(offset)
                }
            }
            .contentShape(Rectangle())
            #if !os(tvOS)
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        scale = min(maxZoom, max(minZoom, lastScale * value.magnification))
                    }
                    .onEnded { _ in
                        lastScale = scale
                        if node.events.contains("zoom") { UIEvents(id: node.id).send("zoom", Double(scale)) }
                    }
            )
            .simultaneousGesture(
                DragGesture()
                    .onChanged { value in
                        guard scale > 1.01, !hasCompare else { return }
                        offset = CGSize(
                            width: lastOffset.width + value.translation.width,
                            height: lastOffset.height + value.translation.height
                        )
                    }
                    .onEnded { _ in lastOffset = offset }
            )
            #endif
        }
    }
}

struct NodeCompareView: View {
    let node: UINode
    @State private var split: Double = 0.5
    @State private var alphaGrid = false
    @State private var scale: CGFloat = 1.0

    var body: some View {
        VStack(spacing: 0) {
            if node.props["controls"] as? Bool ?? true {
                HStack(spacing: 8) {
                    Text(node.string("before_label") ?? "Before").font(.caption.weight(.semibold))
                    #if !os(tvOS)
                    Slider(value: Binding(
                        get: { split },
                        set: { value in
                            split = value
                            if node.events.contains("split") { UIEvents(id: node.id).send("split", value) }
                        }
                    ), in: 0...1)
                    #endif
                    Text(node.string("after_label") ?? "After").font(.caption.weight(.semibold))
                    Button {
                        alphaGrid.toggle()
                        if node.events.contains("action") { UIEvents(id: node.id).send("action", "toggle_alpha") }
                    } label: {
                        Image(systemName: alphaGrid ? "checkerboard.rectangle" : "square")
                    }
                    .buttonStyle(.borderless)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(secondaryBackgroundColor)
                Divider()
            }
            ZStack {
                if alphaGrid { AlphaCheckerboard() } else { Color.black.opacity(0.06) }
                CompareWipeLayer(
                    beforeSource: node.string("before_source"),
                    beforeAsset: node.string("before_asset"),
                    afterSource: node.string("after_source"),
                    afterAsset: node.string("after_asset"),
                    beforeLabel: node.string("before_label"),
                    afterLabel: node.string("after_label"),
                    split: $split,
                    onSplit: { value in
                        if node.events.contains("split") { UIEvents(id: node.id).send("split", value) }
                    }
                )
                .scaleEffect(scale)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
        }
        .onAppear {
            split = min(1, max(0, node.double("split") ?? 0.5))
            alphaGrid = node.bool("alpha_grid")
            scale = CGFloat(node.double("zoom") ?? 1.0)
        }
        .onChange(of: node.double("split") ?? 0.5) { _, value in split = min(1, max(0, value)) }
        .onChange(of: node.bool("alpha_grid")) { _, value in alphaGrid = value }
    }
}

struct CompareWipeLayer: View {
    let beforeSource: String?
    let beforeAsset: String?
    let afterSource: String?
    let afterAsset: String?
    let beforeLabel: String?
    let afterLabel: String?
    @Binding var split: Double
    let onSplit: (Double) -> Void

    var body: some View {
        GeometryReader { geo in
            let dividerX = geo.size.width * CGFloat(min(1, max(0, split)))
            ZStack {
                WorkbenchImage(source: afterSource, asset: afterAsset)
                    .frame(width: geo.size.width, height: geo.size.height)
                WorkbenchImage(source: beforeSource, asset: beforeAsset)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .mask(alignment: .leading) {
                        Rectangle().frame(width: dividerX)
                    }
                Rectangle()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 2, height: geo.size.height)
                    .position(x: dividerX, y: geo.size.height / 2)
                Circle()
                    .fill(Color.white)
                    .frame(width: 24, height: 24)
                    .shadow(radius: 3)
                    .overlay(Image(systemName: "arrow.left.and.right").font(.system(size: 10, weight: .bold)).foregroundStyle(.black))
                    .position(x: dividerX, y: geo.size.height / 2)
                HStack {
                    if let beforeLabel, !beforeLabel.isEmpty {
                        Text(beforeLabel)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    Spacer()
                    if let afterLabel, !afterLabel.isEmpty {
                        Text(afterLabel)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                }
                .padding(8)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .contentShape(Rectangle())
            #if !os(tvOS)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard geo.size.width > 0 else { return }
                        let fraction = min(1.0, max(0.0, Double(value.location.x / geo.size.width)))
                        split = fraction
                        onSplit(fraction)
                    }
            )
            #endif
        }
    }
}

struct NodeAudioPlayer: View {
    let node: UINode
    @State private var player: AVPlayer?
    @State private var loadedSource: String?
    @State private var isPlaying = false
    @State private var currentTime: Double = 0
    @State private var totalDuration: Double = 0
    @State private var timeObserver: Any?

    private var peaks: [Double] {
        (node.props["peaks"] as? [NSNumber] ?? []).map(\.doubleValue)
    }

    private var markers: [[String: Any]] {
        node.props["markers"] as? [[String: Any]] ?? []
    }

    var body: some View {
        let duration = max(totalDuration, node.double("duration") ?? 0, 0.001)
        let progress = min(1.0, max(0.0, currentTime / duration))
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Button {
                    togglePlayback()
                } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.plain)
                if let title = node.string("title"), !title.isEmpty {
                    Text(title).font(.subheadline.weight(.medium)).lineLimit(1)
                }
                Spacer()
                Text("\(formatAudioTime(currentTime)) / \(formatAudioTime(max(totalDuration, node.double("duration") ?? 0)))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            waveformView(progress: progress, duration: duration)
                .frame(height: 56)
            if !markers.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(markers.enumerated()), id: \.offset) { _, marker in
                            let start = (marker["start"] as? NSNumber)?.doubleValue ?? 0
                            let end = (marker["end"] as? NSNumber)?.doubleValue ?? start
                            let active = currentTime >= start && currentTime <= max(end, start + 0.05)
                            Button {
                                seek(to: start)
                            } label: {
                                Text(marker["label"] as? String ?? "")
                                    .font(.caption)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .background(active ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.1), in: RoundedRectangle(cornerRadius: 5))
                                    .foregroundStyle(active ? .primary : .secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 12))
        .onAppear {
            currentTime = node.double("position") ?? 0
            totalDuration = node.double("duration") ?? 0
            isPlaying = node.bool("playing")
            loadSource()
        }
        .onChange(of: node.string("source")) { loadSource() }
        .onChange(of: node.bool("playing")) { _, wanted in
            if wanted != isPlaying { applyPlayback(wanted) }
        }
        .onChange(of: node.double("position")) { _, pos in
            if let pos, abs(pos - currentTime) > 0.25 {
                currentTime = pos
                player?.seek(to: CMTime(seconds: pos, preferredTimescale: 600))
            }
        }
        .onDisappear { cleanupPlayer() }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
            guard let item = note.object as? AVPlayerItem, item === player?.currentItem else { return }
            if node.events.contains("end") { UIEvents(id: node.id).send("end") }
            if node.bool("loop") {
                seek(to: 0)
                player?.play()
            } else {
                isPlaying = false
            }
        }
    }

    private func waveformView(progress: Double, duration: Double) -> some View {
        GeometryReader { geo in
            let bars = peaks.isEmpty ? Array(repeating: 0.35, count: 48) : peaks
            Canvas { context, size in
                let count = max(1, bars.count)
                let step = size.width / CGFloat(count)
                let barWidth = max(2, step * 0.65)
                let midY = size.height / 2
                for (index, amp) in bars.enumerated() {
                    let fraction = Double(index) / Double(count)
                    let clamped = CGFloat(min(1.0, max(0.08, amp)))
                    let barHeight = clamped * size.height * 0.9
                    let x = CGFloat(index) * step + (step - barWidth) / 2
                    let rect = CGRect(x: x, y: midY - barHeight / 2, width: barWidth, height: barHeight)
                    let color: Color = fraction <= progress ? .accentColor : .secondary.opacity(0.35)
                    context.fill(Path(roundedRect: rect, cornerRadius: barWidth / 2), with: .color(color))
                }
                let headX = CGFloat(progress) * size.width
                context.fill(Path(CGRect(x: headX - 1, y: 0, width: 2, height: size.height)), with: .color(.primary.opacity(0.8)))
            }
            .contentShape(Rectangle())
            #if !os(tvOS)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard geo.size.width > 0 else { return }
                        let fraction = min(1.0, max(0.0, Double(value.location.x / geo.size.width)))
                        seek(to: fraction * duration)
                    }
            )
            #endif
        }
    }

    private func loadSource() {
        let wanted = node.string("source") ?? ""
        guard !wanted.isEmpty, wanted != loadedSource, let url = mediaURL(wanted) else { return }
        cleanupPlayer()
        loadedSource = wanted
        let created = AVPlayer(url: url)
        player = created
        let observer = created.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600), queue: .main) { time in
            let seconds = time.seconds
            guard seconds.isFinite else { return }
            currentTime = seconds
            if node.events.contains("progress") { UIEvents(id: node.id).send("progress", seconds) }
        }
        timeObserver = observer
        if let item = created.currentItem {
            Task { @MainActor in
                if let dur = try? await item.asset.load(.duration), dur.seconds.isFinite, dur.seconds > 0 {
                    totalDuration = dur.seconds
                }
            }
        }
        if isPlaying { created.play() }
    }

    private func togglePlayback() {
        applyPlayback(!isPlaying)
        if node.events.contains("toggle") { UIEvents(id: node.id).send("toggle", isPlaying) }
    }

    private func applyPlayback(_ play: Bool) {
        isPlaying = play
        if play { player?.play() } else { player?.pause() }
    }

    private func seek(to seconds: Double) {
        currentTime = seconds
        player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        if node.events.contains("seek") { UIEvents(id: node.id).send("seek", seconds) }
    }

    private func cleanupPlayer() {
        if let observer = timeObserver, let player {
            player.removeTimeObserver(observer)
        }
        timeObserver = nil
        player?.pause()
        player = nil
    }

    private func formatAudioTime(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded(.down)))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
