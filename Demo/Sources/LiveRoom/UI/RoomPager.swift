import UIKit

final class RoomPager: UIView, UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    var onPage: ((Int) -> Void)?

    private let page: RoomCanvas
    private let rooms: [Room]
    private let mode: RoomMode
    private let centerSlot = 1
    private var selectedRoom = 0
    private var isMovingProgrammatically = false
    private var contentInsets: UIEdgeInsets = .zero

    private lazy var pagingLayout = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        return layout
    }()
    private lazy var collection = {
        let view = UICollectionView(frame: .zero, collectionViewLayout: pagingLayout)
        view.dataSource = self
        view.delegate = self
        view.register(RoomPagerCell.self, forCellWithReuseIdentifier: RoomPagerCell.reuseIdentifier)
        view.backgroundColor = RoomStyle.background
        view.contentInsetAdjustmentBehavior = .never
        view.showsVerticalScrollIndicator = false
        view.isPagingEnabled = true
        view.bounces = false
        view.accessibilityIdentifier = "room.pager"
        return view
    }()

    init(page: RoomCanvas, rooms: [Room], mode: RoomMode) {
        self.page = page
        self.rooms = rooms
        self.mode = mode
        super.init(frame: .zero)
        addSubview(collection)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard collection.bounds.size != bounds.size else { return }
        collection.frame = bounds
        pagingLayout.itemSize = bounds.size
        recenter()
    }

    var isPaging: Bool {
        collection.isTracking || collection.isDragging || collection.isDecelerating || isMovingProgrammatically
    }

    func setContentInsets(_ insets: UIEdgeInsets) {
        contentInsets = insets
        page.setContentInsets(insets)
        updateVisibleCells()
    }

    func showRoom(at index: Int) {
        selectedRoom = index
        recenter()
    }

    func move(by offset: Int) {
        guard !isPaging, collection.bounds.height > 0 else { return }
        let y = CGFloat(centerSlot + offset) * collection.bounds.height
        let animated = !UIAccessibility.isReduceMotionEnabled
        isMovingProgrammatically = animated
        collection.setContentOffset(CGPoint(x: 0, y: y), animated: animated)
        if !animated { finishPaging() }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { 3 }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: RoomPagerCell.reuseIdentifier, for: indexPath)
        if let cell = cell as? RoomPagerCell { configure(cell, at: indexPath.item) }
        return cell
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        finishPaging()
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        isMovingProgrammatically = false
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { finishPaging() }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        isMovingProgrammatically = false
        finishPaging()
    }

    private func finishPaging() {
        let height = collection.bounds.height
        guard height > 0 else { return }
        let slot = Int((collection.contentOffset.y / height).rounded())
        guard slot != centerSlot else { return }
        onPage?(slot - centerSlot)
        if collection.contentOffset.y != height { recenter() }
    }

    private func recenter() {
        let height = collection.bounds.height
        guard height > 0 else { return }
        collection.layoutIfNeeded()
        collection.setContentOffset(CGPoint(x: 0, y: height), animated: false)
        collection.layoutIfNeeded()
        updateVisibleCells()
    }

    private func updateVisibleCells() {
        for path in collection.indexPathsForVisibleItems {
            if let cell = collection.cellForItem(at: path) as? RoomPagerCell {
                configure(cell, at: path.item)
            }
        }
    }

    private func configure(_ cell: RoomPagerCell, at slot: Int) {
        if slot == centerSlot {
            cell.showPage(page)
        } else {
            let index = (selectedRoom + slot - centerSlot + rooms.count) % rooms.count
            cell.showPlaceholder(for: rooms[index], mode: mode, index: index, total: rooms.count, insets: contentInsets)
        }
    }
}

private final class RoomPagerCell: UICollectionViewCell {
    static let reuseIdentifier = "room-page"

    private weak var mountedPage: UIView?
    private var backdropKind: RoomKind?
    private var backdrop: RoomBackdropView?
    private lazy var placeholder = {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        return view
    }()
    private lazy var scrim = RoomScrimView()
    private lazy var header = RoomHeaderView()
    private lazy var headerTop = header.topAnchor.constraint(equalTo: placeholder.topAnchor)

    override init(frame: CGRect) {
        super.init(frame: frame)
        RoomStyle.pin(placeholder, to: contentView)
        RoomStyle.pin(scrim, to: placeholder)
        header.translatesAutoresizingMaskIntoConstraints = false
        placeholder.addSubview(header)
        NSLayoutConstraint.activate([
            headerTop,
            header.leadingAnchor.constraint(equalTo: placeholder.leadingAnchor, constant: 14),
            header.trailingAnchor.constraint(equalTo: placeholder.trailingAnchor, constant: -14),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func prepareForReuse() {
        super.prepareForReuse()
        detachPage()
    }

    func showPage(_ page: UIView) {
        placeholder.isHidden = true
        guard page.superview !== contentView else { return }
        page.frame = contentView.bounds
        page.autoresizingMask = [.flexibleHeight, .flexibleWidth]
        contentView.addSubview(page)
        mountedPage = page
    }

    func showPlaceholder(for room: Room, mode: RoomMode, index: Int, total: Int, insets: UIEdgeInsets) {
        detachPage()
        if backdropKind != room.kind {
            backdrop?.removeFromSuperview()
            let background = RoomBackdropView(kind: room.kind)
            RoomStyle.pin(background, to: placeholder)
            placeholder.sendSubviewToBack(background)
            backdrop = background
            backdropKind = room.kind
        }
        headerTop.constant = insets.top + 6
        header.update(room: room, mode: mode)
        header.updatePage(mode: mode, index: index, total: total)
        placeholder.isHidden = false
    }

    private func detachPage() {
        if mountedPage?.superview === contentView { mountedPage?.removeFromSuperview() }
        mountedPage = nil
    }
}
