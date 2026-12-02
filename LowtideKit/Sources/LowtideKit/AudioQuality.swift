import Foundation

/// A plain description of a file's audio quality, for the badge under the
/// Now Playing title ("Hi-Res Lossless · 24-bit/96 kHz").
public struct AudioQuality: Hashable, Sendable {
    public enum Tier: String, Sendable {
        case hiResLossless = "Hi-Res Lossless"
        case lossless = "Lossless"
        case lossy = "Compressed"
        case unknown = ""
    }

    public let tier: Tier
    public let bitDepth: Int?
    public let sampleRate: Int?
    public let bitRate: Int?
    public let format: String?

    static let losslessFormats: Set<String> = ["flac", "alac", "wav", "aiff", "aif", "ape", "wv", "dsf", "dff"]

    public init(song: Song) {
        let suffix = song.suffix?.lowercased()
        // .m4a can be ALAC or AAC; the content type tells them apart.
        let isALAC = song.contentType?.lowercased().contains("alac") == true
        let lossless = suffix.map { Self.losslessFormats.contains($0) } == true || isALAC
        format = isALAC ? "ALAC" : suffix?.uppercased()
        bitDepth = song.bitDepth.flatMap { $0 > 0 ? $0 : nil }
        sampleRate = song.samplingRate.flatMap { $0 > 0 ? $0 : nil }
        bitRate = song.bitRate
        if lossless {
            let hiRes = (bitDepth ?? 16) > 16 || (sampleRate ?? 44_100) > 48_000
            tier = hiRes ? .hiResLossless : .lossless
        } else if suffix != nil {
            tier = .lossy
        } else {
            tier = .unknown
        }
    }

    /// "24-bit/96 kHz", "16-bit/44.1 kHz", or "320 kbps" for compressed files.
    public var detail: String? {
        if tier == .lossy || tier == .unknown {
            return bitRate.map { "\($0) kbps" }
        }
        guard let rate = sampleRate else { return bitDepth.map { "\($0)-bit" } }
        let khz = Double(rate) / 1000
        let rateText = khz.rounded() == khz ? String(Int(khz)) : String(format: "%.1f", khz)
        if let depth = bitDepth { return "\(depth)-bit/\(rateText) kHz" }
        return "\(rateText) kHz"
    }

    public var label: String {
        [tier.rawValue, detail ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
