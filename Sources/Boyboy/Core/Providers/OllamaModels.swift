import Foundation

public struct OllamaModelInfo: Codable, Sendable, Identifiable, Hashable {
    public var id: String { name }
    public let name: String
    public let model: String?
    public let modifiedAt: String?
    public let size: Int64?
    public let digest: String?
    public let details: ModelDetails?

    public struct ModelDetails: Codable, Sendable, Hashable {
        public let format: String?
        public let family: String?
        public let families: [String]?
        public let parameterSize: String?
        public let quantizationLevel: String?

        enum CodingKeys: String, CodingKey {
            case format
            case family
            case families
            case parameterSize = "parameter_size"
            case quantizationLevel = "quantization_level"
        }
    }

    enum CodingKeys: String, CodingKey {
        case name
        case model
        case modifiedAt = "modified_at"
        case size
        case digest
        case details
    }

    public var formattedSize: String {
        guard let size else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}

public struct OllamaRunningModel: Codable, Sendable, Identifiable, Hashable {
    public var id: String { name }
    public let name: String
    public let model: String?
    public let size: Int64?
    public let sizeVram: Int64?
    public let expiresAt: String?

    enum CodingKeys: String, CodingKey {
        case name
        case model
        case size
        case sizeVram = "size_vram"
        case expiresAt = "expires_at"
    }

    public var formattedVRAM: String {
        guard let sizeVram else { return "—" }
        return ByteCountFormatter.string(fromByteCount: sizeVram, countStyle: .memory)
    }

    public var formattedSize: String {
        guard let size else { return "—" }
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .memory)
    }
}

public struct OllamaTagsResponse: Codable, Sendable {
    public let models: [OllamaModelInfo]
}

public struct OllamaPSResponse: Codable, Sendable {
    public let models: [OllamaRunningModel]
}

public struct OllamaVersionResponse: Codable, Sendable {
    public let version: String
}

public struct OllamaChatMessagePayload: Codable, Sendable {
    public let role: String
    public let content: String
    public let images: [String]?

    public init(role: String, content: String, images: [String]? = nil) {
        self.role = role
        self.content = content
        self.images = images?.isEmpty == true ? nil : images
    }
}

public struct OllamaChatOptions: Codable, Sendable {
    public let temperature: Double?
    public let topP: Double?
    public let topK: Int?
    public let numCtx: Int?
    public let repeatPenalty: Double?
    public let seed: Int?

    enum CodingKeys: String, CodingKey {
        case temperature
        case topP = "top_p"
        case topK = "top_k"
        case numCtx = "num_ctx"
        case repeatPenalty = "repeat_penalty"
        case seed
    }

    public init(from params: GenerationParameters) {
        self.temperature = params.temperature
        self.topP = params.topP
        self.topK = params.topK
        self.numCtx = params.numCtx
        self.repeatPenalty = params.repeatPenalty
        self.seed = params.seed
    }
}

public struct OllamaChatRequest: Codable, Sendable {
    public let model: String
    public let messages: [OllamaChatMessagePayload]
    public let stream: Bool
    public let format: String?
    public let keepAlive: String?
    public let options: OllamaChatOptions?

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case stream
        case format
        case keepAlive = "keep_alive"
        case options
    }
}

public struct OllamaChatStreamChunk: Codable, Sendable {
    public let model: String?
    public let createdAt: String?
    public let message: ChunkMessage?
    public let done: Bool?
    public let doneReason: String?
    public let totalDuration: Int64?
    public let loadDuration: Int64?
    public let promptEvalCount: Int?
    public let promptEvalDuration: Int64?
    public let evalCount: Int?
    public let evalDuration: Int64?

    public struct ChunkMessage: Codable, Sendable {
        public let role: String?
        public let content: String?
        public let thinking: String?
    }

    enum CodingKeys: String, CodingKey {
        case model
        case createdAt = "created_at"
        case message
        case done
        case doneReason = "done_reason"
        case totalDuration = "total_duration"
        case loadDuration = "load_duration"
        case promptEvalCount = "prompt_eval_count"
        case promptEvalDuration = "prompt_eval_duration"
        case evalCount = "eval_count"
        case evalDuration = "eval_duration"
    }
}

public struct OllamaPullProgress: Codable, Sendable {
    public let status: String
    public let digest: String?
    public let total: Int64?
    public let completed: Int64?

    public var fractionCompleted: Double? {
        guard let total, total > 0, let completed else { return nil }
        return min(1.0, max(0.0, Double(completed) / Double(total)))
    }
}

public struct ChatMetrics: Sendable {
    public let promptTokens: Int?
    public let evalTokens: Int?
    public let tokensPerSecond: Double?
    public let durationMs: Int
}

public enum ChatStreamEvent: Sendable {
    case requestPrepared(json: String)
    case token(String)
    case thinking(String)
    case completed(metrics: ChatMetrics, statusCode: Int)
}

public struct OllamaEmbedRequest: Codable, Sendable {
    public let model: String
    public let input: [String]

    public init(model: String, input: [String]) {
        self.model = model
        self.input = input
    }
}

public struct OllamaEmbedResponse: Codable, Sendable {
    public let model: String?
    public let embeddings: [[Float]]
}

public enum OllamaClientError: LocalizedError, Sendable {
    case invalidBaseURL(String)
    case httpError(statusCode: Int, message: String)
    case connectionFailed(String)
    case decodingError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL(let url):
            return "Invalid Ollama server URL: \(url)"
        case .httpError(let code, let message):
            return "Ollama error (\(code)): \(message)"
        case .connectionFailed(let details):
            return "Could not connect to Ollama. Make sure Ollama is running. (\(details))"
        case .decodingError(let details):
            return "Failed to parse Ollama response: \(details)"
        }
    }
}
