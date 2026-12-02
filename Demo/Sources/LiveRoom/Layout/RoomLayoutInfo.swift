import CoreGraphics
import StageKit

extension AnchorID {
    static let stage: AnchorID = "stage"
    static let giftOverlay: AnchorID = "gift-overlay"
    static let topBar: AnchorID = "top-bar"
    static let bottomBar: AnchorID = "bottom-bar"
    static let centerOverlay: AnchorID = "center-overlay"
    static let trailingOverlay: AnchorID = "trailing-overlay"
}

enum RoomLayoutMetrics {
    static let contentInsets = LayoutInsets(top: 6, leading: 14, bottom: 8, trailing: 14)
    static let topSpacing: CGFloat = 8
    static let bottomSpacing: CGFloat = 10
    static let minStageGap: CGFloat = 8
}
