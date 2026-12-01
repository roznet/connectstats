//  MIT License
//
//  Created on 30/11/2026 for ConnectStats
//
//  Copyright (c) 2026 Brice Rosenzweig
//
//  Permission is hereby granted, free of charge, to any person obtaining a copy
//  of this software and associated documentation files (the "Software"), to deal
//  in the Software without restriction, including without limitation the rights
//  to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
//  copies of the Software, and to permit persons to whom the Software is
//  furnished to do so, subject to the following conditions:
//
//  The above copyright notice and this permission notice shall be included in all
//  copies or substantial portions of the Software.
//
//  THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
//  IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
//  FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
//  AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
//  LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
//  OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
//  SOFTWARE.
//

import UIKit
import SwiftUI

/// The modern activity list tab (skeleton, issue #120): a `UICollectionView` list with a
/// diffable data source of activity ids, cells drawn by `ActivityCardView` through
/// `UIHostingConfiguration`. Tapping a card opens the **legacy** detail through
/// `GCAppGlobal.focusOnActivityId` (the `GCAppActionDelegate` path).
///
/// Not yet here (issue #121): search, sport chips, quick filter, swipe and context
/// actions, preview, pull to refresh, error alerts, "this week" header.
@objc(GCModernActivityListViewController)
final class ModernActivityListViewController: UIViewController, UICollectionViewDelegate {

    private let store: ActivityListStore
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!

    @objc convenience init() {
        self.init(store: ActivityListStore(organizer: GCAppGlobal.organizer()))
    }

    init(store: ActivityListStore) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
        self.title = L10n.string("Activities")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.uiColor(.background)

        var listConfig = UICollectionLayoutListConfiguration(appearance: .plain)
        listConfig.showsSeparators = false
        listConfig.backgroundColor = Theme.uiColor(.background)
        let layout = UICollectionViewCompositionalLayout.list(using: listConfig)

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = Theme.uiColor(.background)
        collectionView.delegate = self
        view.addSubview(collectionView)

        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let row = self?.store.rows[id] else {
                cell.contentConfiguration = nil
                return
            }
            cell.contentConfiguration = UIHostingConfiguration {
                ActivityCardView(row: row)
            }
            .margins(.horizontal, 14)
            .margins(.vertical, 5)
            cell.backgroundConfiguration = .clear()
        }
        dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: collectionView) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: id)
        }

        store.onUpdate = { [weak self] update in
            self?.apply(update)
        }
        store.start()
        apply(.list)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let bar = navigationController?.navigationBar {
            Theme.applyNavigationBarAppearance(to: bar)
        }
        store.refreshIfDayChanged()
    }

    // MARK: - Updates

    private func apply(_ update: ActivityListStore.Update) {
        switch update {
        case .list:
            let current = dataSource.snapshot()
            if current.itemIdentifiers == store.ids {
                // Same list, new content (units, locale, day change): refresh visible cells.
                reconfigure(Set(collectionView.indexPathsForVisibleItems.compactMap { dataSource.itemIdentifier(for: $0) }))
            } else {
                // No diffing: cheapest on main for 10k rows, keeps the scroll position.
                dataSource.applySnapshotUsingReloadData(ModernActivityListViewController.snapshot(for: store.ids))
            }
            updateEmptyState()
        case .rows(let ids):
            reconfigure(ids)
        }
    }

    static func snapshot(for ids: [String]) -> NSDiffableDataSourceSnapshot<Int, String> {
        var snapshot = NSDiffableDataSourceSnapshot<Int, String>()
        snapshot.appendSections([0])
        snapshot.appendItems(ids, toSection: 0)
        return snapshot
    }

    private func reconfigure(_ ids: Set<String>) {
        var snapshot = dataSource.snapshot()
        let present = ids.filter { snapshot.indexOfItem($0) != nil }
        guard !present.isEmpty else {
            return
        }
        snapshot.reconfigureItems(Array(present))
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func updateEmptyState() {
        guard store.isLoaded, store.ids.isEmpty else {
            contentUnavailableConfiguration = nil
            return
        }
        var empty = UIContentUnavailableConfiguration.empty()
        empty.image = UIImage(systemName: "figure.run")
        empty.text = L10n.string("ui.list.empty")
        empty.secondaryText = L10n.string("ui.list.empty.detail")
        contentUnavailableConfiguration = empty
    }

    // MARK: - UICollectionViewDelegate

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath) else {
            return
        }
        GCAppGlobal.focus(onActivityId: id)
    }
}
