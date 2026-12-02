import SwiftUI

/// Bricolage Grotesque carries the brand in display text. Body copy and controls use native text styles.
enum BrandTypography {
    private static let face = "BricolageGrotesque-SemiBold"

    static let wordmark = Font.custom(face, size: 19, relativeTo: .headline)
    static let largeTitle = Font.custom(face, size: 34, relativeTo: .largeTitle)
    static let title = Font.custom(face, size: 28, relativeTo: .title)
    static let title2 = Font.custom(face, size: 22, relativeTo: .title2)
    static let title3 = Font.custom(face, size: 20, relativeTo: .title3)

    // For artwork or callers that have already scaled the size with @ScaledMetric.
    static func fixed(size: CGFloat) -> Font { .custom(face, fixedSize: size) }

    static func uiFont(size: CGFloat) -> UIFont {
        UIFont(name: face, size: size) ?? .systemFont(ofSize: size, weight: .semibold)
    }
}
