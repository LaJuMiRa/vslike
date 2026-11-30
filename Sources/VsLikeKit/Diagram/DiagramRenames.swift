import Foundation

/// Finds types of a diagram that were renamed in the code, so that their boxes keep their place instead of vanishing.
/// A shown type that disappeared counts as renamed when exactly one new type of the same kind and namespace appeared,
/// either in the same file (class renamed) or in a new file while the old file is gone (file and class renamed).
public enum DiagramRenames {
    public static func detect(previous: DiagramModel, fresh: DiagramModel, shown: Set<String>, fileExists: (String) -> Bool) -> [String: String] {
        let freshNames = Set(fresh.types.map(\.fullName))
        let previousNames = Set(previous.types.map(\.fullName))
        let previousFiles = Set(previous.types.flatMap(\.filePaths))
        let vanished = previous.types.filter { shown.contains($0.fullName) && !freshNames.contains($0.fullName) && !$0.isExternal }
        var candidates = fresh.types.filter { !previousNames.contains($0.fullName) && !shown.contains($0.fullName) && !$0.isExternal }
        var renames: [String: String] = [:]
        for old in vanished {
            let similar = candidates.filter { $0.kind == old.kind && $0.namespace == old.namespace }
            let sameFile = similar.filter { !Set($0.filePaths).isDisjoint(with: old.filePaths) }
            let movedFile = old.filePaths.contains(where: fileExists) ? [] : similar.filter { $0.filePaths.allSatisfy { !previousFiles.contains($0) } }
            let match = sameFile.count == 1 ? sameFile.first : sameFile.isEmpty && movedFile.count == 1 ? movedFile.first : nil
            if let match {
                renames[old.fullName] = match.fullName
                candidates.removeAll { $0.fullName == match.fullName }
            }
        }
        return renames
    }
}
