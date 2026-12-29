import SwiftUI

struct SubpostPreviewView: View {
    let subposts: [Subpost]
    let totalCount: Int
    let threadAuthorID: Int64?
    let onOpenAll: (() -> Void)?
    let onOpenUser: ((UserSummary) -> Void)?
    let onOpenTiebaRoute: ((ExternalRoute) -> Void)?

    init(
        subposts: [Subpost],
        totalCount: Int,
        threadAuthorID: Int64?,
        onOpenAll: (() -> Void)? = nil,
        onOpenUser: ((UserSummary) -> Void)? = nil,
        onOpenTiebaRoute: ((ExternalRoute) -> Void)? = nil
    ) {
        self.subposts = Array(subposts.prefix(3))
        // Local block rules can empty the preview while the floor still owns
        // replies, so the count must never fall below what is displayed.
        self.totalCount = max(totalCount, subposts.count)
        self.threadAuthorID = threadAuthorID
        self.onOpenAll = onOpenAll
        self.onOpenUser = onOpenUser
        self.onOpenTiebaRoute = onOpenTiebaRoute
    }

    var body: some View {
        if subposts.isEmpty == false || (totalCount > 0 && onOpenAll != nil) {
            VStack(alignment: .leading, spacing: SubpostPreviewLayout.openAllTopSpacing) {
                VStack(alignment: .leading, spacing: SubpostPreviewLayout.rowSpacing) {
                    ForEach(subposts) { subpost in
                        SubpostInlineRow(
                            subpost: subpost,
                            threadAuthorID: threadAuthorID,
                            lineLimit: ThreadContentDisplayPolicy.detailLineLimit,
                            onOpenUser: onOpenUser,
                            onOpenTiebaRoute: onOpenTiebaRoute
                        )
                    }
                }

                if totalCount > 0, let onOpenAll {
                    Button {
                        onOpenAll()
                    } label: {
                        HStack(spacing: 2) {
                            Text("查看全部\(totalCount)条回复")
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                        }
                        .font(.footnote)
                        .foregroundStyle(TiebaPureTheme.ColorToken.primaryAccent)
                        .frame(
                            maxWidth: .infinity,
                            minHeight: SubpostPreviewLayout.openAllVisualMinHeight,
                            alignment: .leading
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .contentShape(
                        .interaction,
                        Rectangle().inset(by: -SubpostPreviewLayout.openAllHitExpansion)
                    )
                    .accessibilityLabel("查看全部\(totalCount)条回复")
                }
            }
            .padding(.horizontal, TiebaPureTheme.Spacing.sm)
            .padding(.top, ThreadReplyLayout.previewTopPadding)
            .padding(.bottom, ThreadReplyLayout.previewBottomPadding)
            .background(
                RoundedRectangle(cornerRadius: TiebaPureTheme.Radius.media, style: .continuous)
                    .fill(TiebaPureTheme.ColorToken.readerTertiarySurface)
            )
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("thread-subpost-preview")
        }
    }
}

enum SubpostPreviewLayout {
    static let rowSpacing: CGFloat = TiebaPureTheme.Spacing.xs
    static let openAllTopSpacing: CGFloat = TiebaPureTheme.Spacing.xxs
    static let openAllVisualMinHeight: CGFloat = 30
    static let openAllHitHeight: CGFloat = 36
    static let openAllHitExpansion = (openAllHitHeight - openAllVisualMinHeight) / 2
    static let imageMaxHeight: CGFloat = 160
    static let imageMaxWidth: CGFloat = 200
}

struct SubpostInlineRow: View {
    @Environment(\.readingPreferences) private var readingPreferences

    let subpost: Subpost
    let threadAuthorID: Int64?
    var lineLimit: Int = ThreadContentDisplayPolicy.detailLineLimit
    var onOpenUser: ((UserSummary) -> Void)?
    var onOpenTiebaRoute: ((ExternalRoute) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: TiebaPureTheme.Spacing.xxs) {
            InlineContentText(
                blocks: textBlocks,
                style: .subpost,
                lineLimit: lineLimit,
                readerFontSize: readingPreferences.fontSize,
                readerFontFamily: readingPreferences.fontFamily,
                readerLineSpacing: readingPreferences.lineSpacing,
                prefixParts: SubpostInlinePrefix.parts(
                    author: subpost.author,
                    isThreadAuthor: isThreadAuthor
                ),
                allowsTextSelection: ThreadContentInteractionPolicy.allowsTextSelection(
                    for: lineLimit
                ),
                accessibilityIdentifier: "thread-subpost-preview-text",
                onOpenUser: onOpenUser,
                onOpenTiebaRoute: onOpenTiebaRoute
            )
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)

            if images.isEmpty == false {
                ForEach(Array(images.enumerated()), id: \.offset) { index, image in
                    ImageViewer(
                        image: image,
                        galleryImages: images,
                        galleryIndex: index,
                        maxDisplayWidth: SubpostPreviewLayout.imageMaxWidth,
                        maxDisplayHeight: SubpostPreviewLayout.imageMaxHeight
                    )
                }
            }
        }
    }

    private var isThreadAuthor: Bool {
        guard let threadAuthorID else { return false }
        return threadAuthorID != 0 && subpost.author.id == threadAuthorID
    }

    private var textBlocks: [ContentBlock] {
        subpost.blocks.compactMap { block -> ContentBlock? in
            switch block {
            case .image:
                return nil
            case let .text(text):
                if images.isEmpty == false {
                    let cleaned = text.replacingOccurrences(of: "[图片]", with: "")
                    return cleaned.isEmpty ? nil : .text(cleaned)
                }
                return .text(text)
            default:
                return block
            }
        }
    }

    private var images: [ImageContent] {
        subpost.blocks.compactMap {
            if case let .image(image) = $0 {
                return image
            }
            return nil
        }
    }
}

enum SubpostInlinePrefix {
    static func parts(author: UserSummary, isThreadAuthor: Bool) -> [InlineContentText.PrefixPart] {
        guard isThreadAuthor else {
            return [.user(author), .text(": ")]
        }
        return [
            .user(author),
            .text(" "),
            .threadAuthorBadge,
            .text(": ")
        ]
    }
}
