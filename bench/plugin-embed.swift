import Foundation
import NaturalLanguage
guard let model = NLContextualEmbedding(language: .japanese), model.hasAvailableAssets else { fatalError("Japanese model missing") }
try model.load()
while let line = readLine() {
    let result = try model.embeddingResult(for: line, language: .japanese)
    var v = [Double](repeating: 0, count: model.dimension)
    result.enumerateTokenVectors(in: line.startIndex..<line.endIndex) { vec, _ in
        for i in vec.indices { v[i] += vec[i] }
        return true
    }
    let norm = max(1e-12, sqrt(v.reduce(0) { $0 + $1 * $1 }))
    print(String(data: try JSONEncoder().encode(v.map { $0 / norm }), encoding: .utf8)!)
}
