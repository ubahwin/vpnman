import Foundation
import Network

enum IPService: String, CaseIterable, Sendable {
    case yandex = "Яндекс.Интернетометр"
    case twoIP = "2ip.io"

    private var endpoint: URL {
        switch self {
        case .yandex: URL(string: "https://yandex.ru/internet/")!
        case .twoIP: URL(string: "https://api.2ip.io/")!
        }
    }

    func requestAddress(completion: @escaping @Sendable (Result<String, Error>) -> Void) {
        // A fresh session avoids reusing a connection from before a VPN switch.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration)
        session.dataTask(with: endpoint) { data, response, error in
            completion(Result {
                if let error { throw error }
                guard let data, let response else { throw URLError(.badServerResponse) }
                return try parse(data, response: response)
            })
        }.resume()
        session.finishTasksAndInvalidate()
    }

    private func parse(_ data: Data, response: URLResponse) throws -> String {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }

        let addresses: [String]
        switch self {
        case .yandex:
            // Use the address displayed on the page. The separate IPv4 endpoint can return loopback.
            let html = String(decoding: data, as: UTF8.self)
            let field = #/data-title="ipv[46]"[^>]*>.*?class="general-info__parameter-value">\s*([^<]+)</#
            addresses = html.components(separatedBy: "</li>").compactMap { row in
                row.firstMatch(of: field)?.1.trimmingCharacters(in: .whitespacesAndNewlines)
            }
        case .twoIP:
            addresses = [try JSONDecoder().decode(Geolocation.self, from: data).ip]
        }

        guard let address = addresses.first(where: isUsableAddress) else {
            throw URLError(.cannotParseResponse)
        }
        return address
    }

    private func isUsableAddress(_ value: String) -> Bool {
        let ipv6 = IPv6Address(value)
        if let ipv4 = IPv4Address(value) ?? ipv6?.asIPv4 {
            // Reject the full loopback range, including addresses other than 127.0.0.1.
            return ipv4 != .any && ipv4.rawValue.first != 127 && !ipv4.isLinkLocal && !ipv4.isMulticast
        }
        guard let ipv6 else { return false }
        return ipv6 != .any && !ipv6.isLoopback && !ipv6.isLinkLocal && !ipv6.isMulticast
    }

    private struct Geolocation: Decodable {
        let ip: String
    }
}
