import PageComponentKit
import UIKit

typealias RoomCanvas = PageLayoutHost<LiveRoomDefinition>

extension RoomCanvas {
    static func roomHost() -> RoomCanvas {
        let host = RoomCanvas(minimumVerticalGap: 8) { $0.layout }
        // The pager supplies the presenting controller's safe area as margins.
        host.insetsLayoutMarginsFromSafeArea = false
        return host
    }

    func snapshot(of stage: UIView?) -> UIView? {
        guard window != nil, let stage, let snapshot = stage.snapshotView(afterScreenUpdates: false) else { return nil }
        snapshot.frame = stage.convert(stage.bounds, to: self)
        addSubview(snapshot)
        return snapshot
    }
}
