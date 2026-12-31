import Foundation

/// The annotations on a capture, in drawing order, with snapshot-based undo and redo. Annotations are
/// addressed by id, so a selection stays valid while others are added, removed or undone.
public struct AnnotationDocument: Sendable {
    public private(set) var items: [Annotation] = []
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []

    /// A document holding `items`, with nothing to undo.
    public init(_ items: [Annotation] = []) {
        self.items = items
    }

    public var isEmpty: Bool { items.isEmpty }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public subscript(id: Annotation.ID) -> Annotation? {
        items.first { $0.id == id }
    }

    public mutating func add(_ annotation: Annotation) {
        recordUndo()
        items.append(annotation)
    }

    /// Replaces the annotation with the same id, as one undoable step. Does nothing if it's unchanged.
    public mutating func update(_ annotation: Annotation) {
        guard let index = index(of: annotation.id), items[index] != annotation else { return }
        recordUndo()
        items[index] = annotation
    }

    /// Replaces the annotation as part of the step that added it, for finishing the one just added (typing a
    /// new numbering's note), so adding it stays a single undoable action. If the last step didn't add it,
    /// the change is a step of its own, as with `update`.
    public mutating func amend(_ annotation: Annotation) {
        guard let index = index(of: annotation.id) else { return }
        let addedByLastStep = undoStack.last.map { before in !before.contains { $0.id == annotation.id } } ?? false
        guard addedByLastStep else { return update(annotation) }
        items[index] = annotation
    }

    public mutating func remove(_ id: Annotation.ID) {
        guard let index = index(of: id) else { return }
        recordUndo()
        items.remove(at: index)
    }

    @discardableResult
    public mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(items)
        items = previous
        return true
    }

    @discardableResult
    public mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(items)
        items = next
        return true
    }

    private func index(of id: Annotation.ID) -> Int? {
        items.firstIndex { $0.id == id }
    }

    private mutating func recordUndo() {
        undoStack.append(items)
        redoStack.removeAll()
    }
}
