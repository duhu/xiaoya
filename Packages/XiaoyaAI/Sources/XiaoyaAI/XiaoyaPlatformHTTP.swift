import Foundation
import Network

/// Shared by the desktop and the sandboxed exam helper. Pairing still validates
/// the address and requires confirmation before accepting a remote HTTP URL.
public enum XiaoyaPlatformHTTP {
    public static func isTailscaleHTTP(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "http",
              let host = url.host, let address = IPv4Address(host) else { return false }
        let bytes = address.rawValue
        return bytes[0] == 100 && (64...127).contains(bytes[1])
    }

    /// Use only for a session bound to a single service with redirects disabled.
    public static func ephemeralConfiguration(for url: URL?) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        if isTailscaleHTTP(url) { configuration.connectionProxyDictionary = [:] }
        return configuration
    }
}
