import Foundation

/// When to try a download again and how long to wait first. Kept here so the
/// rules are tested without a network.
public struct RetryPolicy: Sendable {
    public var maxAttempts: Int
    public var firstDelay: Duration
    public var maxDelay: Duration

    public init(maxAttempts: Int = 5, firstDelay: Duration = .milliseconds(500), maxDelay: Duration = .seconds(8)) {
        self.maxAttempts = maxAttempts
        self.firstDelay = firstDelay
        self.maxDelay = maxDelay
    }

    /// Wait before attempt `attempt` (1 is the first retry): doubles each time, capped.
    public func delay(beforeRetry attempt: Int) -> Duration {
        let factor = 1 << min(max(attempt - 1, 0), 16)
        return min(firstDelay * factor, maxDelay)
    }

    /// Server trouble and rate limits are worth another try; a missing song or
    /// a bad password isn't.
    public static func isRetryable(statusCode: Int) -> Bool {
        statusCode == 408 || statusCode == 429 || (500..<600).contains(statusCode)
    }

    /// Dropped connections, timeouts and lost Wi-Fi are worth another try.
    public static func isRetryable(_ error: any Error) -> Bool {
        if let error = error as? SubsonicError, case .http(let code) = error { return isRetryable(statusCode: code) }
        guard let error = error as? URLError else { return false }
        switch error.code {
        case .timedOut, .networkConnectionLost, .notConnectedToInternet, .cannotConnectToHost,
             .cannotFindHost, .dnsLookupFailed, .secureConnectionFailed, .resourceUnavailable,
             .internationalRoamingOff, .dataNotAllowed, .backgroundSessionWasDisconnected:
            return true
        default:
            return false
        }
    }
}

/// Whether the device plays a file at its own sample rate or resamples it,
/// for the readout under the quality badge.
public struct OutputMatch: Equatable, Sendable {
    public let fileRate: Double
    public let deviceRate: Double

    public init(fileRate: Double, deviceRate: Double) {
        self.fileRate = fileRate
        self.deviceRate = deviceRate
    }

    public var isNative: Bool { abs(fileRate - deviceRate) < 1 }

    /// "Plays at 96 kHz, untouched" or "Device plays at 48 kHz".
    public var label: String {
        isNative
            ? "Plays at \(Self.kilohertz(deviceRate)) kHz, untouched"
            : "Device plays at \(Self.kilohertz(deviceRate)) kHz"
    }

    /// "96", "44.1".
    public static func kilohertz(_ hertz: Double) -> String {
        let khz = (hertz / 100).rounded() / 10
        return khz.rounded() == khz ? String(Int(khz)) : String(format: "%.1f", khz)
    }
}
