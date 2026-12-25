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
import RZUtils
import RZUtilsSwift

/// The modern activity list tab (`designs/ui-modernization.md` §5.1): a `UICollectionView`
/// list with a diffable data source of activity ids, cards drawn by `ActivityCardView`
/// through `UIHostingConfiguration`, and a header (sport chips + "this week" card).
///
/// Search bar with the full `GCActivitySearch` syntax, quick filter, swipe actions and a
/// context menu (compare, ignore), preview, pull to refresh with the web status, and the
/// per-service error alerts. Tapping a card opens the detail through
/// `GCAppGlobal.focusOnActivityId` (the `GCAppActionDelegate` path): the detail tab on
/// iPhone, the detail column on iPad (`GCSplitViewController`).
@objc(GCModernActivityListViewController)
final class ModernActivityListViewController: UIViewController, UICollectionViewDelegate,
                                              UISearchResultsUpdating, UISearchBarDelegate {

    private let store: ActivityListStore
    private var collectionView: UICollectionView!
    private var dataSource: UICollectionViewDiffableDataSource<Int, String>!
    private let searchController = UISearchController(searchResultsController: nil)
    private let refreshControl = UIRefreshControl()
    private lazy var quickFilterItem = UIBarButtonItem(image: nil, style: .plain,
                                                       target: self, action: #selector(toggleQuickFilter))

    @objc convenience init() {
        self.init(store: ActivityListStore(organizer: GCAppGlobal.organizer(), web: GCAppGlobal.web(),
                                          nights: ModernActivityListViewController.nights))
    }

    /// iPhone only for now, and unless the user hides them in the settings.
    private static func nights() -> [GarminHealthDay] {
        guard UIDevice.current.userInterfaceIdiom == .phone, GCModernSettingsBridge.isOn(.nightRows) else {
            return []
        }
        return GarminHealth.shared.days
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

        collectionView = UICollectionView(frame: view.bounds, collectionViewLayout: makeLayout())
        collectionView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collectionView.backgroundColor = Theme.uiColor(.background)
        collectionView.delegate = self
        collectionView.keyboardDismissMode = .onDrag
        collectionView.refreshControl = refreshControl
        refreshControl.addTarget(self, action: #selector(pulledToRefresh), for: .valueChanged)
        view.addSubview(collectionView)

        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let self = self, let row = self.store.rows[id] else {
                cell.contentConfiguration = nil
                return
            }
            let isCompare = self.store.compareId == id
            cell.contentConfiguration = UIHostingConfiguration {
                ActivityCardView(row: row, isCompare: isCompare)
            }
            .margins(.horizontal, 14)
            .margins(.vertical, 5)
            cell.backgroundConfiguration = .clear()
        }
        let nightRegistration = UICollectionView.CellRegistration<UICollectionViewListCell, String> { [weak self] cell, _, id in
            guard let row = self?.store.nightRow(id) else {
                cell.contentConfiguration = nil
                return
            }
            cell.contentConfiguration = UIHostingConfiguration {
                NightRowView(row: row)
            }
            .margins(.horizontal, 14)
            .margins(.vertical, 7)
            cell.backgroundConfiguration = .clear()
        }
        dataSource = UICollectionViewDiffableDataSource<Int, String>(collectionView: collectionView) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: NightPlacement.isNight(id) ? nightRegistration : registration,
                                                         for: indexPath, item: id)
        }

        let headerRegistration = UICollectionView.SupplementaryRegistration<UICollectionViewListCell>(
            elementKind: UICollectionView.elementKindSectionHeader) { [weak self] cell, _, _ in
            guard let self = self else { return }
            let store = self.store
            cell.contentConfiguration = UIHostingConfiguration {
                ObservedListHeader(store: store,
                                   onSelectChip: { [weak self] chip in self?.selectChip(chip) },
                                   onOpenSummary: { GCAppGlobal.focusOnStatsSummary() })
            }
            .margins(.all, 0)
            cell.backgroundConfiguration = .clear()
        }
        dataSource.supplementaryViewProvider = { collectionView, _, indexPath in
            collectionView.dequeueConfiguredReusableSupplementary(using: headerRegistration, for: indexPath)
        }

        setupSearch()

        store.onUpdate = { [weak self] update in
            self?.apply(update)
        }
        store.onEvent = { [weak self] event in
            self?.handle(event)
        }
        store.start()
        searchController.searchBar.text = store.query
        apply(.list)
    }

    private func makeLayout() -> UICollectionViewLayout {
        var listConfig = UICollectionLayoutListConfiguration(appearance: .plain)
        listConfig.showsSeparators = false
        listConfig.backgroundColor = Theme.uiColor(.background)
        listConfig.headerMode = .supplementary
        listConfig.leadingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            self?.leadingSwipeActions(at: indexPath)
        }
        listConfig.trailingSwipeActionsConfigurationProvider = { [weak self] indexPath in
            self?.trailingSwipeActions(at: indexPath)
        }
        let config = listConfig
        return UICollectionViewCompositionalLayout { _, environment in
            let section = NSCollectionLayoutSection.list(using: config, layoutEnvironment: environment)
            // The header scrolls away with the list rather than floating over it.
            for item in section.boundarySupplementaryItems {
                item.pinToVisibleBounds = false
            }
            return section
        }
    }

    private func setupSearch() {
        searchController.searchResultsUpdater = self
        searchController.obscuresBackgroundDuringPresentation = false
        let bar = searchController.searchBar
        bar.delegate = self
        bar.placeholder = L10n.string("Search")
        bar.autocorrectionType = .no
        bar.autocapitalizationType = .none
        bar.searchTextField.returnKeyType = .done
        bar.searchTextField.enablesReturnKeyAutomatically = false
        navigationItem.searchController = searchController
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let bar = navigationController?.navigationBar {
            Theme.applyNavigationBarAppearance(to: bar)
        }
        store.refreshIfDayChanged()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // What the legacy list does when it appears; with the modern list on, the legacy
        // one never appears, so this is the only place it happens.
        GCAppGlobal.worker().async {
            _ = GCAppGlobal.organizer().ensureDetailsLoaded()
        }
        GCAppGlobal.startupRefreshIfNeeded()
        store.syncRefreshState()
    }

    // MARK: - Entry points (GCTabBarController)

    /// `GCAppGlobal.focusOnListWithFilter`, from the stats and calendar drill-downs.
    @objc(focusOnFilter:)
    func focus(onFilter filter: String?) {
        loadViewIfNeeded()
        // A day may be open over the list
        navigationController?.popToViewController(self, animated: false)
        store.setQuery(filter)
        searchController.searchBar.text = store.query
    }

    /// Show the spinner for a refresh started elsewhere (login, `GCAppGlobal.beginRefreshing`).
    @objc func beginRefreshing() {
        loadViewIfNeeded()
        store.beginRefreshing()
    }

    // MARK: - Updates

    private func apply(_ update: ActivityListStore.Update) {
        switch update {
        case .list:
            let current = dataSource.snapshot()
            if current.itemIdentifiers == store.items {
                // Same list, new content (units, locale, day change, compare): refresh visible cells.
                reconfigure(Set(collectionView.indexPathsForVisibleItems.compactMap { dataSource.itemIdentifier(for: $0) }))
            } else {
                // No diffing: cheapest on main for 10k rows, keeps the scroll position.
                dataSource.applySnapshotUsingReloadData(ModernActivityListViewController.snapshot(for: store.items))
            }
            updateEmptyState()
            updateQuickFilterItem()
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
        if store.isFiltered {
            var empty = UIContentUnavailableConfiguration.search()
            empty.text = L10n.string("ui.list.search.noresults")
            empty.secondaryText = L10n.string("ui.list.search.noresults.detail")
            contentUnavailableConfiguration = empty
        } else {
            var empty = UIContentUnavailableConfiguration.empty()
            empty.image = UIImage(systemName: "figure.run")
            empty.text = L10n.string("ui.list.empty")
            empty.secondaryText = L10n.string("ui.list.empty.detail")
            contentUnavailableConfiguration = empty
        }
    }

    // MARK: - Search, chips, quick filter

    func updateSearchResults(for searchController: UISearchController) {
        store.setQuery(searchController.searchBar.text, debounce: true)
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        store.setQuery(searchBar.text)
        searchBar.resignFirstResponder()
    }

    private func selectChip(_ chip: SportChip) {
        searchController.searchBar.text = store.toggleChip(chip)
    }

    /// Day summaries vs activities. Only shown when the history has both.
    private func updateQuickFilterItem() {
        guard store.isQuickFilterApplicable else {
            navigationItem.rightBarButtonItem = nil
            return
        }
        let on = store.isQuickFilterOn
        quickFilterItem.image = UIImage(systemName: on ? "line.3.horizontal.decrease.circle.fill"
                                                       : "line.3.horizontal.decrease.circle")
        quickFilterItem.accessibilityLabel = L10n.string(on ? "ui.list.quickfilter.on" : "ui.list.quickfilter.off")
        if navigationItem.rightBarButtonItem !== quickFilterItem {
            navigationItem.rightBarButtonItem = quickFilterItem
        }
    }

    @objc private func toggleQuickFilter() {
        store.toggleQuickFilter()
    }

    // MARK: - Refresh and alerts

    @objc private func pulledToRefresh() {
        store.refresh()
    }

    private func handle(_ event: ActivityListStore.Event) {
        switch event {
        case .refreshStarted:
            showRefreshing()
        case .refreshStatus(let text):
            if refreshControl.isRefreshing {
                refreshControl.attributedTitle = NSAttributedString(
                    string: text ?? "",
                    attributes: [.foregroundColor: Theme.uiColor(.textSecondary)])
            }
        case .refreshEnded:
            refreshControl.endRefreshing()
            refreshControl.attributedTitle = nil
        case .serviceError(let report):
            let alert = UIAlertController(title: report.title, message: report.message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L10n.string("OK"), style: .default))
            present(alert: alert)
        case .deletedRemotely(let id):
            let alert = UIAlertController(
                title: L10n.string("Deleted Activity"),
                message: L10n.string("This activity was deleted from garmin connect, do you want to delete in the app too?"),
                preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: L10n.string("Cancel"), style: .cancel))
            alert.addAction(UIAlertAction(title: L10n.string("Delete"), style: .destructive) { [weak self] _ in
                self?.store.deleteActivity(id)
            })
            present(alert: alert)
        }
    }

    private func showRefreshing() {
        guard isViewLoaded, !refreshControl.isRefreshing else {
            return
        }
        refreshControl.attributedTitle = nil
        refreshControl.beginRefreshing()
        let top = -collectionView.adjustedContentInset.top
        if collectionView.contentOffset.y <= top + 1 {
            // Scroll so the spinner shows, as the legacy list does.
            collectionView.setContentOffset(CGPoint(x: 0, y: top - refreshControl.frame.height), animated: true)
        }
    }

    /// Alerts only make sense on screen. Like the legacy list, one raised while another
    /// tab is showing is dropped (it is in the log).
    private func present(alert: UIAlertController) {
        guard viewIfLoaded?.window != nil else {
            RZSLog.info("Modern list alert not shown, list not on screen: \(alert.title ?? "") \(alert.message ?? "")")
            return
        }
        var presenter: UIViewController = self
        while let presented = presenter.presentedViewController, !presented.isBeingDismissed {
            presenter = presented
        }
        presenter.present(alert, animated: true)
    }

    // MARK: - Row actions

    private func compareAction(for id: String) -> (title: String, image: String) {
        (L10n.string(store.compareId == id ? "ui.list.compare.clear" : "ui.list.compare"), "arrow.left.arrow.right")
    }

    private func ignoreAction(for id: String) -> (title: String, image: String) {
        store.isIgnored(id) ? (L10n.string("ui.list.use"), "eye") : (L10n.string("ui.list.ignore"), "eye.slash")
    }

    /// Compare and ignore apply to activities, not day summaries (as in the legacy list).
    private func actionableId(at indexPath: IndexPath) -> String? {
        guard let id = dataSource.itemIdentifier(for: indexPath), let row = store.rows[id], !row.isDay else {
            return nil
        }
        return id
    }

    private func leadingSwipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let id = actionableId(at: indexPath) else {
            return nil
        }
        let info = compareAction(for: id)
        let action = UIContextualAction(style: .normal, title: info.title) { [weak self] _, _, done in
            self?.store.toggleCompare(id)
            done(true)
        }
        action.image = UIImage(systemName: info.image)
        action.backgroundColor = .systemBlue
        return UISwipeActionsConfiguration(actions: [action])
    }

    private func trailingSwipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let id = actionableId(at: indexPath) else {
            return nil
        }
        let info = ignoreAction(for: id)
        let action = UIContextualAction(style: .normal, title: info.title) { [weak self] _, _, done in
            self?.store.toggleIgnore(id)
            done(true)
        }
        action.image = UIImage(systemName: info.image)
        action.backgroundColor = .systemGray
        return UISwipeActionsConfiguration(actions: [action])
    }

    // MARK: - UICollectionViewDelegate

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: true)
        guard let id = dataSource.itemIdentifier(for: indexPath) else {
            return
        }
        if NightPlacement.isNight(id) {
            // Not an activity: it opens its day
            let day = HealthDayViewController(date: String(id.dropFirst(NightPlacement.idPrefix.count)))
            navigationController?.pushViewController(day, animated: true)
            return
        }
        GCAppGlobal.focus(onActivityId: id)
    }

    /// Long press: the legacy preview (map or graph) with Open, Compare and Ignore. The
    /// preview becomes SwiftUI with the map provider of the detail screen (issue #122).
    func collectionView(_ collectionView: UICollectionView,
                        contextMenuConfigurationForItemsAt indexPaths: [IndexPath],
                        point: CGPoint) -> UIContextMenuConfiguration? {
        guard indexPaths.count == 1, let id = dataSource.itemIdentifier(for: indexPaths[0]),
              !NightPlacement.isNight(id) else {
            return nil
        }
        let actionable = actionableId(at: indexPaths[0]) != nil
        let previewHeight = view.frame.height * 0.75
        let preview: UIContextMenuContentPreviewProvider = {
            guard let activity = GCAppGlobal.organizer().activity(forId: id) else {
                return nil
            }
            let controller = GCActivityPreviewingViewController(nibName: nil, bundle: nil)
            controller.activity = activity
            controller.preferredContentSize = CGSize(width: 0, height: previewHeight)
            return controller
        }
        return UIContextMenuConfiguration(identifier: id as NSString, previewProvider: preview) { [weak self] _ in
            guard let self = self else { return nil }
            var children: [UIMenuElement] = [
                UIAction(title: L10n.string("ui.list.open"), image: UIImage(systemName: "arrow.up.right.square")) { _ in
                    GCAppGlobal.focus(onActivityId: id)
                },
            ]
            if actionable {
                let compare = self.compareAction(for: id)
                children.append(UIAction(title: compare.title, image: UIImage(systemName: compare.image)) { [weak self] _ in
                    self?.store.toggleCompare(id)
                })
                let ignore = self.ignoreAction(for: id)
                children.append(UIAction(title: ignore.title, image: UIImage(systemName: ignore.image)) { [weak self] _ in
                    self?.store.toggleIgnore(id)
                })
            }
            return UIMenu(title: "", children: children)
        }
    }

    /// Tapping the preview opens the activity, as "Open" does.
    func collectionView(_ collectionView: UICollectionView,
                        willPerformPreviewActionForMenuWith configuration: UIContextMenuConfiguration,
                        animator: UIContextMenuInteractionCommitAnimating) {
        guard let id = configuration.identifier as? String else {
            return
        }
        animator.addCompletion {
            GCAppGlobal.focus(onActivityId: id)
        }
    }
}

/// The header bound to the store: SwiftUI observation re-renders it when the chips or the
/// summary change, without reloading the list.
private struct ObservedListHeader: View {
    let store: ActivityListStore
    let onSelectChip: (SportChip) -> Void
    let onOpenSummary: () -> Void

    var body: some View {
        ListHeaderView(model: store.header, onSelectChip: onSelectChip, onOpenSummary: onOpenSummary)
    }
}
