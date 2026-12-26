import SwiftUI

/// v1.2 sidebar › Rediscover: this week's links that were saved and never opened.
struct RediscoverView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: LibraryStore
    @ObservedObject private var rediscover = Rediscover.shared
    @AppStorage(Prefs.rediscoverNotify) private var notify = false

    var body: some View {
        let items = rediscover.current(in: store)
        if items.isEmpty {
            EmptyStateView(symbol: "clock.arrow.circlepath", title: "Nothing waiting this week",
                           message: "Once a week, Savelark picks up to \(Resurfacing.count) links you saved more than a week ago and never opened.")
        } else {
            ScrollView {
                LazyVStack(spacing: 10) {
                    ForEach(items) { b in row(b) }
                    if !notify {
                        HStack {
                            Text("Want a reminder when new ones are picked?").foregroundStyle(.secondary)
                            Button("Notify Me Weekly") {
                                notify = true
                                Notifier.shared.requestPermission()
                            }
                            .buttonStyle(.link)
                        }
                        .font(.callout)
                        .padding(.top, 8)
                    }
                }
                .padding(18)
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func row(_ b: Bookmark) -> some View {
        HStack(spacing: 14) {
            RemoteImage(url: b.imageURL) {
                ZStack {
                    Color.secondary.opacity(0.08)
                    FaviconView(bookmark: b, size: 28)
                }
            }
            .frame(width: 120, height: 63)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(b.displayTitle).font(.headline).lineLimit(2)
                if !b.summary.isEmpty { Text(b.summary).font(.callout).foregroundStyle(.secondary).lineLimit(1) }
                Text("\(b.host) · saved \(b.createdAt.relativeDescription)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                HStack(spacing: 6) {
                    Button("Read") { app.openReader(b.id) }.help("Open in Reader")
                    Button("Open") { app.open([b]) }.buttonStyle(.borderedProminent)
                }
                HStack(spacing: 10) {
                    Button("Not Now") { store.postponeResurfacing([b.id], until: Date().addingTimeInterval(Resurfacing.snooze)) }
                        .help("Hide it for two months")
                    Button("Don’t Suggest") { store.postponeResurfacing([b.id], until: Date.distantFuture) }
                        .help("Keep the bookmark, but never suggest it again")
                    Button { store.trash([b.id]) } label: { Image(systemName: "trash") }
                        .help("Move to Trash")
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
            .fixedSize()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .contextMenu { BookmarkMenu(ids: [b.id]) }
    }
}
