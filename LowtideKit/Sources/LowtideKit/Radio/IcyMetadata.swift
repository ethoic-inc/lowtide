import Foundation

/// Reads the song title a Shoutcast/Icecast station puts in its stream.
///
/// AVPlayer plays these streams but doesn't surface their in-band ICY metadata,
/// so Lowtide asks for it separately: open the stream with `Icy-MetaData: 1`,
/// skip `icy-metaint` audio bytes, read one metadata block, and hang up. That's
/// about one metaint of audio (8–16 KB) per check, not a second full stream.
public enum IcyMetadata {
    /// The longest audio run Lowtide will skip to reach a block (servers use 8–64 KB).
    static let maxMetaInt = 256 * 1024

    /// The raw `StreamTitle` from the station, or nil when it doesn't send one.
    /// Throws when the request fails or the host refuses it.
    public static func fetchTitle(from url: URL, session: URLSession = .shared, userAgent: String) async throws -> String? {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        let (bytes, response) = try await session.bytes(for: request)
        defer { bytes.task.cancel() }
        // A refusal (stream hosts often rate-limit new connections with 403) is a
        // failed check to retry later, not a sign the station has no titles.
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        guard let metaInt = (http.value(forHTTPHeaderField: "icy-metaint")).flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) })
        else { return nil }
        return try await firstTitle(in: bytes, metaInt: metaInt)
    }

    /// Skips `metaInt` audio bytes, then reads metadata blocks until one carries
    /// a title (stations often send empty blocks between changes; give up after a few).
    static func firstTitle<Bytes: AsyncSequence>(in bytes: Bytes, metaInt: Int, maxBlocks: Int = 3) async throws -> String?
    where Bytes.Element == UInt8 {
        guard metaInt > 0, metaInt <= maxMetaInt else { return nil }
        var iterator = bytes.makeAsyncIterator()
        for _ in 0..<maxBlocks {
            for _ in 0..<metaInt {
                guard try await iterator.next() != nil else { return nil }
            }
            guard let lengthByte = try await iterator.next() else { return nil }
            let length = Int(lengthByte) * 16
            var block = [UInt8]()
            block.reserveCapacity(length)
            while block.count < length {
                guard let byte = try await iterator.next() else { return nil }
                block.append(byte)
            }
            if length > 0, let title = streamTitle(in: block) { return title }
        }
        return nil
    }

    /// `StreamTitle='Artist - Song';StreamUrl='…';` → `Artist - Song`.
    static func streamTitle(in block: [UInt8]) -> String? {
        let trimmed = block.prefix { $0 != 0 }
        let text = String(decoding: trimmed, as: UTF8.self).contains("\u{FFFD}")
            ? String(data: Data(trimmed), encoding: .isoLatin1) ?? ""
            : String(decoding: trimmed, as: UTF8.self)
        guard let start = text.range(of: "StreamTitle='") else { return nil }
        let rest = text[start.upperBound...]
        // The title ends at `';`; a bare `'` can be an apostrophe inside it.
        let end = rest.range(of: "';")?.lowerBound ?? rest.lastIndex(of: "'") ?? rest.endIndex
        return String(rest[..<end])
    }
}
