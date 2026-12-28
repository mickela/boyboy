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

// MARK: - Generic JSON Value for Tool Arguments

public enum JSONValue: Codable, Sendable, Equatable, Hashable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            self = .null
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .number(let n): try container.encode(n)
        case .bool(let b): try container.encode(b)
        case .object(let o): try container.encode(o)
        case .array(let a): try container.encode(a)
        case .null: try container.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        if case .number(let n) = self { return Int(n) }
        return nil
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public var prettyString: String {
        switch self {
        case .string(let s): return s
        case .number(let n): return n.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(n))" : "\(n)"
        case .bool(let b): return b ? "true" : "false"
        case .null: return "null"
        case .array, .object:
            if let data = try? JSONEncoder().encode(self), let str = String(data: data, encoding: .utf8) {
                return str
            }
            return "{}"
        }
    }
}

public struct OllamaToolDefinition: Codable, Sendable, Equatable {
    public let type: String
    public let function: ToolFunction

    public struct ToolFunction: Codable, Sendable, Equatable {
        public let name: String
        public let description: String
        public let parameters: ParametersSchema

        public struct ParametersSchema: Codable, Sendable, Equatable {
            public let type: String
            public let properties: [String: PropertySchema]
            public let required: [String]

            public struct PropertySchema: Codable, Sendable, Equatable {
                public let type: String
                public let description: String

                public init(type: String, description: String) {
                    self.type = type
                    self.description = description
                }
            }

            public init(
                type: String = "object",
                properties: [String: PropertySchema],
                required: [String]
            ) {
                self.type = type
                self.properties = properties
                self.required = required
            }
        }

        public init(name: String, description: String, parameters: ParametersSchema) {
            self.name = name
            self.description = description
            self.parameters = parameters
        }
    }

    public init(function: ToolFunction) {
        self.type = "function"
        self.function = function
    }
}

public struct OllamaToolCall: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(function.name)-\(argumentsSummary)" }
    public let function: FunctionCall

    public struct FunctionCall: Codable, Sendable, Equatable {
        public let name: String
        public let arguments: [String: JSONValue]

        public init(name: String, arguments: [String: JSONValue]) {
            self.name = name
            self.arguments = arguments
        }
    }

    public init(function: FunctionCall) {
        self.function = function
    }

    public var argumentsSummary: String {
        function.arguments
            .sorted { $0.key < $1.key }
            .map { "\($0.key): \($0.value.prettyString)" }
            .joined(separator: ", ")
    }
}

public struct OllamaChatMessagePayload: Codable, Sendable {
    public let role: String
    public let content: String
    public let images: [String]?
    public let toolCalls: [OllamaToolCall]?
    public let toolName: String?

    enum CodingKeys: String, CodingKey {
        case role
        case content
        case images
        case toolCalls = "tool_calls"
        case toolName = "tool_name"
    }

    public init(
        role: String,
        content: String,
        images: [String]? = nil,
        toolCalls: [OllamaToolCall]? = nil,
        toolName: String? = nil
    ) {
        self.role = role
        self.content = content
        self.images = images?.isEmpty == true ? nil : images
        self.toolCalls = toolCalls?.isEmpty == true ? nil : toolCalls
        self.toolName = toolName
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
    public let tools: [OllamaToolDefinition]?

    enum CodingKeys: String, CodingKey {
        case model
        case messages
        case stream
        case format
        case keepAlive = "keep_alive"
        case options
        case tools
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
        public let toolCalls: [OllamaToolCall]?

        enum CodingKeys: String, CodingKey {
            case role
            case content
            case thinking
            case toolCalls = "tool_calls"
        }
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
    case toolCalls([OllamaToolCall])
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
