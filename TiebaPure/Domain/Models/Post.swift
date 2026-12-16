import Foundation

struct ThreadPage: Equatable, Sendable {
    var thread: ThreadSummary
    var forum: Forum
    var mainPost: Post?
    var posts: [Post]
    var currentPage: Int
    var totalPage: Int
    var hasMore: Bool
    /// The service omitted the complete first floor, so the main post shown
    /// here comes from the already-visible list summary.
    var mainPostIsSummaryFallback: Bool = false
    /// Whether the signed-in account has this thread collected, as reported by
    /// the thread page itself — the collection lives on the account only.
    var isCollected: Bool = false
}

struct ThreadMainPostFallback: Equatable, Hashable, Sendable {
    let threadID: Int64
    let postID: UInt64?
    let author: UserSummary
    let createdAt: Date?
    let blocks: [ContentBlock]
    let likeCount: Int
    let isLiked: Bool

    init?(thread: ThreadSummary) {
        guard thread.blocks.isEmpty == false else { return nil }
        threadID = thread.id
        postID = thread.firstPostID
        author = thread.author
        createdAt = thread.createdAt
        blocks = thread.blocks
        likeCount = thread.likeCount
        isLiked = thread.isLiked
    }

    func post(for requestedThreadID: Int64) -> Post? {
        guard requestedThreadID == threadID, blocks.isEmpty == false else { return nil }
        return Post(
            id: postID ?? 0,
            threadID: threadID,
            floor: 1,
            author: author,
            ipAddress: author.ipAddress,
            createdAt: createdAt,
            blocks: blocks,
            subpostCount: 0,
            likeCount: likeCount,
            isLiked: isLiked,
            previewSubposts: []
        )
    }

    func hash(into hasher: inout Hasher) {
        // Route identity only needs stable source identity. Unequal summaries
        // may share a hash; Equatable still compares their complete content.
        hasher.combine(threadID)
        hasher.combine(postID)
        hasher.combine(author)
        hasher.combine(createdAt)
        hasher.combine(blocks.count)
    }
}

enum ThreadPageMainPostPolicy {
    static func mainPost(in page: ThreadPage) -> Post? {
        page.mainPost ?? page.posts.first { $0.floor == 1 }
    }

    static func needsFirstPageRecovery(_ page: ThreadPage, requestedPage: Int) -> Bool {
        requestedPage == 1
            && mainPost(in: page) == nil
    }

    static func merging(
        _ incoming: ThreadPage,
        previousMainPost: Post?,
        previousMainPostIsSummaryFallback: Bool = false,
        requestedPage: Int
    ) -> ThreadPage {
        var merged = incoming
        if let incomingMainPost = mainPost(in: incoming) {
            merged.mainPost = incomingMainPost
        } else if let previousMainPost {
            // A refresh or pagination response must not erase a main post the
            // reader has already displayed just because one response omits it.
            merged.mainPost = previousMainPost
            merged.mainPostIsSummaryFallback = previousMainPostIsSummaryFallback
        }
        return merged
    }

    static func applyingFallback(
        _ fallback: ThreadMainPostFallback?,
        to page: ThreadPage,
        threadID: Int64
    ) -> ThreadPage {
        guard mainPost(in: page) == nil,
              let fallbackPost = fallback?.post(for: threadID) else { return page }
        var resolved = page
        resolved.mainPost = fallbackPost
        resolved.mainPostIsSummaryFallback = true
        return resolved
    }
}

/// The 楼中楼 preview on a thread page is rendered by the service for the
/// requested sort. Under 热门 (`r=2`) it downgrades a 楼中楼 image or video
/// attachment to the bare text `[图片]` / `[视频]`, while 正序 and 倒序 return
/// the real media blocks for the very same reply. The floor endpoint keeps
/// answering with the rich blocks regardless of sort, so a preview that
/// carries only the placeholder is re-read from there before it is shown.
enum SubpostMediaHydrationPolicy {
    /// A page can hold many floors with media replies; the preview shows three
    /// replies per floor, so re-reading every one of them would turn a page
    /// load into dozens of requests. The bound keeps the cost of one page in
    /// the same order as the page request itself.
    static let maximumPostsPerPage = 6

    static func needsHydration(_ post: Post) -> Bool {
        guard post.previewSubposts.isEmpty == false else { return false }
        return post.previewSubposts.contains { subpost in
            let hasMedia = subpost.blocks.contains { block in
                switch block {
                case .image, .video:
                    return true
                default:
                    return false
                }
            }
            guard hasMedia == false else { return false }
            return subpost.blocks.contains { block in
                guard case let .text(text) = block else { return false }
                return text.contains(InlineMediaPlaceholder.image)
                    || text.contains(InlineMediaPlaceholder.video)
            }
        }
    }

    /// Replaces only the blocks of a reply the floor endpoint answered for.
    /// Author, time, floor and the local like state all stay as the list showed
    /// them: the re-read exists to restore media, not to overwrite a tap that
    /// happened after the page landed.
    static func merging(_ hydrated: [Subpost], into post: Post) -> Post {
        guard hydrated.isEmpty == false else { return post }
        var byID: [UInt64: Subpost] = [:]
        for subpost in hydrated where byID[subpost.id] == nil {
            byID[subpost.id] = subpost
        }
        var result = post
        result.previewSubposts = post.previewSubposts.map { subpost in
            guard let replacement = byID[subpost.id] else { return subpost }
            var merged = subpost
            merged.blocks = replacement.blocks
            return merged
        }
        return result
    }

    /// Applies `merging` to the replies and the main post of one page.
    static func merging(_ hydrated: [UInt64: [Subpost]], into page: ThreadPage) -> ThreadPage {
        guard hydrated.isEmpty == false else { return page }
        var result = page
        result.posts = page.posts.map { merging(hydrated[$0.id] ?? [], into: $0) }
        result.mainPost = page.mainPost.map { merging(hydrated[$0.id] ?? [], into: $0) }
        return result
    }
}

enum ThreadReplySort: Int, CaseIterable, Identifiable, Sendable {
    case hot = 2
    case ascending = 0
    case descending = 1

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .hot:
            return "热门"
        case .ascending:
            return "正序"
        case .descending:
            return "倒序"
        }
    }
}

enum ThreadDescendingPaginationPolicy {
    static func serverPage(logicalPage: Int, totalPage: Int) -> Int {
        guard totalPage > 0 else { return 1 }
        return max(totalPage - max(logicalPage, 1) + 1, 1)
    }

    static func normalized(_ page: ThreadPage, logicalPage: Int) -> ThreadPage {
        var result = page
        result.posts = displayOrder(page.posts)
        result.currentPage = max(logicalPage, 1)
        result.hasMore = result.currentPage < max(result.totalPage, 1)
        return result
    }

    static func displayOrder<Element>(_ elements: [Element]) -> [Element] {
        Array(elements.reversed())
    }
}

struct Post: Identifiable, Equatable, Codable, Sendable {
    var id: UInt64
    var threadID: Int64
    var floor: Int
    var author: UserSummary
    var ipAddress: String?
    var createdAt: Date?
    var blocks: [ContentBlock]
    var subpostCount: Int
    var likeCount: Int
    var isLiked: Bool = false
    var previewSubposts: [Subpost]

    var contentPreview: String {
        blocks.compactMap(\.plainText).joined()
    }
}

struct Subpost: Identifiable, Equatable, Codable, Sendable {
    var id: UInt64
    var floor: Int
    var author: UserSummary
    var ipAddress: String?
    var blocks: [ContentBlock]
    var createdAt: Date?
    var likeCount: Int
    var isLiked: Bool = false
}

enum TiebaLikeObjectType: Int, Equatable, Sendable {
    case thread = 3
    case post = 1
    case subpost = 2
}
