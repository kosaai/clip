//
//  PasteboardMonitor.swift
//  Clip
//
//  Created by Riley Testut on 6/11/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import AVFoundation
import UserNotifications
import CoreLocation
import ObjectiveC

import ClipKit
import Roxas

private let PasteboardMonitorDidChangePasteboard: @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void =
{ (center, observer, name, object, userInfo) in
    DispatchQueue.main.async { ApplicationMonitor.shared.pasteboardMonitor.didChangePasteboard() }
}

private let PasteboardMonitorIgnoreNextPasteboardChange: @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void =
{ (center, observer, name, object, userInfo) in
    DispatchQueue.main.async { ApplicationMonitor.shared.pasteboardMonitor.ignoreNextChange() }
}

class PasteboardMonitor
{
    private(set) var isStarted = false
    private(set) var supportsBackgroundMonitoring = false
    private var ignoreUntil: TimeInterval = 0
    private var lastEvent: TimeInterval = -.infinity
    private var notificationGeneration = 0
    private var didRegisterObservers = false
    private var didStartPrivateListening = false
    private var lastSeenChangeCount: Int?
    private var pollTimer: Timer?

    fileprivate func ignoreNextChange()
    {
        self.ignoreUntil = ProcessInfo.processInfo.systemUptime + 0.75
    }
}

extension PasteboardMonitor
{
    func start(completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        // Retry on every start: the private listening API can be missing
        // on one launch and the observers must only be added once.
        self.isStarted = true
        if self.lastSeenChangeCount == nil {
            self.lastSeenChangeCount = UIPasteboard.general.changeCount
        }
        self.startPolling()

        self.supportsBackgroundMonitoring = self.registerForNotifications()
        if self.supportsBackgroundMonitoring {
            completionHandler(.success(()))
        } else {
            completionHandler(.failure(self.backgroundUnavailableError))
        }
    }

    /// Fallback detection that does not depend on the private pasteboard
    /// notification: while location updates keep the app alive in the
    /// background, a changed changeCount means something was copied.
    func pollForChanges()
    {
        DispatchQueue.main.async {
            let count = UIPasteboard.general.changeCount
            guard let lastSeen = self.lastSeenChangeCount else {
                self.lastSeenChangeCount = count
                return
            }
            guard count != lastSeen else { return }
            self.pasteboardDidUpdate()
        }
    }

    private func startPolling()
    {
        guard self.pollTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            self?.pollForChanges()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.pollTimer = timer
    }
}

private extension PasteboardMonitor
{
    var backgroundUnavailableError: NSError {
        return NSError(domain: "Clip.PasteboardMonitor", code: 1, userInfo: [NSLocalizedDescriptionKey: "مراقبة الحافظة في الخلفية غير متاحة على هذا النظام. لا تزال المراقبة عند فتح التطبيق متاحة."])
    }

    func registerForNotifications() -> Bool
    {
        if !self.didRegisterObservers {
            self.didRegisterObservers = true
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterAddObserver(center, nil, PasteboardMonitorDidChangePasteboard, CFNotificationName.didChangePasteboard.rawValue, nil, .deliverImmediately)
            CFNotificationCenterAddObserver(center, nil, PasteboardMonitorIgnoreNextPasteboardChange, CFNotificationName.ignoreNextPasteboardChange.rawValue, nil, .deliverImmediately)

            NotificationCenter.default.addObserver(self, selector: #selector(PasteboardMonitor.pasteboardDidUpdate), name: UIPasteboard.changedNotification, object: nil)
            let changedNotification = ["changed", "pasteboard", "apple", "com"].reversed().joined(separator: ".")
            NotificationCenter.default.addObserver(self, selector: #selector(PasteboardMonitor.pasteboardDidUpdate), name: Notification.Name(changedNotification), object: nil)
        }
        #if targetEnvironment(simulator)
        return false
        #else
        if self.didStartPrivateListening { return true }
        let beginListeningSelector = ["Notifications", "Change", "Pasteboard", "To", "Listening", "begin"].reversed().joined()

        let className = ["Connection", "Server", "PB"].reversed().joined()

        let selector = NSSelectorFromString(beginListeningSelector)
        guard let connectionClass = NSClassFromString(className),
              class_getClassMethod(connectionClass, selector) != nil else {
            NSLog("Clip: original clipboard monitoring API unavailable; polling fallback stays on.")
            return false
        }
        let connection = connectionClass as AnyObject
        _ = connection.perform(selector)
        self.didStartPrivateListening = true
        return true
        #endif
    }

    @objc func pasteboardDidUpdate()
    {
        // Notification callbacks can arrive on different threads. Serialize UI,
        // deduplication and asynchronous notification authorization on main.
        DispatchQueue.main.async {
            let now = ProcessInfo.processInfo.systemUptime
            if now < self.ignoreUntil { return }

            let isBackground = UIApplication.shared.applicationState == .background
            if isBackground {
                // Coalesce bursts; the latest clipboard is still caught by
                // the foreground/keyboard capture if a copy is coalesced.
                guard now - self.lastEvent >= 0.35 else { return }
            }
            self.lastEvent = now
            self.lastSeenChangeCount = UIPasteboard.general.changeCount
            self.notificationGeneration += 1
            let generation = self.notificationGeneration

            // In the background, always post the "Clipboard Changed"
            // notification on every copy: it is what triggers the user's
            // Shortcuts automation, and it is the visible confirmation
            // that the copy was noticed. Posting it only when the direct
            // save failed meant copies saved silently (or unreadable in
            // the background) produced no notification at all.
            if isBackground {
                self.postClipboardChangedNotification(generation: generation)
            }

            // Also try to save immediately; the Shortcut save that the
            // notification triggers is deduplicated against this.
            let location = ApplicationMonitor.shared.locationManager.location
            DatabaseManager.shared.captureCurrentPasteboard(location: location, isBackgroundAttempt: isBackground) { _ in }
        }
    }

    private func postClipboardChangedNotification(generation: Int)
    {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { settings in
            DispatchQueue.main.async {
                guard generation == self.notificationGeneration else { return }
                if settings.authorizationStatus == .notDetermined {
                    // After a reinstall/re-sign the permission can be back
                    // to not-determined; ask once instead of silently
                    // dropping every copy notification.
                    center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
                        guard granted else { return }
                        DispatchQueue.main.async {
                            self.postClipboardChangedNotification(generation: generation)
                        }
                    }
                    return
                }
                guard settings.authorizationStatus == .authorized ||
                      settings.authorizationStatus == .provisional ||
                      settings.authorizationStatus == .ephemeral else { return }

                let content = UNMutableNotificationContent()
                content.categoryIdentifier = UNNotificationCategory.clipboardReaderIdentifier
                // Keep the English phrase: existing Shortcuts automations
                // filter the notification title for "Clipboard Changed".
                content.title = "تم تغيير الحافظة · Clipboard Changed"
                content.interruptionLevel = .active
                content.relevanceScore = 1
                content.body = NSLocalizedString("يُحفظ عبر الاختصارات، أو وسّع الإشعار للحفظ يدويًا.", comment: "")

                if let location = ApplicationMonitor.shared.locationManager.location
                {
                    content.userInfo = [
                        UNNotification.latitudeUserInfoKey: location.coordinate.latitude,
                        UNNotification.longitudeUserInfoKey: location.coordinate.longitude
                    ]
                }

                // One pending notification; don't expose clipboard text.
                center.removeDeliveredNotifications(withIdentifiers: ["ClipboardChanged"])
                let request = UNNotificationRequest(identifier: "ClipboardChanged", content: content, trigger: nil)
                center.add(request) { error in
                    if let error = error {
                        NSLog("Clip: notification failed: %@", error.localizedDescription)
                    }
                }
                if settings.soundSetting == .enabled {
                    UIDevice.current.vibrate()
                }
            }
        }
    }
}

private extension PasteboardMonitor
{
    func didChangePasteboard()
    {
        // A clipping was just saved (directly, via the keyboard, or via
        // Shortcuts). Only refresh the database here: removing the
        // "ClipboardChanged" notification at this point deletes it
        // before the user sees it and before the Shortcuts automation
        // that listens for it can run, because the direct background
        // save now happens immediately after the copy. The next copy
        // replaces the delivered notification (same identifier).
        DatabaseManager.shared.refresh()
    }
}
