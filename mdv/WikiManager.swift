import Foundation

struct WikiDocument: Identifiable, Codable, Equatable, Hashable {
    let path: String
    let rootPath: String
    let relativePath: String

    var id: String { path }

    var filename: String {
        URL(fileURLWithPath: path).lastPathComponent
    }

    var relativeParentPath: String {
        let parent = (relativePath as NSString).deletingLastPathComponent
        return parent == "." ? "" : parent
    }
}

final class WikiManager: ObservableObject {
    @Published private(set) var rootURL: URL?
    @Published private(set) var documents: [WikiDocument] = []

    private let rootKey = "mdv_wiki_root_path"
    private let selectedPathKey = "mdv_wiki_selected_path"
    private let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]

    enum RestoreResult: Equatable {
        case noSavedRoot
        case restored
        case missing(String)
        case unreadable(String)
    }

    @discardableResult
    func restoreLastDirectory() -> RestoreResult {
        guard let path = UserDefaults.standard.string(forKey: rootKey),
              !path.isEmpty else {
            return .noSavedRoot
        }
        let url = URL(fileURLWithPath: path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir),
              isDir.boolValue else {
            clearRoot()
            return .missing(path)
        }
        guard openDirectory(url) else {
            clearRoot()
            return .unreadable(path)
        }
        return .restored
    }

    @discardableResult
    func openDirectory(_ url: URL) -> Bool {
        let standardized = url.standardizedFileURL
        guard let scanned = scan(rootURL: standardized) else { return false }
        rootURL = standardized
        documents = scanned
        UserDefaults.standard.set(standardized.path, forKey: rootKey)
        return true
    }

    @discardableResult
    func refresh() -> Bool {
        guard let rootURL else { return false }
        return openDirectory(rootURL)
    }

    func clearRoot() {
        rootURL = nil
        documents = []
        UserDefaults.standard.removeObject(forKey: rootKey)
        UserDefaults.standard.removeObject(forKey: selectedPathKey)
    }

    func saveSelectedPath(_ path: String?) {
        if let path {
            UserDefaults.standard.set(path, forKey: selectedPathKey)
        } else {
            UserDefaults.standard.removeObject(forKey: selectedPathKey)
        }
    }

    func savedSelectedPath() -> String? {
        UserDefaults.standard.string(forKey: selectedPathKey)
    }

    func document(path: String) -> WikiDocument? {
        let standardized = URL(fileURLWithPath: path).standardizedFileURL.path
        return documents.first { $0.path == standardized }
    }

    func contains(path: String) -> Bool {
        guard let rootURL else { return false }
        let root = rootURL.standardizedFileURL.path
        let candidate = URL(fileURLWithPath: path).standardizedFileURL.path
        return candidate == root || candidate.hasPrefix(root + "/")
    }

    func preferredDocument(preferredPath: String? = nil) -> WikiDocument? {
        if let preferredPath,
           let doc = document(path: preferredPath) {
            return doc
        }
        if let saved = savedSelectedPath(),
           let doc = document(path: saved) {
            return doc
        }
        if let rootReadme = documents.first(where: {
            !$0.relativePath.contains("/")
                && $0.filenameWithoutExtension.caseInsensitiveCompare("README") == .orderedSame
        }) {
            return rootReadme
        }
        if let anyReadme = documents.first(where: {
            $0.filenameWithoutExtension.caseInsensitiveCompare("README") == .orderedSame
        }) {
            return anyReadme
        }
        return documents.first
    }

    private func scan(rootURL: URL) -> [WikiDocument]? {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: rootURL.path, isDirectory: &isDir),
              isDir.boolValue else {
            return nil
        }

        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isReadableKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var docs: [WikiDocument] = []
        let rootPath = rootURL.standardizedFileURL.path
        for case let url as URL in enumerator {
            let ext = url.pathExtension.lowercased()
            guard markdownExtensions.contains(ext) else { continue }

            let standardized = url.standardizedFileURL
            guard fm.isReadableFile(atPath: standardized.path) else { continue }

            let relative = relativePath(for: standardized.path, rootPath: rootPath)
            docs.append(WikiDocument(
                path: standardized.path,
                rootPath: rootPath,
                relativePath: relative
            ))
        }

        return docs.sorted {
            $0.relativePath.localizedCaseInsensitiveCompare($1.relativePath) == .orderedAscending
        }
    }

    private func relativePath(for path: String, rootPath: String) -> String {
        if path == rootPath { return URL(fileURLWithPath: path).lastPathComponent }
        if path.hasPrefix(rootPath + "/") {
            return String(path.dropFirst(rootPath.count + 1))
        }
        return URL(fileURLWithPath: path).lastPathComponent
    }
}

private extension WikiDocument {
    var filenameWithoutExtension: String {
        URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    }
}
