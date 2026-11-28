import Foundation

public enum TranslationError: Error, LocalizedError, Equatable {
    case emptyInput
    case invalidURL
    case networkError(String)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Нет текста для перевода"
        case .invalidURL:
            return "Не удалось сформировать запрос"
        case .networkError(let message):
            return "Ошибка сети: \(message)"
        case .invalidResponse:
            return "Не удалось разобрать ответ переводчика"
        }
    }
}

private actor TranslationCache {
    private var storage: [String: String] = [:]
    private let maxEntries = 200

    func get(_ key: String) -> String? {
        storage[key]
    }

    func set(_ value: String, for key: String) {
        if storage.count >= maxEntries {
            storage.removeAll(keepingCapacity: true)
        }
        storage[key] = value
    }
}

/// Lightweight cookie-free client for Google Translate public endpoints with fallback and in-memory cache.
public struct GoogleTranslateService: Sendable {
    private static let userAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36"

    private let session: URLSession
    private let cache = TranslationCache()

    public init(session: URLSession? = nil) {
        if let session {
            self.session = session
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpShouldSetCookies = false
            config.httpCookieAcceptPolicy = .never
            config.httpCookieStorage = nil
            config.urlCache = nil
            config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            config.timeoutIntervalForRequest = 10
            config.timeoutIntervalForResource = 15
            self.session = URLSession(configuration: config)
        }
    }

    public static func buildURL(for text: String, targetLanguage: String = "ru") -> URL? {
        var components = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLanguage),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "q", value: text)
        ]
        return components?.url
    }

    public static func buildClients5URL(for text: String, targetLanguage: String = "ru") -> URL? {
        var components = URLComponents(string: "https://clients5.google.com/translate_a/t")
        components?.queryItems = [
            URLQueryItem(name: "client", value: "dict-chrome-ex"),
            URLQueryItem(name: "sl", value: "auto"),
            URLQueryItem(name: "tl", value: targetLanguage),
            URLQueryItem(name: "q", value: text)
        ]
        return components?.url
    }

    public static func parseResponse(_ data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            throw TranslationError.invalidResponse
        }

        var chunks: [String] = []
        chunks.reserveCapacity(segments.count)

        for item in segments {
            if let segment = item as? [Any],
               let translated = segment.first as? String {
                chunks.append(translated)
            }
        }

        let result = chunks.joined()
        guard !result.isEmpty else {
            throw TranslationError.invalidResponse
        }
        return result
    }

    public static func parseClients5Response(_ data: Data) throws -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any] else {
            throw TranslationError.invalidResponse
        }

        // Format 1: [["Translated text", "en"]]
        if let firstArray = root.first as? [Any],
           let translated = firstArray.first as? String,
           !translated.isEmpty {
            return translated
        }

        // Format 2: ["Translated text"]
        if let translated = root.first as? String,
           !translated.isEmpty {
            return translated
        }

        throw TranslationError.invalidResponse
    }

    public func translate(_ text: String, to targetLanguage: String = "ru") async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranslationError.emptyInput
        }

        let cacheKey = "\(targetLanguage)::\(trimmed)"
        if let cached = await cache.get(cacheKey) {
            return cached
        }

        guard let primaryURL = Self.buildURL(for: trimmed, targetLanguage: targetLanguage) else {
            throw TranslationError.invalidURL
        }

        do {
            let translated = try await performRequest(url: primaryURL, parser: Self.parseResponse)
            await cache.set(translated, for: cacheKey)
            return translated
        } catch is CancellationError {
            throw CancellationError()
        } catch let primaryError {
            // Fallback to clients5 endpoint (e.g. on HTTP 429 or transient errors).
            guard let fallbackURL = Self.buildClients5URL(for: trimmed, targetLanguage: targetLanguage) else {
                throw primaryError
            }
            let translated = try await performRequest(url: fallbackURL, parser: Self.parseClients5Response)
            await cache.set(translated, for: cacheKey)
            return translated
        }
    }

    private func performRequest(
        url: URL,
        parser: (Data) throws -> String
    ) async throws -> String {
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpShouldHandleCookies = false
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw TranslationError.networkError(error.localizedDescription)
        }

        if let httpResponse = response as? HTTPURLResponse,
           !(200...299).contains(httpResponse.statusCode) {
            throw TranslationError.networkError("HTTP \(httpResponse.statusCode)")
        }

        return try parser(data)
    }
}
