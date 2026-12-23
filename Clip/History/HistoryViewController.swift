//
//  HistoryViewController.swift
//  Clip
//
//  Created by Riley Testut on 6/10/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import CoreData
import Combine
import CoreLocation
import Contacts

import ClipKit
import Roxas

class HistoryViewController: UITableViewController
{
    private var items: [PasteboardItem] = []
    private var reloadPending = false
    private var configureCell: ((ClippingTableViewCell, PasteboardItem, IndexPath) -> Void)!
    
    private let _undoManager = UndoManager()
    
    private var prototypeCell: ClippingTableViewCell!
    private var navigationBarMaskView: UIView!
    private var navigationBarGradientView: GradientView!
    
    private let searchBar = UISearchBar()
    private let itemCountLabel = UILabel()
    private var searchQuery = ""
    private var didWarnAboutSharedStorage = false
    private var didAnimateEntrance = false
    private var didAddInitialLayoutConstraints = false
    private var cachedHeights = [NSManagedObjectID: CGFloat]()
    
    private weak var selectedItem: PasteboardItem?
    private var updateTimer: Timer?
    private var fetchLimitSettingObservation: NSKeyValueObservation?
    private var cancellables = Set<AnyCancellable>()
    
    private lazy var dateComponentsFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ar")
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 1
        formatter.allowedUnits = [.second, .minute, .hour, .day]
        return formatter
    }()
    
    override var undoManager: UndoManager? {
        return _undoManager
    }
    
    override var canBecomeFirstResponder: Bool {
        return true
    }
    
    override var preferredStatusBarStyle: UIStatusBarStyle {
        return traitCollection.userInterfaceStyle == .dark ? .lightContent : .darkContent
    }
    
    override func viewDidLoad()
    {
        super.viewDidLoad()
        
        self.subscribe()
        NotificationCenter.default.addObserver(self, selector: #selector(historyContextChanged(_:)), name: .NSManagedObjectContextObjectsDidChange, object: DatabaseManager.shared.persistentContainer.viewContext)
        
        self.extendedLayoutIncludesOpaqueBars = true
        
        self.tableView.backgroundView = self.makeGradientView()
        self.tableView.indicatorStyle = .default
        self.tableView.backgroundColor = .clipBackground
        self.configureHistoryHeader()
        
        self.tableView.contentInset.top = 8
        self.tableView.estimatedRowHeight = 0
        
        self.prototypeCell = ClippingTableViewCell.instantiate(with: ClippingTableViewCell.nib!)
        self.tableView.register(ClippingTableViewCell.nib, forCellReuseIdentifier: RSTCellContentGenericCellIdentifier)
        self.setupCellConfiguration()
        self.updateDataSource()
        
        DatabaseManager.shared.persistentContainer.viewContext.undoManager = self.undoManager
        
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.didEnterBackground(_:)), name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.willEnterForeground(_:)), name: UIApplication.willEnterForegroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(HistoryViewController.settingsDidChange(_:)), name: SettingsViewController.settingsDidChangeNotification, object: nil)
        
        self.fetchLimitSettingObservation = UserDefaults.shared.observe(\.historyLimit) { [weak self] (defaults, change) in
            DispatchQueue.main.async { self?.scheduleReload() }
        }
        
        self.navigationBarGradientView = self.makeGradientView()
        self.navigationBarGradientView.translatesAutoresizingMaskIntoConstraints = false
        
        self.navigationBarMaskView = UIView()
        self.navigationBarMaskView.clipsToBounds = true
        self.navigationBarMaskView.translatesAutoresizingMaskIntoConstraints = false
        self.navigationBarMaskView.addSubview(self.navigationBarGradientView)
        
        if let navigationBar = self.navigationController?.navigationBar
        {
            if #available(iOS 13.0, *)
            {
                let attributes: [NSAttributedString.Key: Any] = [.foregroundColor: UIColor.clipInk]
                
                let standardAppearance = navigationBar.standardAppearance
                standardAppearance.configureWithDefaultBackground()
                standardAppearance.titleTextAttributes = attributes
                standardAppearance.largeTitleTextAttributes = attributes
                standardAppearance.shadowImage = nil
                
                let scrollEdgeAppearance = navigationBar.scrollEdgeAppearance
                scrollEdgeAppearance?.configureWithTransparentBackground()
                scrollEdgeAppearance?.titleTextAttributes = attributes
                scrollEdgeAppearance?.largeTitleTextAttributes = attributes
            }
            else
            {
                navigationBar.shadowImage = UIImage()
                navigationBar.setBackgroundImage(nil, for: .default)
                navigationBar.insertSubview(self.navigationBarMaskView, at: 1)
            }
        }
        
        if let tabBar = self.navigationController?.tabBarController?.tabBar
        {
            tabBar.tintColor = .clipPrimaryStrong
            tabBar.unselectedItemTintColor = .clipMutedText
            let appearance = tabBar.standardAppearance
            tabBar.scrollEdgeAppearance = appearance
        }
        
        self.navigationController?.tabBarItem.image = UIImage(systemName: "list.bullet")
        self.navigationController?.navigationBar.tintColor = .clipPrimaryStrong
        let settingsButton = UIBarButtonItem(image: UIImage(systemName: "gearshape"), style: .plain, target: self, action: #selector(showSettingsPage))
        settingsButton.tintColor = .clipPrimaryStrong
        settingsButton.accessibilityLabel = "الإعدادات"
        self.navigationItem.rightBarButtonItem = settingsButton
        
        self.startUpdating()
    }
    
    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.hasDifferentColorAppearance(comparedTo: previousTraitCollection) {
            tableView.backgroundView = makeGradientView()
            setNeedsStatusBarAppearanceUpdate()
            tableView.reloadData()
        }
    }

    override func viewDidAppear(_ animated: Bool)
    {
        super.viewDidAppear(animated)
        
        self.becomeFirstResponder()
        if !self.didWarnAboutSharedStorage && Bundle.main.sharedAppGroupURL == nil && self.presentedViewController == nil {
            self.didWarnAboutSharedStorage = true
            let alert = UIAlertController(title: NSLocalizedString("التخزين المشترك غير متاح", comment: ""), message: NSLocalizedString("يمكن ل\u{2066}Keep\u{2069} الحفظ محليًا، لكن لوحة المفاتيح وملحق الإشعارات يتطلبان مجموعة تطبيقات مشتركة موقّعة بصورة صحيحة. لن يُنقل السجل المشترك السابق.", comment: ""), preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: NSLocalizedString("حسنًا", comment: ""), style: .default))
            self.present(alert, animated: true)
        }
    }
    
    override func viewWillDisappear(_ animated: Bool)
    {
        super.viewWillDisappear(animated)
        
        self.resignFirstResponder()
    }
    
    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator)
    {
        super.viewWillTransition(to: size, with: coordinator)
        
        self.cachedHeights.removeAll()
    }
    
    override func viewDidLayoutSubviews()
    {
        super.viewDidLayoutSubviews()
        
        if #available(iOS 13.0, *) {}
        else
        {
            if let navigationBar = self.navigationController?.navigationBar, !self.didAddInitialLayoutConstraints
            {
                self.didAddInitialLayoutConstraints = true
                
                NSLayoutConstraint.activate([self.navigationBarGradientView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
                                             self.navigationBarGradientView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
                                             self.navigationBarGradientView.topAnchor.constraint(equalTo: self.view.topAnchor),
                                             self.navigationBarGradientView.bottomAnchor.constraint(equalTo: self.view.bottomAnchor)])
                
                NSLayoutConstraint.activate([self.navigationBarMaskView.leadingAnchor.constraint(equalTo: navigationBar.leadingAnchor),
                                             self.navigationBarMaskView.trailingAnchor.constraint(equalTo: navigationBar.trailingAnchor),
                                             self.navigationBarMaskView.topAnchor.constraint(equalTo: self.view.topAnchor),
                                             self.navigationBarMaskView.bottomAnchor.constraint(equalTo: navigationBar.bottomAnchor)])
            }
        }
    }
    
    @objc private func showSettingsPage()
    {
        self.present(SettingsViewController.makePage(), animated: true)
    }

}

extension HistoryViewController
{
    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool
    {
        let supportedActions = [#selector(UIResponderStandardEditActions.copy(_:)), #selector(UIResponderStandardEditActions.delete(_:)), #selector(HistoryViewController._share(_:))]
        
        let isSupported = supportedActions.contains(action)
        return isSupported
    }
    
    @objc override func copy(_ sender: Any?)
    {
        guard let item = self.selectedItem else { return }
        
        UIPasteboard.general.copy(item)
    }
    
    @objc override func delete(_ sender: Any?)
    {
        guard let itemID = self.selectedItem?.objectID else { return }
        self.selectedItem = nil
        self.deleteItem(withID: itemID)
    }

    /// Deletes by object identity, never by row position, so a reused cell
    /// or a list that shifted under the tap cannot delete the wrong card.
    /// A second tap on an already-deleted card is a no-op, not an error.
    func deleteItem(withID itemID: NSManagedObjectID)
    {
        let context = DatabaseManager.shared.persistentContainer.viewContext
        guard let item = self.items.first(where: { $0.objectID == itemID })
                ?? (try? context.existingObject(with: itemID)) as? PasteboardItem,
              !item.isDeleted, !item.isMarkedForDeletion else {
            self.updateDataSource(animated: true)
            return
        }
        do {
            try DatabaseManager.shared.updateClipping(item, delete: true)
            // Apply the authoritative snapshot as a row diff (one smooth
            // deletion animation). The Core Data change notification that
            // follows finds identical IDs and does nothing, instead of
            // reloading the whole list a second time.
            self.reloadPending = false
            self.updateDataSource(animated: true)
        } catch {
            self.present(error)
            self.scheduleReload()
        }
    }
    
    @objc func _share(_ sender: Any?)
    {
        guard let item = self.selectedItem,
              let row = self.items.firstIndex(where: { $0.objectID == item.objectID }) else { return }
        let indexPath = IndexPath(row: row, section: 0)
        
        let cell = self.tableView.cellForRow(at: indexPath)
        
        let activityViewController = UIActivityViewController(activityItems: [item], applicationActivities: nil)
        activityViewController.popoverPresentationController?.sourceItem = cell
        self.present(activityViewController, animated: true, completion: nil)
    }
}

private extension HistoryViewController
{
    func configureHistoryHeader()
    {
        let header = UIView(frame: CGRect(x: 0, y: 0, width: self.tableView.bounds.width, height: 138))
        header.autoresizingMask = [.flexibleWidth]
        let subtitle = UILabel()
        subtitle.text = "كل ما تنسخه، في مكان واحد."
        subtitle.font = .preferredFont(forTextStyle: .subheadline)
        subtitle.textColor = .clipMutedText
        subtitle.adjustsFontForContentSizeCategory = true

        self.searchBar.placeholder = "البحث في الحافظة"
        self.searchBar.searchBarStyle = .minimal
        self.searchBar.tintColor = .clipPrimaryStrong
        self.searchBar.delegate = self
        self.searchBar.searchTextField.backgroundColor = .clipCard
        self.searchBar.searchTextField.textColor = .clipInk
        self.searchBar.searchTextField.layer.borderWidth = 1
        self.searchBar.searchTextField.layer.borderColor = UIColor.clipCardBorder.resolvedColor(with: self.traitCollection).cgColor
        self.searchBar.searchTextField.textAlignment = .natural
        self.searchBar.searchTextField.layer.cornerRadius = 18
        self.searchBar.searchTextField.clipsToBounds = true

        let title = UILabel()
        title.text = "المقاطع الأخيرة"
        title.font = .preferredFont(forTextStyle: .title3)
        title.textColor = .clipInk
        self.itemCountLabel.font = .preferredFont(forTextStyle: .caption1)
        self.itemCountLabel.textColor = .clipPrimaryStrong
        let row = UIStackView(arrangedSubviews: [title, UIView(), self.itemCountLabel])
        row.axis = .horizontal
        row.alignment = .center
        let stack = UIStackView(arrangedSubviews: [subtitle, self.searchBar, row])
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -18),
            stack.topAnchor.constraint(equalTo: header.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: header.bottomAnchor, constant: -8)
        ])
        self.tableView.tableHeaderView = header
        self.tableView.keyboardDismissMode = .onDrag
    }

    func isVisibleHistoryItem(_ item: PasteboardItem, at indexPath: IndexPath) -> Bool
    {
        return true
    }

    func updateItemCount()
    {
        let count = self.items.count
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "ar")
        self.itemCountLabel.text = (formatter.string(from: NSNumber(value: count)) ?? String(count)) + " عنصر"
    }

    func subscribe()
    {
        //TODO: Uncomment once we can tell user to enable location for background execution.
        //ApplicationMonitor.shared.locationManager.$status
        //    .receive(on: RunLoop.main)
        //    .compactMap { $0?.error }
        //    .sink { self.present($0) }
        //    .store(in: &self.cancellables)
    }
    
    func fetchItems() -> [PasteboardItem]
    {
        let fetchRequest = PasteboardItem.historyFetchRequest()
        fetchRequest.returnsObjectsAsFaults = false
        fetchRequest.relationshipKeyPathsForPrefetching = [#keyPath(PasteboardItem.preferredRepresentation)]
        // Filter only the retained history, using decoded representations for text and URLs.
        if !self.searchQuery.isEmpty {
            let context = DatabaseManager.shared.persistentContainer.viewContext
            let items = PasteboardItem.visibleHistory((try? context.fetch(fetchRequest)) ?? [])
            let matches = items.filter { item in
                guard let representation = item.preferredRepresentation else { return false }
                let value = representation.stringValue ?? representation.urlValue?.absoluteString ?? representation.attributedStringValue?.string ?? ""
                return value.range(of: self.searchQuery, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }.map { $0.objectID }
            let originalPredicate = fetchRequest.predicate ?? NSPredicate(value: true)
            let searchPredicate = matches.isEmpty ? NSPredicate(value: false) : NSPredicate(format: "SELF IN %@", matches)
            fetchRequest.predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [originalPredicate, searchPredicate])
        }
        
        return PasteboardItem.visibleHistory((try? DatabaseManager.shared.persistentContainer.viewContext.fetch(fetchRequest)) ?? [])
    }

    func setupCellConfiguration()
    {
        self.configureCell = { [weak self] (cell, item, indexPath) in
            cell.contentLabel.isHidden = false
            cell.contentImageView.isHidden = true
            cell.contentImageView.image = nil
            cell.contentImageView.isIndicatingActivity = false
            
            self?.updateDate(for: cell, item: item)
            // Capture identity, not the object/row: resolve at tap time so
            // a reused cell can never act on a stale or shifted card.
            let itemID = item.objectID
            cell.onCopy = { [weak self] in
                guard let self, let item = self.items.first(where: { $0.objectID == itemID }) else { return }
                self.selectedItem = item
                self.copy(nil)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            cell.onShare = { [weak self] in
                guard let self, let item = self.items.first(where: { $0.objectID == itemID }) else { return }
                self.selectedItem = item
                self._share(nil)
            }
            cell.onDelete = { [weak self] in
                self?.deleteItem(withID: itemID)
            }
            
            if let representation = item.preferredRepresentation
            {
                let trimmed = (representation.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let isNumber = representation.type == .text && !trimmed.isEmpty && trimmed.allSatisfy { $0.isNumber || "+-. ".contains($0) }
                cell.titleLabel.text = isNumber ? "رقم" : representation.type.localizedName
                
                switch representation.type
                {
                case .text: cell.contentLabel.text = representation.stringValue
                case .attributedText: cell.contentLabel.text = representation.attributedStringValue?.string
                case .url: cell.contentLabel.text = representation.urlValue?.absoluteString
                case .image:
                    cell.contentLabel.isHidden = true
                    cell.contentImageView.isHidden = false
                    cell.contentImageView.image = representation.thumbnail()
                    cell.contentImageView.isIndicatingActivity = false
                }
            }
            else
            {
                cell.titleLabel.text = NSLocalizedString("غير معروف", comment: "")
                cell.contentLabel.isHidden = true
            }
            
            if item.isPinned {
                cell.titleLabel.text = (cell.titleLabel.text ?? "") + " · مثبّت"
            }
            if UserDefaults.shared.showLocationIcon
            {
                cell.locationButton.isHidden = (item.location == nil)
                cell.locationButton.addTarget(self, action: #selector(HistoryViewController.showLocation(_:)), for: .primaryActionTriggered)
            }
            else
            {
                cell.locationButton.isHidden = true
            }
            
            if self?.isVisibleHistoryItem(item, at: indexPath) ?? true
            {
                cell.bottomConstraint.isActive = true
            }
            else
            {
                // Make it not active so we can collapse the cell to a height of 0 without auto layout errors.
                cell.bottomConstraint.isActive = false
            }
        }
        
    }

    func makeGradientView() -> GradientView
    {
        let gradientView = GradientView()
        gradientView.colors = [.clipBackground, .clipMutedSurface]
        return gradientView
    }
    
    /// Applies the latest snapshot as an identity diff instead of a full
    /// reload: deleting one card animates only that row, the scroll
    /// position and cached heights survive, and a follow-up Core Data
    /// notification with the same IDs is a no-op. A reorder (pin/unpin)
    /// falls back to a reload that restores the scroll offset.
    func updateDataSource(animated: Bool = false)
    {
        self.stopUpdating()
        defer { self.startUpdating() }

        let oldItems = self.items
        let newItems = self.fetchItems()
        self.tableView.dataSource = self
        self.tableView.prefetchDataSource = nil

        let oldIDs = oldItems.map(\.objectID)
        let newIDs = newItems.map(\.objectID)
        self.items = newItems
        self.updateItemCount()

        guard oldIDs != newIDs else {
            // Same cards (e.g. our own delete echoing back, or a pin label
            // change): refresh visible rows in place, no jump, no flicker.
            if let visible = self.tableView.indexPathsForVisibleRows, !visible.isEmpty {
                self.tableView.reloadRows(at: visible, with: .none)
            }
            return
        }

        let oldIDSet = Set(oldIDs)
        let newIDSet = Set(newIDs)
        for deletedID in oldIDSet.subtracting(newIDSet) {
            self.cachedHeights.removeValue(forKey: deletedID)
        }
        let commonOld = oldIDs.filter { newIDSet.contains($0) }
        let commonNew = newIDs.filter { oldIDSet.contains($0) }
        let animate = animated && !UIAccessibility.isReduceMotionEnabled && self.tableView.window != nil

        guard commonOld == commonNew, animate else {
            let offset = self.tableView.contentOffset
            self.tableView.reloadData()
            self.tableView.layoutIfNeeded()
            let minY = -self.tableView.adjustedContentInset.top
            let maxY = max(minY, self.tableView.contentSize.height - self.tableView.bounds.height + self.tableView.adjustedContentInset.bottom)
            self.tableView.contentOffset = CGPoint(x: offset.x, y: min(max(offset.y, minY), maxY))
            return
        }

        // One clean deletion/insertion animation; entrance animation must
        // not replay on rows that shift up.
        self.didAnimateEntrance = true
        for cell in self.tableView.visibleCells {
            cell.alpha = 1
            cell.transform = .identity
        }
        let deletedRows = oldIDs.enumerated().filter { !newIDSet.contains($0.element) }
            .map { IndexPath(row: $0.offset, section: 0) }
        let insertedRows = newIDs.enumerated().filter { !oldIDSet.contains($0.element) }
            .map { IndexPath(row: $0.offset, section: 0) }
        self.tableView.performBatchUpdates {
            self.tableView.deleteRows(at: deletedRows, with: .fade)
            self.tableView.insertRows(at: insertedRows, with: .fade)
        }
    }
    
    func updateDate(for cell: ClippingTableViewCell, item: PasteboardItem)
    {
        if Date().timeIntervalSince(item.date) < 2
        {
            cell.dateLabel.text = NSLocalizedString("الآن", comment: "")
        }
        else
        {
            cell.dateLabel.text = self.dateComponentsFormatter.string(from: item.date, to: Date())
        }
    }
    
    func showMenu(at indexPath: IndexPath)
    {
        guard let cell = self.tableView.cellForRow(at: indexPath) as? ClippingTableViewCell else { return }
        
        guard self.items.indices.contains(indexPath.row) else { return }
        let item = self.items[indexPath.row]
        self.selectedItem = item
        
        let targetRect = cell.clippingView.frame
        
        self.becomeFirstResponder()
        
        UIMenuController.shared.setTargetRect(targetRect, in: cell)
        UIMenuController.shared.setMenuVisible(true, animated: true)
    }
    
    @objc func showLocation(_ sender: UIButton)
    {
        let point = self.view.convert(sender.center, from: sender.superview!)
        guard let indexPath = self.tableView.indexPathForRow(at: point) else { return }
        
        guard self.items.indices.contains(indexPath.row) else { return }
        let item = self.items[indexPath.row]
        guard let location = item.location else { return }
        
        let geocoder = CLGeocoder()
        geocoder.reverseGeocodeLocation(location) { (placemarks, error) in
            DispatchQueue.main.async {
                let title: String
                let message: String?
                
                if let placemarks, let placemark = placemarks.first,
                   let postalAddress = placemark.postalAddress?.mutableCopy() as? CNMutablePostalAddress
                {
                    // The location isn't precise, so don't pretend that it is by showing street address.
                    postalAddress.street = ""
                    postalAddress.subLocality = ""
                    
                    let formatter = CNPostalAddressFormatter()
                    
                    if let sublocality = placemark.subLocality
                    {
                        title = sublocality + "\n" + formatter.string(from: postalAddress)
                    }
                    else
                    {
                        title = formatter.string(from: postalAddress)
                    }

                    message = nil
                }
                else if let error
                {
                    title = NSLocalizedString("تعذّر تحديد عنوان الموقع", comment: "")
                    message = error.localizedDescription + "\n\n" + "\(location.coordinate.latitude), \(location.coordinate.longitude)"
                }
                else
                {
                    title = "\(location.coordinate.latitude), \(location.coordinate.longitude)"
                    message = nil
                }
                
                let alertController = UIAlertController(title: title, message: message, preferredStyle: .alert)
                alertController.addAction(UIAlertAction(title: "حسنًا", style: .default))
                self.present(alertController, animated: true)
            }
        }
    }
    
    func startUpdating()
    {
        self.stopUpdating()
        
        self.updateTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] (timer) in
            guard let self = self else { return }
            
            self.updateItemCount()
            for indexPath in self.tableView.indexPathsForVisibleRows ?? []
            {
                guard let cell = self.tableView.cellForRow(at: indexPath) as? ClippingTableViewCell else { continue }
                
                guard self.items.indices.contains(indexPath.row) else { continue }
                let item = self.items[indexPath.row]
                guard !item.isDeleted, !item.isMarkedForDeletion else { continue }
                self.updateDate(for: cell, item: item)
            }
        }
    }
    
    func stopUpdating()
    {
        self.updateTimer?.invalidate()
        self.updateTimer = nil
    }
}

private extension HistoryViewController
{
    func present(_ error: Error)
    {
        let nsError = error as NSError
        
        let alertController = UIAlertController(title: nsError.localizedFailureReason ?? nsError.localizedDescription,
                                                message: nsError.localizedRecoverySuggestion, preferredStyle: .alert)
        
        if let recoverableError = error as? RecoverableError, !recoverableError.recoveryOptions.isEmpty
        {
            alertController.addAction(UIAlertAction(title: "إلغاء", style: .cancel))
            
            for (index, title) in zip(0..., recoverableError.recoveryOptions)
            {
                let action = UIAlertAction(title: title, style: .default) { (action) in
                    recoverableError.attemptRecovery(optionIndex: index) { (success) in
                        print("Recovered from error with success:", success)
                    }
                }
                alertController.addAction(action)
            }
        }
        else
        {
            alertController.addAction(UIAlertAction(title: "حسنًا", style: .default))
        }
        
        self.present(alertController, animated: true, completion: nil)
    }
}

private extension HistoryViewController
{
    @objc func didEnterBackground(_ notification: Notification)
    {
        // Save any pending changes to disk.
        if DatabaseManager.shared.persistentContainer.viewContext.hasChanges
        {
            do
            {
                try DatabaseManager.shared.persistentContainer.viewContext.save()
            }
            catch
            {
                print("Failed to save view context.", error)
            }
        }
        
        self.undoManager?.removeAllActions()
        
        self.stopUpdating()
    }
    
    @objc func willEnterForeground(_ notification: Notification)
    {
        self.scheduleReload()
    }
    
    @objc func settingsDidChange(_ notification: Notification)
    {
        self.updateDataSource()
    }
    
    @IBAction func unwindToHistoryViewController(_ segue: UIStoryboardSegue)
    {
    }
}

extension HistoryViewController
{
    override func numberOfSections(in tableView: UITableView) -> Int { 1 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { items.count }
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RSTCellContentGenericCellIdentifier, for: indexPath) as! ClippingTableViewCell
        if items.indices.contains(indexPath.row), !items[indexPath.row].isDeleted, !items[indexPath.row].isMarkedForDeletion {
            configureCell(cell, items[indexPath.row], indexPath)
        } else {
            cell.resetContent()
        }
        return cell
    }
    @objc private func historyContextChanged(_ notification: Notification) {
        scheduleReload()
    }
    private func scheduleReload() {
        guard !reloadPending else { return }
        reloadPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.reloadPending else { return }
            self.reloadPending = false
            self.updateDataSource()
        }
    }
    override func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat
    {
        // It's far *far* easier to simply set row height to 0 for cells beyond history limit
        // than to actually limit fetched results to the correct number live (with insertions and deletions).
        guard self.items.indices.contains(indexPath.row) else { return 0 }
        let item = self.items[indexPath.row]
        guard !item.isDeleted, !item.isMarkedForDeletion else { return 0 }
        guard self.isVisibleHistoryItem(item, at: indexPath) else { return 0.0 }
        
        if let height = self.cachedHeights[item.objectID]
        {
            return height
        }
        
        let portraitScreenHeight = UIScreen.main.coordinateSpace.convert(UIScreen.main.bounds, to: UIScreen.main.fixedCoordinateSpace).height
        let maximumHeight: CGFloat
        
        if item.preferredRepresentation?.type == .image
        {
            maximumHeight = portraitScreenHeight / 2
        }
        else
        {
            maximumHeight = portraitScreenHeight / 3
        }
        
        let widthConstraint = self.prototypeCell.contentView.widthAnchor.constraint(equalToConstant: tableView.bounds.width)
        let heightConstraint = self.prototypeCell.contentView.heightAnchor.constraint(lessThanOrEqualToConstant: maximumHeight)
        // The size cap must yield rather than compress the action buttons.
        heightConstraint.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([widthConstraint, heightConstraint])
        defer { NSLayoutConstraint.deactivate([widthConstraint, heightConstraint]) }
        
        self.configureCell(self.prototypeCell, item, indexPath)
        
        let size = self.prototypeCell.contentView.systemLayoutSizeFitting(
            CGSize(width: tableView.bounds.width, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel)
        let height = ceil(size.height)
        self.cachedHeights[item.objectID] = height
        return height
    }
    
    override func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration?
    {
        guard self.items.indices.contains(indexPath.row) else { return nil }
        let item = self.items[indexPath.row]
        let itemID = item.objectID
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self, let item = self.items.first(where: { $0.objectID == itemID }) else { return nil }
            let pin = UIAction(title: item.isPinned ? "إلغاء التثبيت" : "تثبيت",
                               image: UIImage(systemName: item.isPinned ? "pin.slash" : "pin")) { [weak self] _ in
                guard let self, let item = self.items.first(where: { $0.objectID == itemID }) else { return }
                do {
                    try DatabaseManager.shared.updateClipping(item, pinned: !item.isPinned)
                    self.reloadPending = false
                    self.updateDataSource(animated: true)
                } catch { self.present(error) }
            }
            let copy = UIAction(title: "نسخ", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in
                guard let self, let item = self.items.first(where: { $0.objectID == itemID }) else { return }
                self.selectedItem = item
                self.copy(nil)
            }
            let delete = UIAction(title: "حذف", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                self?.deleteItem(withID: itemID)
            }
            return UIMenu(children: [pin, copy, delete])
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath)
    {
        self.showMenu(at: indexPath)
    }

    override func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath)
    {
        guard !self.didAnimateEntrance, !UIAccessibility.isReduceMotionEnabled, indexPath.row < 8 else { return }
        cell.alpha = 0
        cell.transform = CGAffineTransform(translationX: 0, y: 18)
        UIView.animate(withDuration: 0.42, delay: Double(indexPath.row) * 0.05,
                       usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            cell.alpha = 1
            cell.transform = .identity
        } completion: { [weak self] _ in
            if indexPath.row >= 7 { self?.didAnimateEntrance = true }
        }
        if indexPath.row >= 7 || indexPath.row == self.items.count - 1 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.didAnimateEntrance = true }
        }
    }
}




extension HistoryViewController: UISearchBarDelegate
{
    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String)
    {
        self.searchQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        self.updateDataSource()
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar)
    {
        searchBar.resignFirstResponder()
    }
}
