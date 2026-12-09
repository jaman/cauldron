import Darwin
import Foundation
import Network

final class BonjourBridge: NSObject, NetServiceDelegate {
    static let shared = BonjourBridge()

    private let queue = DispatchQueue(label: "cauldron.bonjour")
    private var publishedService: NetService?
    private var advertiseId: String?

    private var browser: NWBrowser?
    private var browseId: String?
    private var resolving: [String: NetService] = [:]
    private var resolved: [String: [String: Any]] = [:]

    func advertise(_ id: String, service type: String, name: String, port: Int, txt: [String: String]) {
        stopAdvertise()
        let normalizedType = normalizeType(type)
        let netService = NetService(domain: "", type: normalizedType, name: name, port: Int32(port))
        let record = txt.reduce(into: [String: Data]()) { acc, pair in
            acc[pair.key] = Data(pair.value.utf8)
        }
        netService.setTXTRecord(NetService.data(fromTXTRecord: record))
        netService.delegate = self
        self.advertiseId = id
        self.publishedService = netService
        netService.publish()
    }

    func browse(_ id: String, service: String) {
        stopBrowse()
        self.browseId = id
        let descriptor = NWBrowser.Descriptor.bonjour(type: service, domain: nil)
        let browser = NWBrowser(for: descriptor, using: .tcp)

        browser.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                DispatchQueue.main.async {
                    guard let self, self.browseId == id else { return }
                    answerRequest(id, "error", "failed")
                }
            }
        }

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            let discovered: [(key: String, name: String, type: String, domain: String)] = results.compactMap { result in
                guard case .service(let name, let type, let domain, _) = result.endpoint else { return nil }
                return (key: "\(name)|\(type)|\(domain)", name: name, type: type, domain: domain)
            }
            DispatchQueue.main.async {
                self?.syncDiscovered(id: id, discovered: discovered)
            }
        }

        browser.start(queue: queue)
        self.browser = browser
    }

    func stop() {
        stopAdvertise()
        stopBrowse()
    }

    func netServiceDidPublish(_ sender: NetService) {
        guard sender === publishedService, let id = advertiseId else { return }
        answerRequest(id, "ok", ["name": sender.name, "service": sender.type, "port": sender.port])
    }

    func netService(_ sender: NetService, didNotPublish errorDict: [String: NSNumber]) {
        guard sender === publishedService, let id = advertiseId else { return }
        answerRequest(id, "error", "failed")
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        guard let key = resolvingKey(for: sender) else { return }
        resolving.removeValue(forKey: key)

        let host = bestHost(for: sender)
        let port = sender.port
        guard let host, !host.isEmpty, port > 0 else { return }

        var entry: [String: Any] = [
            "name": sender.name,
            "service": sender.type,
            "domain": sender.domain,
            "host": host,
            "port": port
        ]
        let txt = decodeTXT(sender.txtRecordData())
        if !txt.isEmpty {
            entry["txt"] = txt
        }

        resolved[key] = entry
        emitResolvedServices()
    }

    func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        if let key = resolvingKey(for: sender) {
            resolving.removeValue(forKey: key)
        }
    }

    private func syncDiscovered(
        id: String,
        discovered: [(key: String, name: String, type: String, domain: String)]
    ) {
        guard browseId == id else { return }

        let activeKeys = Set(discovered.map(\.key))
        var removedAny = false

        for key in Array(resolving.keys) where !activeKeys.contains(key) {
            resolving[key]?.stop()
            resolving.removeValue(forKey: key)
        }

        for key in Array(resolved.keys) where !activeKeys.contains(key) {
            resolved.removeValue(forKey: key)
            removedAny = true
        }

        for item in discovered where resolved[item.key] == nil && resolving[item.key] == nil {
            let resolver = NetService(
                domain: item.domain,
                type: normalizeType(item.type),
                name: item.name
            )
            resolver.delegate = self
            resolving[item.key] = resolver
            resolver.resolve(withTimeout: 5.0)
        }

        if removedAny {
            emitResolvedServices()
        }
    }

    private func emitResolvedServices() {
        guard let id = browseId else { return }
        let list = resolved.values.sorted { lhs, rhs in
            let lName = lhs["name"] as? String ?? ""
            let rName = rhs["name"] as? String ?? ""
            return lName.localizedCaseInsensitiveCompare(rName) == .orderedAscending
        }
        answerRequest(id, "ok", ["services": list])
    }

    private func resolvingKey(for sender: NetService) -> String? {
        resolving.first { $0.value === sender }?.key
    }

    private func stopAdvertise() {
        publishedService?.stop()
        publishedService = nil
        advertiseId = nil
    }

    private func stopBrowse() {
        browser?.cancel()
        browser = nil
        browseId = nil
        for resolver in resolving.values {
            resolver.stop()
        }
        resolving.removeAll()
        resolved.removeAll()
    }

    private func normalizeType(_ type: String) -> String {
        type.hasSuffix(".") ? type : type + "."
    }

    private func bestHost(for service: NetService) -> String? {
        var ipv4: String?
        var ipv6: String?
        var linkLocalIpv6: String?

        for data in service.addresses ?? [] {
            data.withUnsafeBytes { raw in
                guard let base = raw.baseAddress, raw.count >= MemoryLayout<sockaddr>.size else { return }
                let sa = base.assumingMemoryBound(to: sockaddr.self)
                let family = Int32(sa.pointee.sa_family)
                guard family == AF_INET || family == AF_INET6 else { return }

                var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                let rc = getnameinfo(
                    sa,
                    socklen_t(raw.count),
                    &hostBuffer,
                    socklen_t(hostBuffer.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                )
                guard rc == 0 else { return }
                let numeric = String(cString: hostBuffer)
                if family == AF_INET {
                    if ipv4 == nil { ipv4 = numeric }
                } else if numeric.hasPrefix("fe80:") {
                    if linkLocalIpv6 == nil { linkLocalIpv6 = numeric }
                } else if ipv6 == nil {
                    ipv6 = numeric
                }
            }
        }

        if let ipv4 { return ipv4 }
        if let ipv6 { return ipv6 }
        if let linkLocalIpv6 { return linkLocalIpv6 }

        if let hostName = service.hostName, !hostName.isEmpty {
            return hostName.hasSuffix(".") ? String(hostName.dropLast()) : hostName
        }
        return nil
    }

    private func decodeTXT(_ data: Data?) -> [String: String] {
        guard let data else { return [:] }
        let raw = NetService.dictionary(fromTXTRecord: data)
        var out: [String: String] = [:]
        for (key, value) in raw {
            if let text = String(data: value, encoding: .utf8) {
                out[key] = text
            }
        }
        return out
    }
}
