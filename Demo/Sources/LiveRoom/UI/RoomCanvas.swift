import StageKit
import UIKit

@MainActor
final class RoomCanvas: StageCanvas<LiveRoomDefinition> {
    enum LayoutMode: String {
        case frame = "Frame"
        case snapKit = "SnapKit"
    }

    var layoutMode: LayoutMode = .frame {
        didSet {
            guard layoutMode != oldValue else { return }
            layout = switch layoutMode {
            case .frame: LiveRoomFrameLayout()
            case .snapKit: LiveRoomSnapKitLayout()
            }
        }
    }

    static func roomHost() -> RoomCanvas {
        RoomCanvas()
    }

    init() {
        super.init(frame: .zero, layout: LiveRoomFrameLayout())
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
