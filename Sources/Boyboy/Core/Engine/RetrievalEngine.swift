import Accelerate
import Foundation
import PDFKit
import SwiftData

// MARK: - Vector Math (Accelerate / vDSP)

public enum VectorMath {
    public static func pack(_ values: [Float]) -> Data {
        values.withUnsafeBufferPointer { buffer in
            Data(buffer: buffer)
        }
    }

    public static func unpack(_ data: Data) -> [Float] {
        let count = data.count / MemoryLayout<Float>.stride
        guard count > 0 else { return [] }
        return data.withUnsafeBytes { raw in
            let typed = raw.bindMemory(to: Float.self)
            return Array(typed.prefix(count))
        }
    }

    public static func cosineSimilarity(_ a: [Float], _ b: [Float]) -> Float {
        guard !a.isEmpty, a.count == b.count else { return 0 }
        var dot: Float = 0
        var normA: Float = 0
        var normB: Float = 0
        let count = vDSP_Length(a.count)
        vDSP_dotpr(a, 1, b, 1, &dot, count)
        vDSP_svesq(a, 1, &normA, count)
        vDSP_svesq(b, 1, &normB, count)
        let denom = sqrtf(normA) * sqrtf(normB)
        guard denom > 0 else { return 0 }
        return dot / denom
    }
}

// MARK: - Text Chunker

public enum TextChunker {
    public static func chunk(
        _ text: String,
        maxCharacters: Int = 1000,
        overlap: Int = 150
    ) -> [String] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return [] }
        if normalized.count <= maxCharacters {
            return [normalized]
        }

        let safeOverlap = min(max(0, overlap), maxCharacters / 2)
        let paragraphs = normalized
            .components(separatedBy: "\n\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var chunks: [String] = []
        var buffer = ""

        for paragraph in paragraphs {
            if paragraph.count > maxCharacters {
                if !buffer.isEmpty {
                    chunks.append(buffer)
                    buffer = ""
                }
                let subChunks = sliceLongText(paragraph, maxCharacters: maxCharacters, overlap: safeOverlap)
                chunks.append(contentsOf: subChunks)
                continue
            }

            if buffer.isEmpty {
                buffer = paragraph
            } else if buffer.count + 2 + paragraph.count <= maxCharacters {
                buffer += "\n\n" + paragraph
            } else {
                chunks.append(buffer)
                let tail = String(buffer.suffix(safeOverlap))
                if tail.count + 2 + paragraph.count <= maxCharacters {
                    buffer = tail + "\n\n" + paragraph
                } else {
                    buffer = paragraph
                }
            }
        }

        if !buffer.isEmpty {
            chunks.append(buffer)
        }

        return chunks
    }

    private static func sliceLongText(_ text: String, maxCharacters: Int, overlap: Int) -> [String] {
        var result: [String] = []
        var start = text.startIndex
        let step = max(1, maxCharacters - overlap)

        while start < text.endIndex {
            let end = text.index(start, offsetBy: maxCharacters, limitedBy: text.endIndex) ?? text.endIndex
            let slice = String(text[start..<end]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !slice.isEmpty {
                result.append(slice)
            }
            if end == text.endIndex { break }
            start = text.index(start, offsetBy: step, limitedBy: text.endIndex) ?? text.endIndex
        }
        return result
    }
}

// MARK: - Document Extractor

public enum DocumentExtractor {
    public static let supportedExtensions: Set<String> = [
        "pdf", "md", "markdown", "txt", "rtf",
        "swift", "py", "js", "ts", "tsx", "jsx",
        "json", "yaml", "yml", "toml", "xml", "csv",
        "html", "css", "sql", "sh", "zsh",
        "rs", "go", "c", "cpp", "h", "hpp", "java", "kt", "rb"
    ]

    public static let ignoredDirectories: Set<String> = [
        ".git", ".build", ".swiftpm", "node_modules", "DerivedData",
        "Pods", "build", ".venv", "venv", "__pycache__", "dist", ".next"
    ]

    public static let maxFileSizeBytes: Int64 = 5 * 1024 * 1024 // 5 MB

    public static func extractText(from url: URL) -> String? {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" {
            guard let pdf = PDFDocument(url: url) else { return nil }
            let pages = (0..<pdf.pageCount).compactMap { pdf.page(at: $0)?.string }
            let joined = pages.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            return joined.isEmpty ? nil : joined
        }

        guard let data = try? Data(contentsOf: url) else { return nil }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return String(data: data, encoding: .macOSRoman)
    }

    public static func discoverIndexableFiles(in folderURL: URL) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var files: [URL] = []
        while let item = enumerator.nextObject() as? URL {
            let name = item.lastPathComponent
            if let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .fileSizeKey]) {
                if values.isDirectory == true {
                    if ignoredDirectories.contains(name) {
                        enumerator.skipDescendants()
                    }
                    continue
                }
                if values.isRegularFile == true {
                    let size = Int64(values.fileSize ?? 0)
                    let ext = item.pathExtension.lowercased()
                    if size > 0, size <= maxFileSizeBytes, supportedExtensions.contains(ext) {
                        files.append(item)
                    }
                }
            }
        }
        return files.sorted { $0.path < $1.path }
    }
}

// MARK: - Retrieval Engine

public enum RetrievalError: LocalizedError, Sendable {
    case emptyDocument(String)
    case missingEmbeddingModel
    case embeddingCountMismatch

    public var errorDescription: String? {
        switch self {
        case .emptyDocument(let name):
            return "Could not extract readable text from \(name)."
        case .missingEmbeddingModel:
            return "No embedding model selected. Pull 'nomic-embed-text' in Models or select one in Knowledge."
        case .embeddingCountMismatch:
            return "Ollama returned an unexpected number of embeddings."
        }
    }
}

public enum RetrievalEngine {
    public struct IndexProgress: Sendable {
        public let currentFile: String
        public let completedFiles: Int
        public let totalFiles: Int
    }

    @MainActor
    public static func indexFiles(
        urls: [URL],
        project: Project,
        embeddingModel: String,
        ollamaClient: OllamaClient,
        context: ModelContext,
        onProgress: ((IndexProgress) -> Void)? = nil
    ) async throws -> Int {
        let trimmedModel = embeddingModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedModel.isEmpty else { throw RetrievalError.missingEmbeddingModel }

        var indexedCount = 0
        for (idx, url) in urls.enumerated() {
            try Task.checkCancellation()
            onProgress?(IndexProgress(
                currentFile: url.lastPathComponent,
                completedFiles: idx,
                totalFiles: urls.count
            ))

            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }

            guard let text = DocumentExtractor.extractText(from: url) else { continue }
            let chunks = TextChunker.chunk(text)
            guard !chunks.isEmpty else { continue }

            // Embed in batches of 32 to avoid large payloads
            var allEmbeddings: [[Float]] = []
            let batchSize = 32
            for start in stride(from: 0, to: chunks.count, by: batchSize) {
                try Task.checkCancellation()
                let end = min(start + batchSize, chunks.count)
                let batch = Array(chunks[start..<end])
                let batchEmbeddings = try await ollamaClient.embed(model: trimmedModel, inputs: batch)
                guard batchEmbeddings.count == batch.count else {
                    throw RetrievalError.embeddingCountMismatch
                }
                allEmbeddings.append(contentsOf: batchEmbeddings)
            }

            // Replace existing document if same sourcePath in this project
            let path = url.path
            if let existing = project.knowledgeDocuments.first(where: { $0.sourcePath == path }) {
                context.delete(existing)
            }

            let fileSize = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
            let doc = KnowledgeDocument(
                filename: url.lastPathComponent,
                sourcePath: path,
                fileSize: fileSize,
                chunkCount: chunks.count,
                embeddingModel: trimmedModel,
                project: project
            )
            context.insert(doc)

            for (chunkIndex, content) in chunks.enumerated() {
                let vector = allEmbeddings[chunkIndex]
                let chunkRecord = KnowledgeChunk(
                    projectID: project.id,
                    documentName: doc.filename,
                    chunkIndex: chunkIndex,
                    content: content,
                    embeddingData: VectorMath.pack(vector),
                    embeddingDimension: vector.count,
                    document: doc
                )
                context.insert(chunkRecord)
            }

            indexedCount += 1
            try? context.save()
        }

        onProgress?(IndexProgress(
            currentFile: "Done",
            completedFiles: urls.count,
            totalFiles: urls.count
        ))
        return indexedCount
    }

    public static func rankChunks(
        queryEmbedding: [Float],
        chunks: [KnowledgeChunk],
        topK: Int = 5,
        minScore: Float = 0.15
    ) -> [RetrievedChunk] {
        guard !queryEmbedding.isEmpty, !chunks.isEmpty else { return [] }
        let queryDim = queryEmbedding.count

        var scored: [RetrievedChunk] = []
        scored.reserveCapacity(chunks.count)

        for chunk in chunks where chunk.embeddingDimension == queryDim {
            let vector = VectorMath.unpack(chunk.embeddingData)
            let score = VectorMath.cosineSimilarity(queryEmbedding, vector)
            if score >= minScore {
                scored.append(
                    RetrievedChunk(
                        documentName: chunk.documentName,
                        chunkIndex: chunk.chunkIndex,
                        content: chunk.content,
                        score: score
                    )
                )
            }
        }

        scored.sort { $0.score > $1.score }
        return Array(scored.prefix(max(1, topK)))
    }

    @MainActor
    public static func retrieve(
        query: String,
        project: Project,
        topK: Int? = nil,
        embeddingModel: String,
        ollamaClient: OllamaClient,
        context: ModelContext
    ) async throws -> [RetrievedChunk] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else { return [] }

        let targetProjectID = project.id
        let descriptor = FetchDescriptor<KnowledgeChunk>(
            predicate: #Predicate { $0.projectID == targetProjectID }
        )
        let chunks = (try? context.fetch(descriptor)) ?? []
        guard !chunks.isEmpty else { return [] }

        // Prefer the embedding model used to index the project's docs so vector dimensions match
        let effectiveModel = project.knowledgeDocuments.first?.embeddingModel ?? embeddingModel
        guard !effectiveModel.isEmpty else { throw RetrievalError.missingEmbeddingModel }

        let embeddings = try await ollamaClient.embed(model: effectiveModel, inputs: [trimmedQuery])
        guard let queryVector = embeddings.first else { return [] }

        return rankChunks(
            queryEmbedding: queryVector,
            chunks: chunks,
            topK: topK ?? project.ragTopK
        )
    }

    public static func formatContextPrompt(chunks: [RetrievedChunk]) -> String {
        guard !chunks.isEmpty else { return "" }
        var lines: [String] = [
            "Use the following retrieved project knowledge snippets to answer accurately. Cite the source filename when relevant:"
        ]
        for (index, chunk) in chunks.enumerated() {
            let scorePct = Int((chunk.score * 100).rounded())
            lines.append("\n[Source \(index + 1): \(chunk.documentName) (chunk #\(chunk.chunkIndex + 1), relevance \(scorePct)%)]")
            lines.append(chunk.content)
        }
        return lines.joined(separator: "\n")
    }
}
