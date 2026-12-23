import Foundation
import Testing
import VaultModel

@Suite struct VaultFilterTests {
    @Test func advancedQueriesMatchTheSameFieldsInVaultAndQuickAccess() {
        let vault = VaultContents(items: [
            .init(id: "a", type: .login, name: "Git Team Portal", subtitle: "Martin", folderID: "f",
                  fields: [.username, .verificationCode], attachmentCount: 1,
                  websites: [.init(address: "https://first.example"), .init(address: "https://github.com/team")],
                  passkeys: [.init(credentialID: Data(), rpID: "github.com", userName: "Martin", userHandle: Data())]),
            .init(id: "b", type: .login, name: "Git Private Team Portal test", subtitle: "Martin"),
            .init(id: "c", type: .sshKey, name: "Git Team Key", subtitle: "Martin"),
            .init(id: "d", type: .secureNote, name: "github.com")
        ], folders: [.init(id: "f", name: "Práce Praha")])
        for (text, expected) in [
            ("TYPE:ssh git", ["c"]), ("user:martin -test", ["a"]),
            ("url:github.com", ["a"]), ("\"git team\" type:login", ["a"]),
            ("„git team“ -type:login", ["c"]), ("folder:\"Prace Praha\" has:totp", ["a"]),
            ("has:passkey has:attachment", ["a"]), ("https://first.example", ["a"]),
            ("user:martin -has:totp", ["b"]), ("type:note url:github.com", []),
            ("folder:missing", []), ("type:ssh has:totp", [])
        ] {
            #expect(vault.quickAccessRows(search: text).map(\.id) == expected)
            #expect(vault.searchResults(text, preferred: .favorites, owner: .user, openID: nil,
                                        filters: [], sort: nil).rows.map(\.id) == expected)
        }
    }

    @Test func queryCompletionKeepsQuotedAndUnfinishedTextEditable() {
        let folders = [VaultFolder(id: "f", name: "Práce Praha")]
        let text = "git folder:pra"
        let suggestions = VaultQuery.suggestions(for: text, folders: folders)
        #expect(suggestions == ["folder:\"Práce Praha\""])
        #expect(VaultQuery.suggestions(for: "git has:t", folders: []) == ["has:totp"])
        #expect(VaultQuery.suggestions(for: "-type:s", folders: []) == ["-type:ssh"])
        let split = VaultQuery.splitInput(VaultQuery.completing(text, with: suggestions.first ?? ""))
        #expect(split.tokens == suggestions)
        #expect(split.input == "git ")
        #expect(VaultQuery.splitInput("folder:\"Work in ").tokens.isEmpty)
        #expect(VaultQuery.splitInput("user:martin").tokens.isEmpty)
        #expect(VaultQuery.splitInput("user:martin", submit: true).tokens == ["user:martin"])
        #expect(VaultQuery.splitInput("type:ssh -test \"Git Team\" ").input == "\"Git Team\" ")
        #expect(VaultQuery.splitInput("https://example.test has:bad ").tokens.isEmpty)
    }

    @Test func globalSearchBoostsSidebarMatchesWithoutHidingBetterHits() {
        let vault = VaultContents(items: [
            .init(id: "other", type: .login, name: "Git Alpha", organizationID: "org"),
            .init(id: "ssh", type: .sshKey, name: "Git Zulu", isFavorite: true),
            .init(id: "weak", type: .sshKey, name: "Other"),
            .init(id: "exact", type: .login, name: "Git"),
            .init(id: "old", type: .login, name: "Git", isInTrash: true)
        ], folders: [])
        func search(_ filters: [SearchFacet] = [], preferred: VaultFilter = .type(.sshKey)) -> VaultSearchResults {
            vault.searchResults("git", preferred: preferred, owner: .user, openID: nil,
                                filters: filters, sort: nil, detailScores: ["weak": 1])
        }
        let results = search()
        #expect(results.rows.map(\.id) == ["ssh", "exact", "other", "weak"])
        #expect(results.counts[.type(.sshKey)] == 2)
        #expect(results.counts[.deleted] == 1)
        #expect(search([.favorite]).rows.map(\.id) == ["ssh"])
        #expect(search([.owner(.organization("org"))]).rows.map(\.id) == ["other"])
        #expect(search([.deleted]).rows.map(\.id) == ["old"])
        #expect(search(preferred: .trash).rows.count == 5)
        #expect(search(preferred: .folder("missing")).rows.count == 4)
    }

    @Test func resultFacetsCountOnlyRemainingMatchesAndClearWithTheQuery() {
        let vault = VaultContents(items: [
            .init(id: "z", type: .login, name: "Team Z", folderID: "f", fields: [.verificationCode],
                  attachmentCount: 1, organizationID: "org", collectionIDs: ["c"]),
            .init(id: "a", type: .login, name: "Team A"),
            .init(id: "x", type: .secureNote, name: "Team X", isArchived: true)
        ], folders: [])
        func search(_ text: String, _ filters: [SearchFacet]) -> VaultSearchResults {
            vault.searchResults(text, preferred: .folder("missing"), owner: .all,
                                openID: "z", filters: filters, sort: nil)
        }
        let results = search("team", [])
        #expect(results.rows.map(\.id) == ["z", "a"])
        #expect(results.counts[.code] == 1)
        #expect(results.counts[.attachment] == 1)
        #expect(results.counts[.archived] == 1)
        #expect(!results.availableFilters(excluding: []).contains(.type(.login)))
        #expect(results.availableFilters(excluding: []).contains(.archived))
        #expect(!search("team", [.code]).availableFilters(excluding: [.code]).contains(.code))
        #expect(search("team", [.collection("c"), .code, .folder("f")]).rows.map(\.id) == ["z"])
        #expect(search("team", [.owner(.user)]).counts[.attachment] == nil)
        #expect(search("team", [.archived]).rows.map(\.id) == ["x"])
        #expect(search("  ", [.code]).rows.isEmpty)
    }

    @Test func searchCombinesTermsRanksDomainsAndRespectsFilters() {
        let rows = [
            VaultItemSummary(id: "a", type: .login, name: "Alpha", subtitle: "martin", folderID: "f",
                             websites: [.init(address: "https://first.example"), .init(address: "https://účty.example")],
                             organizationID: "org", collectionIDs: ["team"]),
            VaultItemSummary(id: "b", type: .login, name: "Účty", subtitle: "Martin", isFavorite: true),
            VaultItemSummary(id: "c", type: .login, name: "Účty Martin", isArchived: true)
        ]
        let vault = VaultContents(items: rows, folders: [])
        let text = "  MARTIN   ucty "
        #expect(vault.items(in: .allItems, search: text).map(\.id) == ["b", "a"])
        #expect(vault.quickAccessRows(search: text).map(\.id) == ["b", "a"])
        #expect(vault.items(in: .type(.login), owner: .organization("org"), search: text,
                            filters: [.folder("f"), .collection("team")]).map(\.id) == ["a"])
        #expect(vault.items(in: .allItems, search: text, filters: [.type(.login), .favorites]).map(\.id) == ["b"])
        #expect(vault.items(in: .archive, search: text).map(\.id) == ["c"])
        #expect(vault.items(in: .allItems, search: "alpha missing").isEmpty)
    }

    let contents = VaultContents(
        items: [
            VaultItemSummary(id: "1", type: .login, name: "Example Mail", subtitle: "test.user@example.com", isFavorite: true),
            VaultItemSummary(id: "2", type: .card, name: "Example Card", subtitle: "Visa, *4242"),
            VaultItemSummary(id: "3", type: .login, name: "example shop", subtitle: "shopper", folderID: "f1"),
            VaultItemSummary(id: "4", type: .login, name: "Example Deleted Login", isFavorite: true, folderID: "f1", isInTrash: true),
            VaultItemSummary(id: "5", type: .secureNote, name: "Árvíz note"),
        ],
        folders: [VaultFolder(id: "f1", name: "Shopping")])

    private func names(_ filter: VaultFilter, search: String = "") -> [String] {
        contents.items(in: filter, search: search).map(\.name)
    }

    @Test func theQuickAccessListsAreTheFavouritesAndAllItemsOrTheSearchResults() {
        let lists = contents.quickAccessSections(search: "")
        #expect(lists.map(\.kind) == [.favorites, .allItems])
        // The deleted favourite is in neither list.
        #expect(lists[0].items.map(\.name) == ["Example Mail"])
        #expect(lists[1].items.map(\.name) == ["Árvíz note", "Example Card", "Example Mail", "example shop"])
        // The favourite is a row of its own in each list.
        #expect(lists[0].rows.map(\.id) == ["favorites/1"])
        #expect(lists[1].rows.map(\.id) == ["allItems/5", "allItems/2", "allItems/1", "allItems/3"])

        let found = contents.quickAccessSections(search: " shop ")
        #expect(found.map(\.kind) == [.searchResults])
        #expect(found[0].items.map(\.name) == ["example shop"])
        #expect(contents.quickAccessSections(search: "zzzz").isEmpty)

        // No favourites: one list. An item that cannot be decrypted is in none.
        let plain = VaultContents(items: [
            VaultItemSummary(id: "1", type: .login, name: "Example Mail"),
            VaultItemSummary(id: "2", type: .login, name: "", isUndecryptable: true),
            VaultItemSummary(id: "3", type: .login, name: "Example Archived", isArchived: true),
        ], folders: [])
        #expect(plain.quickAccessSections(search: "").map(\.kind) == [.allItems])
        #expect(plain.quickAccessSections(search: "").first?.items.map(\.id) == ["1"])
        #expect(VaultContents(items: [], folders: []).quickAccessSections(search: "").isEmpty)
    }

    @Test func sidebarCountsFollowTheActiveOwnerAndExcludeArchivedAndDeletedItems() {
        var vault = contents
        vault.items.append(VaultItemSummary(id: "6", type: .card, name: "Archived", isArchived: true))
        vault.items.append(VaultItemSummary(id: "7", type: .login, name: "Team", organizationID: "org"))
        for owner in [VaultOwner.all, .user, .organization("org"), .organization("empty")] {
            let counts = vault.sidebarCounts(owner: owner)
            for filter in [VaultFilter.allItems, .favorites, .type(.login), .type(.card), .type(.secureNote)] {
                #expect(counts[filter, default: 0] == vault.items(in: filter, owner: owner).count)
            }
        }
    }

    @Test func allItemsAreSortedByNameWithoutTheTrash() {
        #expect(names(.allItems) == ["Árvíz note", "Example Card", "Example Mail", "example shop"])
    }

    @Test func compactQuickAccessKeepsRankingAndListsEachItemOnce() {
        let rows = contents.quickAccessRows(search: "")
        #expect(rows.map(\.item.id) == ["1", "5", "2", "3"])
        #expect(rows.first?.id == "1")
        #expect(contents.quickAccessRows(search: "shop").map(\.id) == ["3"])
        #expect(contents.quickAccessRows(search: "unmatched").isEmpty)

        var vault = contents
        vault.items[0].websites = [.init(address: "https://mail.example.test")]
        let suggestions = vault.quickAccessRows(search: "", page: "https://mail.example.test/login")
        #expect(suggestions.first?.id == rows.first?.id)
        #expect(suggestions.filter { $0.item.id == "1" }.count == 1)
        #expect(Set(suggestions.map(\.item.id)) == Set(rows.map(\.item.id)))
        vault.items[0].isFavorite = false
        #expect(vault.quickAccessRows(search: "Mail").first?.id == rows.first?.id)
    }

    @Test func aClickOnTheNameColumnTurnsTheOrder() {
        let down = contents.items(in: .allItems, sort: VaultSort(column: .name, isAscending: false)).map(\.name)
        #expect(down == ["example shop", "Example Mail", "Example Card", "Árvíz note"])
        let up = contents.items(in: .allItems, sort: VaultSort(column: .name, isAscending: true)).map(\.name)
        #expect(up == names(.allItems))
    }

    @Test func anOrderByOwnerKeepsTheOrderThatWasThereForTheRowsOfOneOwner() {
        let vault = VaultContents(items: [
            VaultItemSummary(id: "1", type: .login, name: "Alpha"),
            VaultItemSummary(id: "2", type: .login, name: "Bravo", organizationID: "org-b"),
            VaultItemSummary(id: "3", type: .login, name: "Cedar"),
            VaultItemSummary(id: "4", type: .login, name: "Delta", organizationID: "org-a"),
            VaultItemSummary(id: "5", type: .login, name: "Echo", organizationID: "org-b"),
        ], folders: [])
        func names(_ sort: VaultSort?) -> [String] { vault.items(in: .allItems, sort: sort).map(\.name) }

        // Name, name again: downwards. Then the owner: the items of the user first, then the
        // organizations by their identifiers, and each group still downwards by name.
        var sort = VaultSort.afterClick(on: .name, from: nil)
        #expect(names(sort) == ["Alpha", "Bravo", "Cedar", "Delta", "Echo"])
        sort = .afterClick(on: .name, from: sort)
        #expect(names(sort) == ["Echo", "Delta", "Cedar", "Bravo", "Alpha"])
        sort = .afterClick(on: .owner, from: sort)
        #expect(sort.column == .owner && sort.isAscending)
        #expect(names(sort) == ["Cedar", "Alpha", "Delta", "Echo", "Bravo"])
        // The owner again turns the groups round and leaves the rows of a group as they lie.
        sort = .afterClick(on: .owner, from: sort)
        #expect(names(sort) == ["Echo", "Bravo", "Delta", "Cedar", "Alpha"])
        // Back to the name: upwards, and no earlier order of the name is kept.
        sort = .afterClick(on: .name, from: sort)
        #expect(names(sort) == ["Alpha", "Bravo", "Cedar", "Delta", "Echo"])
        #expect(sort.earlier == [VaultSort.Key(column: .owner, isAscending: false)])
        // The owner with no order before it: the rows of a group are in name order.
        #expect(names(.afterClick(on: .owner, from: nil)) == ["Alpha", "Cedar", "Delta", "Bravo", "Echo"])
    }

    @Test func theTrashHoldsOnlyDeletedItems() {
        #expect(names(.trash) == ["Example Deleted Login"])
        #expect(names(.favorites) == ["Example Mail"])
        #expect(names(.folder("f1")) == ["example shop"])
    }

    @Test func anArchivedItemShowsInTheArchiveOnlyAndInTheTrashOnceDeleted() {
        var contents = contents
        contents.apply(.archive, to: "1")
        #expect(contents.items(in: .archive).map(\.name) == ["Example Mail"])
        #expect(!contents.items(in: .allItems).map(\.name).contains("Example Mail"))
        #expect(contents.items(in: .favorites).isEmpty)
        #expect(contents.items(in: .type(.login)).map(\.name) == ["example shop"])

        contents.apply(.moveToTrash, to: "1")
        #expect(contents.items(in: .archive).isEmpty)
        #expect(contents.items(in: .trash).map(\.name) == ["Example Deleted Login", "Example Mail"])
        // A restored item goes back to the archive.
        contents.apply(.restore, to: "1")
        #expect(contents.items(in: .archive).map(\.name) == ["Example Mail"])
    }

    @Test func aChangeAppliesOnlyToAnItemInTheRightState() {
        let mail = contents.items[0], deleted = contents.items[3]
        #expect(mail.allows(.favorite(false)) && !mail.allows(.favorite(true)))
        #expect(mail.allows(.archive) && !mail.allows(.unarchive))
        #expect(mail.allows(.moveToTrash) && !mail.allows(.restore) && !mail.allows(.deletePermanently))
        #expect(deleted.allows(.restore) && deleted.allows(.deletePermanently))
        #expect(!deleted.allows(.moveToTrash) && !deleted.allows(.archive) && !deleted.allows(.unarchive))

        var contents = contents
        contents.apply(.deletePermanently, to: "4")
        #expect(contents.items.map(\.id) == ["1", "2", "3", "5"])
        contents.apply(.favorite(false), to: "missing")
        #expect(contents.items.count == 4)
    }

    @Test func filtersByTypeAndFolder() {
        #expect(names(.type(.login)) == ["Example Mail", "example shop"])
        #expect(names(.type(.identity)).isEmpty)
        #expect(names(.folder(nil)) == ["Árvíz note", "Example Card", "Example Mail"])
        #expect(names(.archive).isEmpty)
    }

    @Test func theHostOfAWebsiteFollowsBitwardensRule() {
        #expect(VaultItemSummary.websiteHost(of: "https://Mail.Example.com/login?x=1") == "mail.example.com")
        #expect(VaultItemSummary.websiteHost(of: "http://intranet.example.local") == "intranet.example.local")
        #expect(VaultItemSummary.websiteHost(of: "shop.example.com/path") == "shop.example.com")
        #expect(VaultItemSummary.websiteHost(of: "localhost") == nil)
        #expect(VaultItemSummary.websiteHost(of: "androidapp://com.example.app") == nil)
        #expect(VaultItemSummary.websiteHost(of: "https://hidden.onion") == nil)
        #expect(VaultItemSummary.websiteHost(of: "") == nil)
    }

    @Test func searchLooksInTheNameAndTheSubtitleWithoutCase() {
        #expect(names(.allItems, search: "MAIL") == ["Example Mail"])
        #expect(names(.allItems, search: "visa") == ["Example Card"])
        #expect(names(.allItems, search: "  shop ") == ["example shop"])
        #expect(names(.allItems, search: "zzzz-no-results").isEmpty)
        #expect(names(.trash, search: "deleted") == ["Example Deleted Login"])
    }
}
