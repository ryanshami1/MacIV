import CommonCrypto
import Foundation
import Network

/// How MacIV and i4 talk to each other: over the local network only, locked with a code that MacIV shows and the user types into i4 once.
enum Wire {
    static let service = "_maciv._tcp", port: UInt16 = 48204, refused = UInt32.max, most = 4 << 20, live = ":live"
    private static let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")

    struct File: Codable, Hashable { let path: String, size: Int, stamp: Int }
    /// What MacIV has to give.
    struct Listing: Codable { let name: String, files: [File] }
    /// Either the listing, when there is no path, what the running game tells, when the path is `live`, or a piece of a file. The stamp says which version of the file is meant.
    struct Ask: Codable { var path: String?, at = 0, size = 0, stamp = 0 }

    static func newCode() -> String { String((0..<8).map { _ in letters.randomElement()! }) }
    static func shown(_ c: String) -> String { c.count == 8 ? c.prefix(4) + " " + c.suffix(4) : c }
    static func clean(_ c: String) -> String { String(c.uppercased().map { $0 == "O" || $0 == "0" ? "Q" : $0 == "I" || $0 == "1" ? "L" : $0 }.filter { letters.contains($0) }.prefix(8)) }

    static func parameters(_ code: String) -> NWParameters {
        // Working the key out of the code takes a moment on purpose, so that trying out codes is slow.
        var key = [UInt8](repeating: 0, count: 32); let c = clean(code), salt = Array("MacIV and i4".utf8); _ = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), c, c.utf8.count, salt, salt.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200_000, &key, 32)
        let t = NWProtocolTLS.Options(), o = t.securityProtocolOptions, k = key.withUnsafeBytes { DispatchData(bytes: $0) }, id = Data("i4".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        sec_protocol_options_set_min_tls_protocol_version(o, .TLSv12); sec_protocol_options_set_max_tls_protocol_version(o, .TLSv12)
        sec_protocol_options_add_pre_shared_key(o, k as __DispatchData, id as __DispatchData); sec_protocol_options_append_tls_ciphersuite(o, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        let tcp = NWProtocolTCP.Options(); tcp.noDelay = true; tcp.enableKeepalive = true; tcp.keepaliveIdle = 10; tcp.connectionTimeout = 8; let p = NWParameters(tls: t, tcp: tcp); p.includePeerToPeer = false; return p
    }
    static func number(_ v: UInt32) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
    static func number(_ d: Data) -> UInt32 { d.reversed().reduce(0) { $0 << 8 | UInt32($1) } }
}
