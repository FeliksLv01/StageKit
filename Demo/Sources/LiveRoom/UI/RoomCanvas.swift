import PageComponentKit
import UIKit

@MainActor
final class RoomCanvas: PageCanvasView<LiveRoomDefinition> {
    static func roomHost() -> RoomCanvas {
        RoomCanvas()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layoutMargins = .zero
        // The pager supplies the presenting controller's safe area as margins.
        insetsLayoutMarginsFromSafeArea = false
        usesLayoutMarginsAsSafeArea = true
    }

    func snapshot(of stage: UIView?) -> UIView? {
        guard window != nil, let stage, let snapshot = stage.snapshotView(afterScreenUpdates: false) else { return nil }
        snapshot.frame = stage.convert(stage.bounds, to: self)
        addSubview(snapshot)
        return snapshot
    }
}
