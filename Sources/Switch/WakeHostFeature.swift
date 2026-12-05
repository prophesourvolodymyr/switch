import DeckHostKit
import Darwin
import Foundation
import SwitchinToshCore

struct WakeInterface: Equatable {
    let name: String
    let mac: String
    let broadcast: String
}

enum WakeInterfaceReader {
    static func read() -> [WakeInterface] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        var macs: [String: String] = [:]
        var broadcasts: [String: String] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let current = cursor {
            let entry = current.pointee
            cursor = entry.ifa_next
            let flags = Int32(entry.ifa_flags)
            guard flags & IFF_UP != 0,
                  flags & IFF_LOOPBACK == 0,
                  flags & IFF_BROADCAST != 0,
                  let address = entry.ifa_addr else { continue }
            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") else { continue }
            switch Int32(address.pointee.sa_family) {
            case AF_LINK:
                if let mac = macString(from: address) { macs[name] = mac }
            case AF_INET:
                if let destination = entry.ifa_dstaddr, let text = ipv4String(from: destination) {
                    broadcasts[name] = text
                }
            default:
                break
            }
        }
        return macs.keys.sorted().compactMap { name in
            guard let mac = macs[name], let broadcast = broadcasts[name] else { return nil }
            return WakeInterface(name: name, mac: mac, broadcast: broadcast)
        }
    }

    private static func macString(from address: UnsafeMutablePointer<sockaddr>) -> String? {
        address.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { link in
            guard link.pointee.sdl_alen == 6,
                  let dataOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data) else { return nil }
            let base = UnsafeRawPointer(link).advanced(by: dataOffset + Int(link.pointee.sdl_nlen))
            let bytes = (0..<6).map { base.load(fromByteOffset: $0, as: UInt8.self) }
            guard bytes.contains(where: { $0 != 0 }) else { return nil }
            return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
        }
    }

    private static func ipv4String(from address: UnsafeMutablePointer<sockaddr>) -> String? {
        guard Int32(address.pointee.sa_family) == AF_INET else { return nil }
        return address.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { socket in
            var value = socket.pointee.sin_addr
            var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            guard inet_ntop(AF_INET, &value, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
            return String(cString: buffer)
        }
    }
}

@MainActor
final class WakeHostFeature: HostFeature {
    let info = HostFeatureInfo(
        id: "wake",
        title: "Wake",
        explanation: "Shares this Mac's network address so a paired iPhone can wake it from sleep.",
        risk: .low,
        permission: nil,
        actions: ["info"]
    )

    private let interfaces: () -> [WakeInterface]

    init(interfaces: @escaping () -> [WakeInterface] = { WakeInterfaceReader.read() }) {
        self.interfaces = interfaces
    }

    func perform(action: String, input: JSONValue) async throws -> JSONValue {
        guard action == "info" else { throw CoreError(code: .invalidInput) }
        let entries: [JSONValue] = interfaces().prefix(4).map {
            .object([
                "name": .string($0.name),
                "mac": .string($0.mac),
                "broadcast": .string($0.broadcast)
            ])
        }
        return .object(["interfaces": .array(entries)])
    }
}
