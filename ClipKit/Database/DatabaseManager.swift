//
//  DatabaseManager.swift
//  Clip
//
//  Created by Riley Testut on 6/11/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import CoreData
import CoreLocation
import UIKit
import UniformTypeIdentifiers

import Roxas

private extension UserDefaults
{
    @NSManaged var previousHistoryToken: Data?
}

public enum PasteboardError: LocalizedError
{
    case unsupportedImageFormat
    case unsupportedItem
    case noItem
    case duplicateItem
    case databaseUnavailable
    case sharedStorageUnavailable
    case captureUnavailable
    
    public var errorDescription: String? {
        switch self
        {
        case .unsupportedImageFormat: return NSLocalizedString("تنسيق الصورة غير مدعوم.", comment: "")
        case .unsupportedItem: return NSLocalizedString("عنصر الحافظة غير مدعوم.", comment: "")
        case .noItem: return NSLocalizedString("لا يوجد عنصر في الحافظة.", comment: "")
        case .duplicateItem: return NSLocalizedString("هذا العنصر محفوظ بالفعل.", comment: "")
        case .databaseUnavailable: return NSLocalizedString("قاعدة بيانات الحافظة غير جاهزة.", comment: "")
        case .sharedStorageUnavailable: return NSLocalizedString("التخزين المشترك للحافظة غير متاح. تحقّق من مجموعة التطبيقات والتوقيع.", comment: "")
        case .captureUnavailable: return NSLocalizedString("لا يوجد محتوى قابل للحفظ في الحافظة الآن.", comment: "")
        }
    }
}

private class PersistentContainer: RSTPersistentContainer
{
    override class func defaultDirectoryURL() -> URL
    {
        guard let sharedDirectoryURL = Bundle.main.sharedAppGroupURL else {
            // Keep the main app usable after re-signing without a shared container.
            NSLog("Clip: shared App Group unavailable; using local database.")
            return super.defaultDirectoryURL()
        }
        
        let databaseDirectoryURL = sharedDirectoryURL.appendingPathComponent("Database")
        try? FileManager.default.createDirectory(at: databaseDirectoryURL, withIntermediateDirectories: true, attributes: nil)
        
        print("Database URL:", databaseDirectoryURL)
        return databaseDirectoryURL
    }
}

public class DatabaseManager
{
    public static let shared = DatabaseManager()
    
    public let persistentContainer: RSTPersistentContainer = PersistentContainer(name: "Model", bundle: Bundle(for: DatabaseManager.self))
    
    public private(set) var isStarted = false
    
    private var prepareCompletionHandlers = [(Result<Void, Error>) -> Void]()
    private let dispatchQueue = DispatchQueue(label: "com.rileytestut.Clip.DatabaseManager")
    private var pendingSaves: [() -> Void] = []
    private var isSavingClipboard = false
    private var capturingChangeCount: Int?
    private var captureCompletionHandlers: [(Result<Void, Error>) -> Void] = []
    private var pendingCaptures: [(CLLocation?, Bool, (Result<Void, Error>) -> Void)] = []
    private var lastFailedCaptureChangeCount: Int?
    private var lastFailedCaptureDate: Date?
    
    private var previousHistoryToken: NSPersistentHistoryToken? {
        set {
            guard let value = newValue else {
                UserDefaults.standard.previousHistoryToken = nil
                return
            }
            
            let data = try? NSKeyedArchiver.archivedData(withRootObject: value, requiringSecureCoding: true)
            UserDefaults.standard.previousHistoryToken = data
        }
        get {
            guard let data = UserDefaults.standard.previousHistoryToken else { return nil }
            
            let token = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSPersistentHistoryToken.self, from: data)
            return token
        }
    }
    
    private init()
    {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(center, Unmanaged.passUnretained(self).toOpaque(), { _, observer, _, _, _ in
            guard let observer else { return }
            let manager = Unmanaged<DatabaseManager>.fromOpaque(observer).takeUnretainedValue()
            DispatchQueue.main.async { manager.refresh() }
        }, CFNotificationName.didChangeClippings.rawValue, nil, .deliverImmediately)
    }
    
    public func prepare(completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        func finish(_ result: Result<Void, Error>)
        {
            self.dispatchQueue.async {
                switch result
                {
                case .success: self.isStarted = true
                case .failure: break
                }
                
                self.prepareCompletionHandlers.forEach { $0(result) }
                self.prepareCompletionHandlers.removeAll()
            }
        }
        
        self.dispatchQueue.async {
            self.prepareCompletionHandlers.append(completionHandler)
            guard self.prepareCompletionHandlers.count == 1 else { return }
            
            guard !self.isStarted else { return finish(.success(())) }
            
            for description in self.persistentContainer.persistentStoreDescriptions {
                description.shouldMigrateStoreAutomatically = true
                description.shouldInferMappingModelAutomatically = true
                description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
            }
            
            self.persistentContainer.loadPersistentStores { (description, error) in
                let result = Result(description, error).map { _ in () }
                finish(result)
                
                if case .success = result { self.purge() }
            }
        }
    }
    
    public func refresh()
    {
        guard !self.persistentContainer.persistentStoreCoordinator.persistentStores.isEmpty else { return }
        DatabaseManager.shared.persistentContainer.performBackgroundTask { (context) in
            let fetchRequest = NSPersistentHistoryChangeRequest.fetchHistory(after: self.previousHistoryToken)
            
            do
            {
                guard
                    let result = try context.execute(fetchRequest) as? NSPersistentHistoryResult,
                    let transactions = result.result as? [NSPersistentHistoryTransaction]
                else { return }
                
                DispatchQueue.main.async {
                    
                    self.persistentContainer.viewContext.undoManager?.disableUndoRegistration()
                    defer { self.persistentContainer.viewContext.undoManager?.enableUndoRegistration() }
                    
                    for transaction in transactions
                    {
                        self.persistentContainer.viewContext.mergeChanges(fromContextDidSave: transaction.objectIDNotification())
                    }
                    
                    if let token = transactions.last?.token
                    {
                        self.previousHistoryToken = token
                    }
                }
            }
            catch let error as CocoaError where error.code.rawValue == NSPersistentHistoryTokenExpiredError
            {
                self.previousHistoryToken = nil
                self.refresh()
            }
            catch
            {
                print("Failed to fetch change history.", error)
            }
        }
    }
    
    public func purge()
    {
        guard !self.persistentContainer.persistentStoreCoordinator.persistentStores.isEmpty else { return }
        // In-memory contexts don't support history tracking.
        guard let description = DatabaseManager.shared.persistentContainer.persistentStoreDescriptions.first, description.type != NSInMemoryStoreType else { return }
        
        DatabaseManager.shared.persistentContainer.performBackgroundTask { (context) in
            // Do not prune transactions needed by another process's history token.

            do
            {
                let fetchRequest = PasteboardItem.fetchRequest()
                fetchRequest.predicate = NSPredicate(format: "isPinned == NO AND isMarkedForDeletion == NO")
                fetchRequest.sortDescriptors = [NSSortDescriptor(keyPath: \PasteboardItem.date, ascending: false)]
                fetchRequest.fetchLimit = UserDefaults.shared.historyLimit.rawValue
                let objectIDs = try context.fetch(fetchRequest).map { $0.objectID }

                let deletionFetchRequest = PasteboardItem.fetchRequest() as NSFetchRequest<NSFetchRequestResult>
                let expired = objectIDs.isEmpty ? NSPredicate(format: "isPinned == NO") : NSPredicate(format: "isPinned == NO AND NOT (SELF IN %@)", objectIDs)
                deletionFetchRequest.predicate = NSCompoundPredicate(orPredicateWithSubpredicates: [NSPredicate(format: "isMarkedForDeletion == YES"), expired])

                let batchDeleteRequest = NSBatchDeleteRequest(fetchRequest: deletionFetchRequest)
                batchDeleteRequest.resultType = .resultTypeObjectIDs
                
                guard
                    let result = try context.execute(batchDeleteRequest) as? NSBatchDeleteResult,
                    let deletedObjectIDs = result.result as? [NSManagedObjectID]
                else { return }
                
                let changes = [NSDeletedObjectsKey: deletedObjectIDs]
                
                DispatchQueue.main.async {
                    NSManagedObjectContext.mergeChanges(fromRemoteContextSave: changes, into: [DatabaseManager.shared.persistentContainer.viewContext])
                }
            }
            catch
            {
                print("Failed to delete pasteboard items.", error)
            }
        }
    }
}

public extension DatabaseManager
{
    @MainActor
    func updateClipping(_ item: PasteboardItem, pinned: Bool? = nil, delete: Bool = false) throws
    {
        // Deleting an already-deleted card (double tap, or the other
        // process deleted it first) is a successful no-op, not an error
        // alert on top of the list.
        if delete, item.isDeleted || item.isMarkedForDeletion { return }
        guard let context = item.managedObjectContext, !item.isDeleted, !item.isMarkedForDeletion else {
            throw PasteboardError.noItem
        }
        let oldPinned = item.isPinned
        let oldDeleted = item.isMarkedForDeletion
        if let pinned { item.isPinned = pinned }
        if delete { item.isMarkedForDeletion = true; item.isPinned = false }
        do { try context.save() }
        catch {
            item.isPinned = oldPinned
            item.isMarkedForDeletion = oldDeleted
            throw error
        }
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, .didChangeClippings, nil, nil, true)
    }

    private func isImagePlaceholder(_ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.range(of: #"(?i)^Clipboard\s+\d{1,4}[./-]\d{1,2}[./-]\d{1,4},?\s+\d{1,2}[.:]\d{2}(?::\d{2})?$"#, options: .regularExpression) != nil
    }

    func saveText(_ text: String, completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        guard !text.isEmpty else { completionHandler(.failure(PasteboardError.noItem)); return }
        self.saveItem(text: text, location: nil, completionHandler: completionHandler)
    }

    func saveImageData(_ data: Data, typeIdentifier: String, completionHandler: @escaping (Result<Void, Error>) -> Void) {
        guard UserDefaults.shared.object(forKey: "clipSaveImages") as? Bool ?? true else { completionHandler(.success(())); return }
        guard !data.isEmpty, data.count <= UserDefaults.shared.maximumClippingSize else { completionHandler(.failure(PasteboardError.unsupportedImageFormat)); return }
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: typeIdentifier, visibility: .all) { callback in
            callback(data, nil)
            return nil
        }
        self.saveItem(text: nil, location: nil, suppliedProvider: provider, completionHandler: completionHandler)
    }

    func savePasteboard(location: CLLocation?, completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        self.saveItem(text: nil, location: location, completionHandler: completionHandler)
    }

    /// Captures the current pasteboard once per changeCount.
    ///
    /// Only a copy that was actually saved (or is already the latest saved
    /// item) is marked handled. A failed attempt is never marked handled:
    /// in the background iOS can refuse the pasteboard read or report an
    /// empty pasteboard, and marking that changeCount handled used to lose
    /// the copy for good, because the foreground/keyboard catch-up then
    /// treated it as already captured. Failed foreground attempts are
    /// throttled in memory instead, so the system paste prompt is not
    /// repeated on every activation for the same copy.
    func captureCurrentPasteboard(location: CLLocation?, isBackgroundAttempt: Bool, completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.captureCurrentPasteboard(location: location, isBackgroundAttempt: isBackgroundAttempt, completionHandler: completionHandler) }
            return
        }

        // Wait for the store instead of failing when capture is requested
        // during launch/keyboard load.
        guard !self.persistentContainer.persistentStoreCoordinator.persistentStores.isEmpty else {
            self.prepare { result in
                DispatchQueue.main.async {
                    switch result
                    {
                    case .success:
                        self.captureCurrentPasteboard(location: location, isBackgroundAttempt: isBackgroundAttempt, completionHandler: completionHandler)
                    case .failure(let error):
                        completionHandler(.failure(error))
                    }
                }
            }
            return
        }

        let pasteboard = UIPasteboard.general
        let count = pasteboard.changeCount

        // Coalesce simultaneous captures of the same copy (foreground entry
        // and becoming active both ask, for example).
        if self.capturingChangeCount == count {
            self.captureCompletionHandlers.append(completionHandler)
            return
        }
        if self.capturingChangeCount != nil {
            // A different copy arrived while saving: queue it instead of
            // overwriting the in-flight capture's handlers.
            self.pendingCaptures.append((location, isBackgroundAttempt, completionHandler))
            return
        }

        let defaults = UserDefaults.shared
        if defaults.object(forKey: "clipLastCapturedChangeCount") as? Int == count,
           let handledAt = defaults.object(forKey: "clipLastCapturedChangeDate") as? Date {
            let age = Date().timeIntervalSince(handledAt)
            // changeCount can repeat after a restart, so a handled mark
            // older than the current boot does not prove this copy was
            // captured.
            if age >= 0, age < 7 * 24 * 60 * 60, age <= ProcessInfo.processInfo.systemUptime + 60 {
                completionHandler(.failure(PasteboardError.duplicateItem))
                return
            }
        }

        if !isBackgroundAttempt,
           self.lastFailedCaptureChangeCount == count,
           let failedAt = self.lastFailedCaptureDate,
           Date().timeIntervalSince(failedAt) < 60 {
            completionHandler(.failure(PasteboardError.captureUnavailable))
            return
        }

        func markHandled()
        {
            defaults.set(count, forKey: "clipLastCapturedChangeCount")
            defaults.set(Date(), forKey: "clipLastCapturedChangeDate")
        }

        // Our own keyboard/app paste: already in the list, nothing to do.
        if pasteboard.contains(pasteboardTypes: [UTI.clipping]) {
            markHandled()
            completionHandler(.failure(PasteboardError.duplicateItem))
            return
        }

        // Empty or unsupported metadata. In the background this can also
        // mean iOS would not let us look, so it must not mark the copy
        // handled and must not trigger the Shortcuts fallback.
        guard pasteboard.hasStrings || pasteboard.hasImages || pasteboard.hasURLs else {
            completionHandler(.failure(PasteboardError.captureUnavailable))
            return
        }

        self.capturingChangeCount = count
        self.captureCompletionHandlers = [completionHandler]
        self.savePasteboard(location: location) { result in
            DispatchQueue.main.async {
                let handlers = self.captureCompletionHandlers
                self.captureCompletionHandlers = []
                self.capturingChangeCount = nil
                switch result
                {
                case .success, .failure(PasteboardError.duplicateItem):
                    markHandled()
                    self.lastFailedCaptureChangeCount = nil
                    self.lastFailedCaptureDate = nil
                case .failure:
                    // Not handled: the next foreground, keyboard or
                    // Shortcuts capture can still save this copy.
                    self.lastFailedCaptureChangeCount = count
                    self.lastFailedCaptureDate = Date()
                }
                handlers.forEach { $0(result) }
                let pending = self.pendingCaptures
                self.pendingCaptures = []
                pending.forEach { self.captureCurrentPasteboard(location: $0.0, isBackgroundAttempt: $0.1, completionHandler: $0.2) }
            }
        }
    }

    private func saveItem(text: String?, location: CLLocation?, suppliedProvider: NSItemProvider? = nil, completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { self.saveItem(text: text, location: location, suppliedProvider: suppliedProvider, completionHandler: completionHandler) }
            return
        }
        // Keep one asynchronous save in flight per process. The clipboard is
        // sampled when each queued legacy save starts. Intent text is captured.
        if self.isSavingClipboard {
            self.pendingSaves.append { self.saveItem(text: text, location: location, suppliedProvider: suppliedProvider, completionHandler: completionHandler) }
            return
        }
        self.isSavingClipboard = true
        func finish(_ result: Result<Void, Error>) {
            DispatchQueue.main.async {
                self.isSavingClipboard = false
                if !self.pendingSaves.isEmpty {
                    let next = self.pendingSaves.removeFirst()
                    next()
                }
                completionHandler(result)
            }
        }
        do
        {
            guard !self.persistentContainer.persistentStoreCoordinator.persistentStores.isEmpty else { throw PasteboardError.databaseUnavailable }
            let saveImages = UserDefaults.shared.object(forKey: "clipSaveImages") as? Bool ?? true
            if let text, self.isImagePlaceholder(text) { throw PasteboardError.unsupportedItem }
            let itemProvider: NSItemProvider
            if let suppliedProvider {
                itemProvider = suppliedProvider
            } else if let text = text {
                itemProvider = NSItemProvider(object: text as NSString)
            } else {
                guard !UIPasteboard.general.hasColors else { throw PasteboardError.unsupportedItem }
                guard let provider = (saveImages ? UIPasteboard.general.itemProviders.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.image.identifier) }) : nil) ?? UIPasteboard.general.itemProviders.first else { throw PasteboardError.noItem }
                guard !provider.registeredTypeIdentifiers.contains(UTI.clipping) else { throw PasteboardError.duplicateItem }
                itemProvider = provider
            }

            if !saveImages && suppliedProvider == nil && text == nil && UIPasteboard.general.hasImages { throw PasteboardError.unsupportedItem }
            let context = self.persistentContainer.newBackgroundContext()
            PasteboardItemRepresentation.representations(for: itemProvider, in: context) { (representations) in
                do
                {
                    if !saveImages && (representations.contains { $0.type == .image } || representations.contains { representation in
                        guard let value = representation.stringValue else { return false }
                        return self.isImagePlaceholder(value)
                    }) { throw PasteboardError.unsupportedItem }
                    let allowedRepresentations = representations.filter { representation in
                        if representation.type == .image { return saveImages }
                        return !(representation.stringValue.map { self.isImagePlaceholder($0) } ?? false)
                    }
                    for representation in representations where !allowedRepresentations.contains(representation) { context.delete(representation) }
                    guard let pasteboardItem = PasteboardItem(representations: allowedRepresentations, context: context) else { throw PasteboardError.noItem }
                    pasteboardItem.location = location
                    
                    
                    let fetchRequest = PasteboardItem.fetchRequest() as NSFetchRequest<PasteboardItem>
                    fetchRequest.predicate = NSPredicate(format: "%K == NO", #keyPath(PasteboardItem.isMarkedForDeletion))
                    fetchRequest.sortDescriptors = [NSSortDescriptor(keyPath: \PasteboardItem.date, ascending: false)]
                    fetchRequest.relationshipKeyPathsForPrefetching = ["representations"]
                    fetchRequest.includesPendingChanges = false
                    fetchRequest.fetchLimit = 1
                    
                    if let previousItem = try context.fetch(fetchRequest).first
                    {
                        let current = pasteboardItem.representations
                        let previous = previousItem.representations
                        let currentImages = current.filter { $0.type == .image }.compactMap { $0.dataValue }
                        let previousImages = previous.filter { $0.type == .image }.compactMap { $0.dataValue }
                        if !currentImages.isEmpty, !previousImages.isEmpty {
                            guard !currentImages.contains(where: { previousImages.contains($0) }) else {
                                throw PasteboardError.duplicateItem
                            }
                        } else if currentImages.isEmpty, previousImages.isEmpty {
                            // A shortcut supplies plain text while a clipboard provider
                            // may supply the same text along with rich text or URL metadata.
                            let currentText = Set(current.filter { $0.type == .text || $0.type == .url }.compactMap { $0.stringValue })
                            let previousText = Set(previous.filter { $0.type == .text || $0.type == .url }.compactMap { $0.stringValue })
                            guard currentText.isDisjoint(with: previousText) else {
                                throw PasteboardError.duplicateItem
                            }
                        }

                        // Compare stored values, not decoded UIKit objects or rich-text documents.
                        let representations = current.reduce(into: [PasteboardItemRepresentation.RepresentationType: NSObject]()) {
                            $0[$1.type] = $1.pasteboardValue as? NSObject
                        }
                        let previousRepresentations = previous.reduce(into: [PasteboardItemRepresentation.RepresentationType: NSObject]()) {
                            $0[$1.type] = $1.pasteboardValue as? NSObject
                        }
                        guard representations != previousRepresentations else {
                            throw PasteboardError.duplicateItem
                        }
                    }
                    
                    guard let _ = pasteboardItem.preferredRepresentation else { throw PasteboardError.unsupportedItem }
                    
                    context.transactionAuthor = Bundle.main.bundleIdentifier
                    try context.save()
                    
                    let center = CFNotificationCenterGetDarwinNotifyCenter()
                    CFNotificationCenterPostNotification(center, .didChangePasteboard, nil, nil, true)
                    CFNotificationCenterPostNotification(center, .didChangeClippings, nil, nil, true)
                    
                    DispatchQueue.main.async {
                        finish(.success(()))
                    }
                }
                catch
                {
                    DispatchQueue.main.async {
                        print("Failed to handle pasteboard item.", error)
                        finish(.failure(error))
                    }
                }
            }
        }
        catch
        {
            finish(.failure(error))
        }
    }
}
