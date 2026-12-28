import Foundation

public actor OllamaClient {
    private var baseURLString: String
    private let session: URLSession

    public init(baseURLString: String = "http://localhost:11434") {
        self.baseURLString = Self.normalizeBaseURL(baseURLString)
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 3600
        self.session = URLSession(configuration: config)
    }

    public func updateBaseURL(_ urlString: String) {
        self.baseURLString = Self.normalizeBaseURL(urlString)
    }

    public func currentBaseURL() -> String {
        baseURLString
    }

    private static func normalizeBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            trimmed = "http://localhost:11434"
        }
        if !trimmed.hasPrefix("http://") && !trimmed.hasPrefix("https://") {
            trimmed = "http://" + trimmed
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    private func endpointURL(_ path: String) throws -> URL {
        guard let url = URL(string: baseURLString + path) else {
            throw OllamaClientError.invalidBaseURL(baseURLString + path)
        }
        return url
    }

    // MARK: - Discovery & Health

    public func fetchVersion() async throws -> String {
        let url = try endpointURL("/api/version")
        let (data, response) = try await performDataRequest(URLRequest(url: url))
        try validateHTTP(response: response, data: data)
        let decoded = try JSONDecoder().decode(OllamaVersionResponse.self, from: data)
        return decoded.version
    }

    public func listModels() async throws -> [OllamaModelInfo] {
        let url = try endpointURL("/api/tags")
        let (data, response) = try await performDataRequest(URLRequest(url: url))
        try validateHTTP(response: response, data: data)
        let decoded = try JSONDecoder().decode(OllamaTagsResponse.self, from: data)
        return decoded.models.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public func listRunningModels() async throws -> [OllamaRunningModel] {
        let url = try endpointURL("/api/ps")
        let (data, response) = try await performDataRequest(URLRequest(url: url))
        try validateHTTP(response: response, data: data)
        let decoded = try JSONDecoder().decode(OllamaPSResponse.self, from: data)
        return decoded.models
    }

    // MARK: - Streaming Chat

    public func streamChat(
        model: String,
        messages: [OllamaChatMessagePayload],
        parameters: GenerationParameters,
        tools: [OllamaToolDefinition]? = nil
    ) -> AsyncThrowingStream<ChatStreamEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                let start = Date()
                do {
                    let url = try endpointURL("/api/chat")
                    let payload = OllamaChatRequest(
                        model: model,
                        messages: messages,
                        stream: true,
                        format: parameters.jsonMode ? "json" : nil,
                        keepAlive: parameters.keepAlive.isEmpty ? nil : parameters.keepAlive,
                        options: OllamaChatOptions(from: parameters),
                        tools: tools?.isEmpty == true ? nil : tools
                    )

                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    let bodyData = try encoder.encode(payload)
                    let prettyJSON = String(data: bodyData, encoding: .utf8) ?? "{}"
                    continuation.yield(.requestPrepared(json: prettyJSON))

                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = bodyData

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw OllamaClientError.connectionFailed("No HTTP response")
                    }

                    guard (200..<300).contains(httpResponse.statusCode) else {
                        var errorBody = ""
                        for try await line in bytes.lines {
                            errorBody += line
                        }
                        throw OllamaClientError.httpError(
                            statusCode: httpResponse.statusCode,
                            message: errorBody.isEmpty ? HTTPURLResponse.localizedString(forStatusCode: httpResponse.statusCode) : errorBody
                        )
                    }

                    let decoder = JSONDecoder()
                    var finalPromptTokens: Int?
                    var finalEvalTokens: Int?
                    var finalTokPerSec: Double?

                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty, let lineData = trimmed.data(using: .utf8) else { continue }

                        let chunk = try decoder.decode(OllamaChatStreamChunk.self, from: lineData)
                        if let thinking = chunk.message?.thinking, !thinking.isEmpty {
                            continuation.yield(.thinking(thinking))
                        }
                        if let content = chunk.message?.content, !content.isEmpty {
                            continuation.yield(.token(content))
                        }
                        if let calls = chunk.message?.toolCalls, !calls.isEmpty {
                            continuation.yield(.toolCalls(calls))
                        }

                        if chunk.done == true {
                            finalPromptTokens = chunk.promptEvalCount
                            finalEvalTokens = chunk.evalCount
                            if let evalCount = chunk.evalCount,
                               let evalDuration = chunk.evalDuration,
                               evalDuration > 0 {
                                let seconds = Double(evalDuration) / 1_000_000_000.0
                                finalTokPerSec = Double(evalCount) / seconds
                            }
                        }
                    }

                    let durationMs = Int(Date().timeIntervalSince(start) * 1000)
                    let metrics = ChatMetrics(
                        promptTokens: finalPromptTokens,
                        evalTokens: finalEvalTokens,
                        tokensPerSecond: finalTokPerSec,
                        durationMs: durationMs
                    )
                    continuation.yield(.completed(metrics: metrics, statusCode: httpResponse.statusCode))
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: mapError(error))
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    // MARK: - Embeddings (/api/embed)

    public func embed(model: String, inputs: [String]) async throws -> [[Float]] {
        guard !inputs.isEmpty else { return [] }
        let url = try endpointURL("/api/embed")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(OllamaEmbedRequest(model: model, input: inputs))

        let (data, response) = try await performDataRequest(request)
        try validateHTTP(response: response, data: data)
        let decoded = try JSONDecoder().decode(OllamaEmbedResponse.self, from: data)
        return decoded.embeddings
    }

    // MARK: - Model Management (Pull & Delete)

    public func pullModel(name: String) -> AsyncThrowingStream<OllamaPullProgress, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let url = try endpointURL("/api/pull")
                    var request = URLRequest(url: url)
                    request.httpMethod = "POST"
                    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    request.httpBody = try JSONEncoder().encode(["name": name, "stream": "true"])
                    // Use proper boolean JSON payload
                    request.httpBody = try JSONSerialization.data(withJSONObject: ["name": name, "stream": true])

                    let (bytes, response) = try await session.bytes(for: request)
                    guard let httpResponse = response as? HTTPURLResponse else {
                        throw OllamaClientError.connectionFailed("No HTTP response")
                    }
                    guard (200..<300).contains(httpResponse.statusCode) else {
                        var errorBody = ""
                        for try await line in bytes.lines { errorBody += line }
                        throw OllamaClientError.httpError(statusCode: httpResponse.statusCode, message: errorBody)
                    }

                    let decoder = JSONDecoder()
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard let lineData = line.data(using: .utf8) else { continue }
                        let progress = try decoder.decode(OllamaPullProgress.self, from: lineData)
                        continuation.yield(progress)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: mapError(error))
                }
            }

            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    public func deleteModel(name: String) async throws {
        let url = try endpointURL("/api/delete")
        var request = URLRequest(url: url)
        request.httpMethod = "DELETE"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["name": name])
        let (data, response) = try await performDataRequest(request)
        try validateHTTP(response: response, data: data)
    }

    // MARK: - Helpers

    private func performDataRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            throw mapError(error)
        }
    }

    private func validateHTTP(response: URLResponse, data: Data) throws {
        guard let http = response as? HTTPURLResponse else {
            throw OllamaClientError.connectionFailed("Invalid server response")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data, encoding: .utf8) ?? ""
            throw OllamaClientError.httpError(
                statusCode: http.statusCode,
                message: body.isEmpty ? HTTPURLResponse.localizedString(forStatusCode: http.statusCode) : body
            )
        }
    }

    private func mapError(_ error: Error) -> Error {
        if let clientError = error as? OllamaClientError {
            return clientError
        }
        if let urlError = error as? URLError {
            return OllamaClientError.connectionFailed(urlError.localizedDescription)
        }
        return error
    }
}
