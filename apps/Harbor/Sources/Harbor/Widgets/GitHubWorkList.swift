import SwiftUI

// v1.12: every open pull request and issue, with search and filters, in the GitHub panel.

enum GitHubFilter: String, CaseIterable, Identifiable {
    case all, review, mine, issues, failing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "All"
        case .review: return "To review"
        case .mine: return "My PRs"
        case .issues: return "Issues"
        case .failing: return "Failing"
        }
    }
}

/// One heading and the rows under it.
struct GitHubGroup: Identifiable, Equatable {
    var kind: GitHubFilter
    var title: String
    /// How many GitHub says there are, which can be more than were loaded.
    var count: Int
    var loaded: Int
    var items: [GitHubItem]

    var id: String { kind.rawValue }
}

extension GitHubSnapshot {
    /// What the panel lists for a filter and a search. With neither, empty groups stay so the
    /// panel can say that nothing is waiting.
    func groups(_ filter: GitHubFilter, search: String) -> [GitHubGroup] {
        let words = search.lowercased().split(separator: " ").map { String($0) }
        let everything = [
            GitHubGroup(kind: .review, title: "Needs your review", count: reviewCount, loaded: reviewItems.count, items: reviewItems),
            GitHubGroup(kind: .mine, title: "Your pull requests", count: myPRCount, loaded: myPRItems.count, items: myPRItems),
            GitHubGroup(kind: .issues, title: "Assigned issues", count: issueCount, loaded: issueItems.count, items: issueItems)
        ]
        var result: [GitHubGroup] = []
        for var group in everything {
            if filter == .failing {
                group.items = group.items.filter { $0.ci == "failure" }
            } else if filter != .all && filter != group.kind {
                continue
            }
            if !words.isEmpty {
                group.items = group.items.filter { item in
                    let text = "\(item.title) \(item.repo) #\(item.number)".lowercased()
                    return words.allSatisfy { text.contains($0) }
                }
            }
            if group.items.isEmpty && (filter == .failing || !words.isEmpty) { continue }
            result.append(group)
        }
        return result
    }
}

/// The filters and the rows. The panel around it scrolls.
struct GitHubWorkList: View {
    let data: GitHubSnapshot
    let tint: Color
    @Binding var filter: GitHubFilter
    @Binding var search: String
    let link: (GitHubFilter) -> URL?

    var body: some View {
        let groups = data.groups(filter, search: search)
        LazyVStack(alignment: .leading, spacing: 4) {
            searchField
            chips.padding(.bottom, 4)
            if groups.isEmpty {
                Text(search.isEmpty ? "No failing checks." : "Nothing matches “\(search)”.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            }
            ForEach(groups) { group in
                heading(group)
                if group.items.isEmpty {
                    Text(group.count > 0 ? "Open GitHub to see them." : "Nothing waiting.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(group.items) { item in
                    GitHubRow(item: item)
                }
                if filter != .failing && search.isEmpty && group.count > group.loaded && group.loaded > 0 {
                    Text("Showing the newest \(group.loaded) of \(group.count).")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search title, repository or number", text: $search)
                .textFieldStyle(.plain)
            if !search.isEmpty {
                Button { search = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .help("Clear")
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.07)))
    }

    private var chips: some View {
        HStack(spacing: 5) {
            ForEach(GitHubFilter.allCases) { option in
                let on = option == filter
                Button { filter = option } label: {
                    Text(option.title)
                        .font(.system(size: 11, weight: on ? .semibold : .medium))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(on ? tint.opacity(0.28) : Color.primary.opacity(0.07)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(option == .failing ? "Pull requests whose checks failed, among the newest 50 in each list" : option.title)
            }
            Spacer(minLength: 0)
        }
    }

    private func heading(_ group: GitHubGroup) -> some View {
        let narrowed = filter == .failing || !search.isEmpty
        let count = narrowed ? group.items.count : group.count
        return HStack(spacing: 6) {
            Text(group.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            Text("\(count)")
                .font(.system(size: 10, weight: .semibold))
                .padding(.horizontal, 6).padding(.vertical, 1)
                .background(Capsule().fill(count > 0 ? tint.opacity(0.22) : Color.primary.opacity(0.08)))
            Spacer()
            if group.count > 0 {
                Button("Open on GitHub") { GitHubActions.open(link(group.kind)) }
                    .buttonStyle(.link).font(.caption)
            }
        }
        .padding(.top, 6)
    }
}

struct GitHubRow: View {
    let item: GitHubItem

    var body: some View {
        Button {
            GitHubActions.open(URL(string: item.url))
        } label: {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 7, height: 7).help(checks)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text("\(item.repo) #\(String(item.number))\(item.isDraft ? " · draft" : "")")
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(GitHubFormat.age(item.updatedAt)).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            .padding(.vertical, 3)
            .padding(.horizontal, 6)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.primary.opacity(0.04)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open in the browser")
    }

    private var color: Color {
        switch item.ci {
        case "success": return HarborTheme.accentOK
        case "failure": return HarborTheme.accentDanger
        case "pending": return HarborTheme.accentWarn
        default: return Color.primary.opacity(0.18)
        }
    }

    private var checks: String {
        switch item.ci {
        case "success": return "Checks passed"
        case "failure": return "Checks failed"
        case "pending": return "Checks running"
        default: return "No check status"
        }
    }
}
