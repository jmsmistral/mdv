import Foundation

/// A display-only hierarchy derived from the flat document index. Directories
/// exist only when they contain at least one Markdown document, matching the
/// wiki scanner's scope rather than exposing unrelated files on disk.
struct WikiTreeNode: Identifiable {
    let id: String
    let name: String
    let relativePath: String
    let document: WikiDocument?
    let children: [WikiTreeNode]?

    static func build(from documents: [WikiDocument]) -> [WikiTreeNode] {
        let root = WikiTreeDirectory()

        for document in documents {
            let directoryComponents = document.relativeParentPath
                .split(separator: "/", omittingEmptySubsequences: true)
                .map(String.init)

            var directory = root
            for component in directoryComponents {
                if let existing = directory.directories[component] {
                    directory = existing
                } else {
                    let child = WikiTreeDirectory()
                    directory.directories[component] = child
                    directory = child
                }
            }
            directory.documents.append(document)
        }

        return root.nodes(relativeTo: "")
    }

    /// Directory node IDs from the root down to a document's immediate
    /// parent. These use the same cumulative relative paths as `build`, so
    /// callers can reveal a document by expanding every ancestor at once.
    static func ancestorDirectoryIDs(for document: WikiDocument) -> Set<String> {
        var relativePath = ""
        return Set(document.relativeParentPath
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { component in
                relativePath = relativePath.isEmpty
                    ? String(component)
                    : "\(relativePath)/\(component)"
                return "directory:\(relativePath)"
            })
    }
}

private final class WikiTreeDirectory {
    var directories: [String: WikiTreeDirectory] = [:]
    var documents: [WikiDocument] = []

    func nodes(relativeTo parentPath: String) -> [WikiTreeNode] {
        let directoryNodes = directories.keys
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
            .map { name -> WikiTreeNode in
                let relativePath = parentPath.isEmpty ? name : "\(parentPath)/\(name)"
                let directory = directories[name]!
                return WikiTreeNode(
                    id: "directory:\(relativePath)",
                    name: name,
                    relativePath: relativePath,
                    document: nil,
                    children: directory.nodes(relativeTo: relativePath)
                )
            }

        let documentNodes = documents
            .sorted {
                $0.filename.localizedCaseInsensitiveCompare($1.filename) == .orderedAscending
            }
            .map { document in
                WikiTreeNode(
                    id: "document:\(document.path)",
                    name: document.filename,
                    relativePath: document.relativePath,
                    document: document,
                    children: nil
                )
            }

        return directoryNodes + documentNodes
    }
}
