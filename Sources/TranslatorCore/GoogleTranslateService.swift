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

/// Lightweight client for the free Google Translate public endpoint.
public struct GoogleTranslateService: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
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

    public func translate(_ text: String, to targetLanguage: String = "ru") async throws -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw TranslationError.emptyInput
        }

        guard let url = Self.buildURL(for: trimmed, targetLanguage: targetLanguage) else {
            throw TranslationError.invalidURL
        }

        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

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

        return try Self.parseResponse(data)
    }
}
