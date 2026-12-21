import Foundation

enum SidebarItem: Hashable {
    case all
    case unsorted
    case pinned
    case readLater
    case recent
    case duplicates
    case broken
    case trash
    case folder(UUID)
    case tag(String)
    case filter(UUID)
}
