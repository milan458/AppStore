import AppKit
import SwiftUI

// v1.4 GitHub widget: the click panel, the account form (also used in Settings), and the
// row on the Permissions page.

// MARK: - Panel

struct GitHubDetail: View {
    @ObservedObject private var service = GitHubService.shared
    @ObservedObject private var store = HarborStore.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !service.isConfigured {
                WidgetHeader(kind: .github)
                ScrollView {
                    GitHubAccountView()
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                header
                if let problem = service.problemText {
                    banner(problem)
                }
                if let data = service.snapshot {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            calendar(data)
                            if data.authenticated {
                                section("Needs your review", count: data.reviewCount, items: data.reviewItems, all: service.reviewsURL)
                                section("Your pull requests", count: data.myPRCount, items: data.myPRItems, all: service.pullsURL)
                                section("Assigned issues", count: data.issueCount, items: data.issueItems, all: service.issuesURL)
                                notificationsRow(data)
                            } else {
                                publicNote
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else {
                    VStack(spacing: 8) {
                        if service.loading { ProgressView().controlSize(.small) }
                        Text(service.loading ? "Loading from GitHub…" : "No data yet.")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                footer
            }
        }
        .padding(16)
        .onAppear { service.refreshIfStale() }
    }

    @Environment(\.panelTheme) private var panelTheme
    private var theme: HarborThemeID { panelTheme ?? store.state.widgets.theme }
    private var tint: Color { GitHubPalette.panelTint(theme) }

    private var colors: [Color] {
        let track = Color.primary.opacity(0.09)
        if store.state.widgets.githubGreen {
            return GitHubPalette.green(track: track, onLight: theme.isLight)
        }
        return GitHubPalette.levels(tint: tint, track: track)
    }

    private var header: some View {
        let name = service.snapshot?.login ?? service.login
        let display = service.snapshot?.name ?? ""
        return HStack(spacing: 10) {
            Button {
                GitHubActions.open(service.profileURL)
            } label: {
                HStack(spacing: 10) {
                    GitHubAvatar(image: service.avatar, side: 34)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(display.isEmpty ? name : display).font(.headline).lineLimit(1)
                        Text(service.hasToken ? "@\(name)" : "@\(name) · public data only")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Open your GitHub profile")
            Spacer()
            Button {
                service.refresh()
            } label: {
                if service.loading {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(.borderless)
            .help("Refresh")
            Button {
                GitHubActions.showAccount()
            } label: {
                Image(systemName: "person.crop.circle")
            }
            .buttonStyle(.borderless)
            .help("Account…")
        }
    }

    private func banner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(HarborTheme.accentWarn)
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if service.status == .badToken {
                Button("Account…") { GitHubActions.showAccount() }.controlSize(.small)
            }
        }
        .font(.system(size: 11))
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    private func calendar(_ data: GitHubSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ContributionGrid(weeks: data.weeks, colors: colors, maxWeeks: 30)
                .frame(height: data.authenticated ? 80 : 96)
                .frame(maxWidth: .infinity, alignment: .leading)
            if data.authenticated {
                Text("\(data.totalContributions) contributions in the last year")
                    .font(.system(size: 13, weight: .semibold))
            } else {
                Text("\(data.totalContributions) public events in the last 5 weeks")
                    .font(.system(size: 13, weight: .semibold))
            }
            Text("Today \(data.today) · This week \(data.thisWeek) · Streak \(data.currentStreak) d · Longest \(data.longestStreak) d")
                .font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func section(_ title: String, count: Int, items: [GitHubItem], all: URL?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Text("\(count)")
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(count > 0 ? tint.opacity(0.22) : Color.primary.opacity(0.08)))
                Spacer()
                if count > 0 {
                    Button("Open all") { GitHubActions.open(all) }
                        .buttonStyle(.link).font(.caption)
                }
            }
            if items.isEmpty {
                Text(count > 0 ? "Open GitHub to see them." : "Nothing waiting.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(items.prefix(5)) { item in
                row(item)
            }
            if count > min(items.count, 5) && !items.isEmpty {
                Text("and \(count - min(items.count, 5)) more").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private func ciColor(_ state: String) -> Color {
        switch state {
        case "success": return HarborTheme.accentOK
        case "failure": return HarborTheme.accentDanger
        case "pending": return HarborTheme.accentWarn
        default: return Color.primary.opacity(0.18)
        }
    }

    private func ciHelp(_ state: String) -> String {
        switch state {
        case "success": return "Checks passed"
        case "failure": return "Checks failed"
        case "pending": return "Checks running"
        default: return "No check status"
        }
    }

    private func row(_ item: GitHubItem) -> some View {
        Button {
            GitHubActions.open(URL(string: item.url))
        } label: {
            HStack(spacing: 8) {
                Circle().fill(ciColor(item.ci)).frame(width: 7, height: 7).help(ciHelp(item.ci))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Text("\(item.repo) #\(item.number)\(item.isDraft ? " · draft" : "")")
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

    private func notificationsRow(_ data: GitHubSnapshot) -> some View {
        Button {
            GitHubActions.open(service.notificationsURL)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "bell.fill").foregroundStyle(tint)
                Text("Notifications").font(.system(size: 12, weight: .medium))
                Spacer()
                if data.notificationsAvailable {
                    Text("\(GitHubFormat.count(data.notifications, more: data.notificationsMore)) unread")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                } else {
                    Text("Needs a classic token").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.05)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Open GitHub notifications")
    }

    private var publicNote: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let data = service.snapshot {
                Text("\(data.publicRepos) public repositories · \(data.followers) followers")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(GitHubAccountView.tokenAdds)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Add a Token…") { GitHubActions.showAccount() }.controlSize(.small)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(service.updatedText.isEmpty ? "Not updated yet" : service.updatedText)
            if !service.notes.isEmpty {
                Text(service.notes.joined(separator: " · ")).lineLimit(2)
            }
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
    }
}

struct GitHubAvatar: View {
    let image: NSImage?
    let side: CGFloat

    var body: some View {
        ZStack {
            if let image = image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                Circle().fill(Color.primary.opacity(0.1))
                Image(systemName: "person.fill").font(.system(size: side * 0.45)).foregroundStyle(.secondary)
            }
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75))
    }
}

// MARK: - Account form (panel when not connected, and Settings › Widgets › GitHub)

struct GitHubAccountView: View {
    @ObservedObject private var service = GitHubService.shared
    @ObservedObject private var store = HarborStore.shared
    @State private var tokenText = ""
    @State private var userText = ""
    @State private var baseText = ""
    @State private var baseError = ""

    static let tokenAdds = "A token adds: the full-year contribution calendar (with private work, if your profile shows it), streaks, pull requests waiting for your review, your open pull requests with their CI status, assigned issues and the unread notification count."

    static let permissions = "Read-only access is enough. Fine-grained token: choose the repositories to include, then Repository permissions › Pull requests: Read, Issues: Read, Metadata: Read, and Notifications: Read where GitHub offers it (GitHub does not let fine-grained tokens read notifications yet, so the unread count needs a classic token). Commit statuses: Read is optional and adds CI dots. Classic token: scopes repo, read:user and notifications."

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if service.hasToken {
                identity("Signed in with a token, kept in your macOS Keychain")
                HStack {
                    Button("Disconnect") { service.disconnect() }
                    Button("Refresh") { service.refresh() }.disabled(service.loading)
                    if service.loading { ProgressView().controlSize(.small) }
                    Spacer()
                    Text(service.updatedText).font(.caption).foregroundStyle(.secondary)
                }
                Text("Disconnect deletes the token from the Keychain and removes the cached GitHub data.")
                    .font(.caption).foregroundStyle(.secondary)
                if let problem = service.problemText {
                    Text(problem).font(.caption).foregroundStyle(HarborTheme.accentWarn).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                if !service.login.isEmpty {
                    identity("Public data only (no token)")
                    HStack {
                        Button("Remove") { service.disconnect() }
                        Button("Refresh") { service.refresh() }.disabled(service.loading)
                        Spacer()
                        Text(service.updatedText).font(.caption).foregroundStyle(.secondary)
                    }
                    if let problem = service.problemText {
                        Text(problem).font(.caption).foregroundStyle(HarborTheme.accentWarn).fixedSize(horizontal: false, vertical: true)
                    }
                    Text(GitHubAccountView.tokenAdds)
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Divider()
                }
                tokenForm
                if service.login.isEmpty {
                    Divider()
                    usernameForm
                    Divider()
                    enterpriseForm
                }
            }
            if let error = service.connectError {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear {
            baseText = store.state.widgets.githubBaseURL
        }
    }

    private func identity(_ line: String) -> some View {
        let name = service.snapshot?.login ?? service.login
        return HStack(spacing: 10) {
            GitHubAvatar(image: service.avatar, side: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text("@\(name)").font(.system(size: 13, weight: .semibold))
                Text(line).font(.caption).foregroundStyle(.secondary)
                if service.isEnterprise {
                    Text(service.apiBase).font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }

    private func submitToken() {
        let value = tokenText
        tokenText = ""
        service.connect(token: value)
    }

    private var tokenForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sign in with a personal access token").font(.system(size: 13, weight: .semibold))
            SecureField("Personal access token", text: $tokenText)
                .textFieldStyle(.roundedBorder)
                .onSubmit { submitToken() }
            HStack {
                Button("Connect") { submitToken() }
                    .disabled(tokenText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || service.connecting)
                Button("Create a token…") {
                    NSWorkspace.shared.open(URL(string: service.isEnterprise
                        ? service.webBase + "/settings/personal-access-tokens/new"
                        : GitHubService.tokenPage)!)
                }
                if service.connecting { ProgressView().controlSize(.small) }
            }
            Text(GitHubAccountView.permissions)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("The token is stored only in your macOS Keychain and is sent only to GitHub.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var usernameForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Or start without a token").font(.system(size: 13, weight: .semibold))
            HStack {
                TextField("GitHub username", text: $userText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { service.connectPublic(login: userText) }
                Button("Show Public Data") { service.connectPublic(login: userText) }
                    .disabled(userText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || service.connecting)
            }
            Text("Works at once with public data: your profile and about five weeks of public activity. " + GitHubAccountView.tokenAdds)
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var enterpriseForm: some View {
        DisclosureGroup("GitHub Enterprise (optional)") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    TextField("API base URL", text: $baseText)
                        .textFieldStyle(.roundedBorder)
                    Button("Save") {
                        if let clean = GitHubService.normalisedBase(baseText) {
                            store.state.widgets.githubBaseURL = clean
                            baseText = clean
                            baseError = ""
                        } else {
                            baseError = "Enter an https:// URL."
                        }
                    }
                    Button("Reset") {
                        store.state.widgets.githubBaseURL = GitHubService.defaultBase
                        baseText = GitHubService.defaultBase
                        baseError = ""
                    }
                }
                Text("Default: https://api.github.com. For GitHub Enterprise Server use https://HOSTNAME/api/v3. Your token is sent to this address, so only enter your company's server.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !baseError.isEmpty {
                    Text(baseError).font(.caption).foregroundStyle(.red)
                }
            }
            .padding(.top, 4)
        }
        .font(.system(size: 12))
    }
}

// MARK: - Permissions page row

/// GitHub is not a macOS permission, but it is the one place LagoonDock talks to an account,
/// so the Permissions page shows whether it is connected.
struct GitHubPermissionRow: View {
    @ObservedObject private var service = GitHubService.shared

    private var label: String {
        if service.hasToken { return "Connected" }
        if !service.login.isEmpty { return "Public data only" }
        return "Not connected"
    }

    private var color: Color {
        if service.hasToken { return .green }
        if !service.login.isEmpty { return .blue }
        return .secondary
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: WidgetKind.github.symbol)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.15)))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("GitHub").font(.system(size: 13, weight: .semibold))
                    Text(service.login.isEmpty ? label : "\(label) · @\(service.login)")
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(color.opacity(0.18)))
                        .foregroundStyle(color)
                }
                Text("Optional, for the GitHub widget. LagoonDock sends requests only to GitHub, with your own token, which is kept in the macOS Keychain and nowhere else. Nothing goes to Inertia Projects.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button("Account…") { GitHubActions.showAccount() }
                .controlSize(.small)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)))
    }
}
