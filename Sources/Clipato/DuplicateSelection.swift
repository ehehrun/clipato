import ClipatoCore
import Foundation

enum DuplicateSelection {
    enum Rule: CaseIterable, Hashable {
        case parenthesized, copies, contains, suffix, fileExtension
    }

    private static func hasParentheses(_ url: URL) -> Bool {
        let name = url.deletingPathExtension().lastPathComponent
        if let open = name.firstIndex(of: "("), name[open...].contains(")") { return true }
        if let open = name.firstIndex(of: "（"), name[open...].contains("）") { return true }
        return false
    }

    static func matching(in groups: [DuplicateFileGroup], rule: Rule, query: String) -> Set<URL> {
        var term = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if rule == .fileExtension, term.first == "." { term.removeFirst() }
        guard rule == .parenthesized || rule == .copies || !term.isEmpty else { return [] }

        var selected: Set<URL> = []
        for group in groups {
            let matches: [URL]
            switch rule {
            case .parenthesized:
                matches = group.urls.filter(hasParentheses)
            case .copies:
                let keep = group.urls.first(where: { !hasParentheses($0) }) ?? group.urls.first
                selected.formUnion(group.urls.lazy.filter { $0 != keep })
                continue
            case .contains:
                matches = group.urls.filter { $0.lastPathComponent.localizedCaseInsensitiveContains(term) }
            case .suffix:
                matches = group.urls.filter { url in
                    url.lastPathComponent.lowercased().hasSuffix(term)
                        || url.deletingPathExtension().lastPathComponent.lowercased().hasSuffix(term)
                }
            case .fileExtension:
                matches = group.urls.filter { $0.pathExtension.lowercased() == term }
            }
            // Prefer keeping a nonmatch. If every file matches, preserve the first in scan order.
            selected.formUnion(matches.dropFirst(matches.count == group.urls.count ? 1 : 0))
        }
        return selected
    }

    static func canTrash(_ selected: Set<URL>, in groups: [DuplicateFileGroup]) -> Bool {
        guard !selected.isEmpty else { return false }
        var matched = 0
        for group in groups {
            let count = group.urls.lazy.filter(selected.contains).count
            guard count < group.urls.count else { return false }
            matched += count
        }
        return matched == selected.count
    }
}
