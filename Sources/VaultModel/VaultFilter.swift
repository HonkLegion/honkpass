import Foundation

/// Quoted text stays within a single field. Unknown operators (including URL
/// schemes) remain literal so ordinary searches keep working.
public struct VaultQuery: Sendable {
    private enum Field: String, Sendable {
        case type, has, folder, user, url
    }

    private struct Term: Sendable {
        let field: Field?
        let value: String
        let excluded: Bool

        init(_ raw: String) {
            let negative = raw.hasPrefix("-") && raw.count > 1
            excluded = negative
            let body = negative ? String(raw.dropFirst()) : raw
            let parts = body.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            if parts.count == 2, !parts[1].isEmpty,
               let key = Field(rawValue: VaultQuery.fold(String(parts[0]))) {
                field = key
                value = VaultQuery.fold(Self.unquote(String(parts[1])))
            } else {
                field = nil
                value = VaultQuery.fold(Self.unquote(body))
            }
        }

        static func unquote(_ text: String) -> String {
            text.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "“", with: "")
                .replacingOccurrences(of: "”", with: "").replacingOccurrences(of: "„", with: "")
        }
    }

    private let terms: [Term]
    private let folderNames: [String: String]
    public var isEmpty: Bool { terms.isEmpty }
    public let searchesDetails: Bool
    public let excludesText: Bool

    public init(_ text: String, folders: [VaultFolder] = []) {
        let parsed = Self.words(text).map(Term.init).filter { !$0.value.isEmpty }
        terms = parsed
        searchesDetails = parsed.contains { $0.field == nil }
        excludesText = parsed.contains { $0.excluded && $0.field == nil }
        folderNames = parsed.contains { $0.field == .folder }
            ? Dictionary(folders.map { ($0.id, Self.fold($0.name)) }, uniquingKeysWith: { first, _ in first }) : [:]
    }

    private static func words(_ text: String) -> [String] {
        var words: [String] = []
        var word = ""
        var quoted = false
        for character in text {
            if "\"“”„".contains(character) { quoted.toggle() }
            if character.isWhitespace && !quoted {
                if !word.isEmpty { words.append(word); word = "" }
            } else {
                word.append(character)
            }
        }
        if !word.isEmpty { words.append(word) }
        return words
    }

    private static let types: [String: ItemType] = [
        "login": .login, "ssh": .sshKey, "card": .card, "identity": .identity, "note": .secureNote
    ]
    private static let properties = ["totp", "passkey", "attachment"]

    public static func splitInput(_ text: String, submit: Bool = false) -> (tokens: [String], input: String) {
        guard submit || text.last?.isWhitespace == true else { return ([], text) }
        var tokens: [String] = []
        var rest: [String] = []
        for word in words(text) {
            let term = Term(word)
            let complete = !term.value.isEmpty && word.filter { "\"“”„".contains($0) }.count.isMultiple(of: 2)
            let valid = switch term.field {
            case .type: types[term.value] != nil
            case .has: properties.contains(term.value)
            case .user, .url, .folder: true
            case nil: term.excluded
            }
            if complete && valid { tokens.append(word) } else { rest.append(word) }
        }
        guard !tokens.isEmpty else { return ([], text) }
        return (tokens, rest.joined(separator: " ") + (rest.isEmpty || submit ? "" : " "))
    }

    public static func suggestions(for text: String, folders: [VaultFolder]) -> [String] {
        guard text.last?.isWhitespace == false, let word = words(text).last else { return [] }
        let sign = word.hasPrefix("-") ? "-" : ""
        let prefix = fold(String(word.dropFirst(sign.count)))
        let options: [String]
        if prefix.hasPrefix("type:") {
            options = types.keys.sorted().map { "type:" + $0 }
        } else if prefix.hasPrefix("has:") {
            options = properties.map { "has:" + $0 }
        } else if prefix.hasPrefix("folder:") {
            let name = Term.unquote(String(prefix.dropFirst(7)))
            return folders.lazy.filter { fold($0.name).hasPrefix(name) && !$0.name.contains(where: { "\"“”„".contains($0) }) }
                .prefix(8).map { sign + "folder:\"" + $0.name + "\"" }
        } else {
            guard prefix.count >= 2 else { return [] }
            options = ["type:", "has:", "folder:", "url:", "user:"]
        }
        return options.filter { $0.hasPrefix(prefix) && $0 != prefix }.map { sign + $0 }
    }

    public static func completing(_ text: String, with suggestion: String) -> String {
        guard let last = words(text).last else { return text }
        return String(text.dropLast(last.count)) + suggestion + (suggestion.hasSuffix(":") ? "" : " ")
    }

    public static func fold(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                     locale: Locale(identifier: "en_US_POSIX"))
    }

    public func matchesFields(_ item: VaultItemSummary) -> Bool {
        for term in terms {
            guard let field = term.field else { continue }
            let matches: Bool
            switch field {
            case .type: matches = Self.types[term.value] == item.type
            case .user: matches = item.type == .login && Self.fold(item.subtitle).contains(term.value)
            case .url: matches = item.websites.contains { Self.fold($0.address).contains(term.value) }
            case .folder: matches = item.folderID.flatMap { folderNames[$0] } == term.value
            case .has:
                matches = switch term.value {
                case "totp": item.fields.contains(.verificationCode)
                case "passkey": !item.passkeys.isEmpty
                case "attachment": item.attachmentCount > 0
                default: false
                }
            }
            if matches == term.excluded { return false }
        }
        return true
    }

    public func score(_ item: VaultItemSummary, details: String = "") -> Int? {
        guard matchesFields(item) else { return nil }
        guard searchesDetails else { return 0 }
        let name = Self.fold(item.name)
        let subtitle = Self.fold(item.subtitle)
        let sites = item.websites.map { Self.fold($0.address) }
        var total = 0
        for term in terms where term.field == nil {
            let value = term.value
            let points: Int
            if name == value { points = 12 }
            else if name.hasPrefix(value) { points = 9 }
            else if name.contains(value) { points = 7 }
            else if sites.contains(where: { $0.contains(value) }) { points = 5 }
            else if subtitle.contains(value) { points = 4 }
            else if details.contains(value) { points = 1 }
            else { points = 0 }
            guard (points == 0) == term.excluded else { return nil }
            total += points
        }
        return total
    }

    /// The engine resolves all eligible rows for exclusions, since a match in a
    /// note can veto a title hit. Never offer an unverified row for quick fill.
    func resolvedScore(_ item: VaultItemSummary, scores: [String: Int]?) -> Int? {
        if let scores, excludesText && !item.asksForMasterPassword && !item.isUndecryptable {
            return scores[item.id]
        }
        return scores?[item.id] ?? score(item)
    }
}

/// What a vault list shows. Every client filters with the same rules.
public enum VaultFilter: Sendable, Hashable {
    case allItems
    case favorites
    case type(ItemType)
    case archive
    case trash
    /// One folder. `nil` is "No folder".
    case folder(String?)
    /// One collection of an organization.
    case collection(String)
}

/// The order of a vault list after a click on a column title. Without one the list is in name order.
public struct VaultSort: Sendable, Hashable {
    public enum Column: Sendable, Hashable {
        case name, owner
    }

    /// The order by one column.
    public struct Key: Sendable, Hashable {
        public var column: Column
        public var isAscending: Bool

        public init(column: Column, isAscending: Bool) {
            self.column = column
            self.isAscending = isAscending
        }
    }

    public var column: Column
    public var isAscending: Bool
    /// The orders the list had before this one, the oldest first, each of another column.
    /// The reference sorts the rows as they lie (`TableDataSource.sortData`), so rows that
    /// are equal in the new order keep the order they had.
    public var earlier: [Key]

    public init(column: Column, isAscending: Bool, earlier: [Key] = []) {
        self.column = column
        self.isAscending = isAscending
        self.earlier = earlier
    }

    /// The order after a click on a column title (`bitSortable`): the same column turns
    /// round, another column sorts upwards over the order that was there.
    public static func afterClick(on column: Column, from sort: VaultSort?) -> VaultSort {
        guard let sort else { return VaultSort(column: column, isAscending: true) }
        guard sort.column != column else {
            return VaultSort(column: column, isAscending: !sort.isAscending, earlier: sort.earlier)
        }
        // Rows that are equal in this column were equal in its earlier order too: it says nothing more.
        let earlier = (sort.earlier + [Key(column: sort.column, isAscending: sort.isAscending)]).filter { $0.column != column }
        return VaultSort(column: column, isAscending: true, earlier: earlier)
    }
}

/// Search constraints are independent of the sidebar's ranking preferences.
public enum SearchFacet: Hashable, Sendable {
    case owner(VaultOwner), type(ItemType), folder(String?), collection(String)
    case favorite, code, passkey, attachment
    case active, archived, deleted

    public var isStatus: Bool {
        switch self {
        case .active, .archived, .deleted: true
        default: false
        }
    }

    public func conflicts(with other: Self) -> Bool {
        switch (self, other) {
        case (.owner, .owner), (.type, .type), (.folder, .folder), (.collection, .collection): true
        default: self == other || (isStatus && other.isStatus)
        }
    }
}

public struct VaultSearchResults: Sendable {
    public var rows: [VaultItemSummary]
    public var counts: [SearchFacet: Int] = [:]
    public init(rows: [VaultItemSummary]) { self.rows = rows }

    public func availableFilters(excluding active: [SearchFacet]) -> Set<SearchFacet> {
        Set(counts.keys.filter { key in
            guard !active.contains(where: { $0.conflicts(with: key) }) else { return false }
            // An explicit archive or trash choice can reveal otherwise hidden matches.
            if key.isStatus && key != .active { return true }
            return counts[key, default: 0] < rows.count
        })
    }
}

private extension VaultItemSummary {
    var searchStatus: SearchFacet { isInTrash ? .deleted : isArchived ? .archived : .active }

    var facets: [SearchFacet] {
        var result: [SearchFacet] = [.type(type), .folder(folderID),
                                      .owner(organizationID.map(VaultOwner.organization) ?? .user)]
        result += collectionIDs.map(SearchFacet.collection)
        if isFavorite { result.append(.favorite) }
        if fields.contains(.verificationCode) { result.append(.code) }
        if !passkeys.isEmpty { result.append(.passkey) }
        if attachmentCount > 0 { result.append(.attachment) }
        return result
    }

    func matches(_ filter: VaultFilter) -> Bool {
        switch filter {
        case .allItems: true
        case .favorites: isFavorite
        case .type(let value): type == value
        case .folder(let id): folderID == id
        case .collection(let id): collectionIDs.contains(id)
        case .trash: isInTrash
        case .archive: isArchived && !isInTrash
        }
    }
}

public extension VaultContents {
    /// Each matching term earns 1...12 points. A context bonus breaks close ties
    /// without letting a note-only hit outrank an exact title.
    func searchResults(_ text: String, preferred: VaultFilter, owner: VaultOwner,
                       openID: String?, filters: [SearchFacet], sort: VaultSort?,
                       detailScores: [String: Int]? = nil) -> VaultSearchResults {
        let query = VaultQuery(text, folders: folders)
        guard !query.isEmpty else { return .init(rows: items(in: preferred, owner: owner, sort: sort)) }
        let status = filters.first(where: \.isStatus)
        let constraints = filters.filter { !$0.isStatus }
        var result = VaultSearchResults(rows: [])
        var scores: [String: Int] = [:]
        for item in items {
            guard var score = query.resolvedScore(item, scores: detailScores) else { continue }
            let facets = item.facets
            guard constraints.allSatisfy(facets.contains) else { continue }
            let state = item.searchStatus
            result.counts[state, default: 0] += 1
            if let status {
                guard state == status else { continue }
            } else if state != .active && !(preferred == .archive && state == .archived)
                        && !(preferred == .trash && state == .deleted) {
                continue
            }
            for facet in facets { result.counts[facet, default: 0] += 1 }
            if preferred != .allItems && item.matches(preferred) { score += 4 }
            if owner != .all && owner.includes(item) { score += 2 }
            if item.id == openID { score += 2 }
            scores[item.id] = score
            result.rows.append(item)
        }
        result.rows = ordered(result.rows, scores: scores, sort: sort)
        return result
    }

    /// Count active items once for the current owner, independent of the search field.
    func sidebarCounts(owner: VaultOwner) -> [VaultFilter: Int] {
        var counts: [VaultFilter: Int] = [:]
        for item in items where !item.isInTrash && !item.isArchived && owner.includes(item) {
            counts[.allItems, default: 0] += 1
            counts[.type(item.type), default: 0] += 1
            if item.isFavorite { counts[.favorites, default: 0] += 1 }
        }
        return counts
    }

    /// The items of a filter that match the search text, sorted by name unless `sort` says otherwise.
    /// Items in the trash appear in the trash only, archived items in the archive or the trash.
    func items(in filter: VaultFilter, owner: VaultOwner = .all, search: String = "", sort: VaultSort? = nil,
               filters: Set<VaultFilter> = [], detailScores: [String: Int]? = nil) -> [VaultItemSummary] {
        let query = VaultQuery(search, folders: folders)
        var matches = items
            .filter { owner.includes($0) }
            .filter { item in
                // createFilterFunction of the reference: the trash holds every deleted item, the
                // archive the archived ones that are not deleted, and no other list shows either.
                guard filters.allSatisfy(item.matches) else { return false }
                switch filter {
                case .trash: return item.isInTrash
                case .archive: return item.isArchived && !item.isInTrash
                default: break
                }
                guard !item.isInTrash, !item.isArchived else { return false }
                return item.matches(filter)
            }
        var scores: [String: Int] = [:]
        if !query.isEmpty {
            matches = matches.filter { item in
                guard let score = query.resolvedScore(item, scores: detailScores) else { return false }
                scores[item.id] = score
                return true
            }
        }
        return ordered(matches, scores: scores, sort: sort)
    }

    private func ordered(_ matches: [VaultItemSummary], scores: [String: Int], sort: VaultSort?) -> [VaultItemSummary] {
        let byName = matches.sorted {
            if sort == nil, scores[$0.id] != scores[$1.id] {
                return scores[$0.id, default: 0] > scores[$1.id, default: 0]
            }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
        guard let sort else { return byName }
        // Each order is laid over the one before it, the oldest first: equal rows stay as they lie.
        return (sort.earlier + [VaultSort.Key(column: sort.column, isAscending: sort.isAscending)]).reduce(byName) { rows, key in
            rows.sorted { first, second in
                let order = switch key.column {
                case .name: first.name.localizedCaseInsensitiveCompare(second.name)
                // `sortByOwner` compares the identifiers of the organizations, not their names.
                // The items of the user have none and come first.
                case .owner: (first.organizationID ?? "").localizedCaseInsensitiveCompare(second.organizationID ?? "")
                }
                return order == (key.isAscending ? .orderedAscending : .orderedDescending)
            }
        }
    }
}

private extension VaultOwner {
    func includes(_ item: VaultItemSummary) -> Bool {
        switch self {
        case .all: true
        case .user: item.organizationID == nil
        case .organization(let id): item.organizationID == id
        }
    }
}
