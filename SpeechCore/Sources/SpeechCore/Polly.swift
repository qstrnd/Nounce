import CryptoKit
import Foundation

public struct AWSCredentials: Codable, Sendable, Equatable {
    public var accessKeyID: String
    public var secretAccessKey: String
    public var region: String

    public init(accessKeyID: String = "", secretAccessKey: String = "", region: String = "us-east-1") {
        self.accessKeyID = accessKeyID
        self.secretAccessKey = secretAccessKey
        self.region = region
    }

    public var isComplete: Bool { !accessKeyID.isEmpty && !secretAccessKey.isEmpty && !region.isEmpty }
}

public struct PollyVoice: Sendable, Hashable, Identifiable {
    public let id: String
    public let accent: String

    /// English (US) and English (British) voices that have a generative version.
    public static let all: [PollyVoice] =
        ["Ruth", "Danielle", "Joanna", "Salli", "Tiffany", "Matthew", "Stephen", "Nate", "Kenneth"]
            .map { PollyVoice(id: $0, accent: "American") }
        + ["Amy", "Brian"].map { PollyVoice(id: $0, accent: "British") }
}

public enum Polly {
    /// Returns MP3 data spoken by a generative voice.
    public static func synthesize(_ text: String, voice: PollyVoice,
                                  credentials: AWSCredentials) async throws -> Data {
        guard let url = URL(string: "https://polly.\(credentials.region).amazonaws.com/v1/speech")
        else { throw SpeechError.service("The AWS region is not valid.") }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode([
            "Engine": "generative", "OutputFormat": "mp3", "SampleRate": "24000",
            "TextType": "text", "VoiceId": voice.id, "Text": text,
        ])
        AWSSigner.sign(&request, credentials: credentials, service: "polly", date: .now)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            struct Failure: Decodable { let message: String?; let Message: String? }
            let failure = try? JSONDecoder().decode(Failure.self, from: data)
            let detail = failure?.message ?? failure?.Message ?? "no details given"
            throw SpeechError.service("Amazon Polly: \(detail)")
        }
        return data
    }
}

/// AWS Signature Version 4, for requests without a query string.
enum AWSSigner {
    static func sign(_ request: inout URLRequest, credentials: AWSCredentials, service: String, date: Date) {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let timestamp = formatter.string(from: date), day = String(timestamp.prefix(8))

        var headers = ["host": request.url?.host() ?? "", "x-amz-date": timestamp]
        if let type = request.value(forHTTPHeaderField: "Content-Type") { headers["content-type"] = type }
        let names = headers.keys.sorted()
        let signedHeaders = names.joined(separator: ";")
        let path = request.url?.path() ?? ""

        let canonical = [
            request.httpMethod ?? "GET", path.isEmpty ? "/" : path, "",
            names.map { "\($0):\(headers[$0]!)\n" }.joined(), signedHeaders,
            hex(SHA256.hash(data: request.httpBody ?? Data())),
        ].joined(separator: "\n")
        let scope = "\(day)/\(credentials.region)/\(service)/aws4_request"
        let toSign = ["AWS4-HMAC-SHA256", timestamp, scope, hex(SHA256.hash(data: Data(canonical.utf8)))]
            .joined(separator: "\n")

        let key = [day, credentials.region, service, "aws4_request"]
            .reduce(Data("AWS4\(credentials.secretAccessKey)".utf8)) { hmac($1, key: $0) }
        let signature = hex(hmac(toSign, key: key))

        request.setValue(timestamp, forHTTPHeaderField: "X-Amz-Date")
        request.setValue("AWS4-HMAC-SHA256 Credential=\(credentials.accessKeyID)/\(scope), "
            + "SignedHeaders=\(signedHeaders), Signature=\(signature)", forHTTPHeaderField: "Authorization")
    }

    private static func hmac(_ text: String, key: Data) -> Data {
        Data(HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: SymmetricKey(data: key)))
    }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
}
