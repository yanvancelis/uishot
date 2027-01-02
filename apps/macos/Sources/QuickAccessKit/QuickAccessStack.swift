import Foundation

/// Pilha de itens exibidos juntos na miniatura flutuante. Capturas feitas em sequência
/// rápida (enquanto o painel ainda está visível) entram na mesma pilha.
public struct QuickAccessStack: Equatable, Sendable {
    public static let defaultCapacity = 12

    public private(set) var items: [CaptureItem] = []
    public let capacity: Int

    public init(capacity: Int = QuickAccessStack.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    public var isEmpty: Bool { items.isEmpty }
    public var count: Int { items.count }

    /// Item mais recente (frente da pilha).
    public var newest: CaptureItem? { items.last }

    /// Arquivos para arrastar/copiar/revelar, do mais antigo ao mais novo.
    public var fileURLs: [URL] { items.map(\.fileURL) }

    /// Adiciona um item. Se já existir outro item para o mesmo arquivo ele é substituído
    /// (reposicionado na frente). Passando da capacidade, descarta os mais antigos.
    public mutating func add(_ item: CaptureItem) {
        items.removeAll { $0.id == item.id || $0.fileURL == item.fileURL }
        items.append(item)
        if items.count > capacity {
            items.removeFirst(items.count - capacity)
        }
    }

    @discardableResult
    public mutating func remove(id: CaptureItem.ID) -> Bool {
        let before = items.count
        items.removeAll { $0.id == id }
        return items.count != before
    }

    public mutating func removeAll() {
        items.removeAll()
    }

    /// Remove itens cujo arquivo não existe mais (apagado/movido pelo usuário).
    /// Retorna quantos foram descartados.
    @discardableResult
    public mutating func pruneMissing(fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }) -> Int {
        let before = items.count
        items.removeAll { !fileExists($0.fileURL) }
        return before - items.count
    }
}
