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
    private var lastForegroundChangeCount: Int?
    private var notificationGeneration = 0

    fileprivate func ignoreNextChange()
    {
        self.ignoreUntil = ProcessInfo.processInfo.systemUptime + 0.75
    }
}

extension PasteboardMonitor
{
    func start(completionHandler: @escaping (Result<Void, Error>) -> Void)
    {
        guard !self.isStarted else {
            if self.supportsBackgroundMonitoring {
                completionHandler(.success(()))
            } else {
                completionHandler(.failure(self.backgroundUnavailableError))
            }
            return
        }
        self.isStarted = true
                
        self.supportsBackgroundMonitoring = self.registerForNotifications()
        if self.supportsBackgroundMonitoring {
            completionHandler(.success(()))
        } else {
            completionHandler(.failure(self.backgroundUnavailableError))
        }
    }
}

private extension PasteboardMonitor
{
    var backgroundUnavailableError: NSError {
        return NSError(domain: "Clip.PasteboardMonitor", code: 1, userInfo: [NSLocalizedDescriptionKey: "مراقبة الحافظة في الخلفية غير متاحة على هذا النظام. لا تزال المراقبة عند فتح التطبيق متاحة."])
    }

    func registerForNotifications() -> Bool
    {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(center, nil, PasteboardMonitorDidChangePasteboard, CFNotificationName.didChangePasteboard.rawValue, nil, .deliverImmediately)
        CFNotificationCenterAddObserver(center, nil, PasteboardMonitorIgnoreNextPasteboardChange, CFNotificationName.ignoreNextPasteboardChange.rawValue, nil, .deliverImmediately)
        
        NotificationCenter.default.addObserver(self, selector: #selector(PasteboardMonitor.pasteboardDidUpdate), name: UIPasteboard.changedNotification, object: nil)
        #if targetEnvironment(simulator)
        return false
        #else
        let beginListeningSelector = ["Notifications", "Change", "Pasteboard", "To", "Listening", "begin"].reversed().joined()
        
        let className = ["Connection", "Server", "PB"].reversed().joined()
        
        let selector = NSSelectorFromString(beginListeningSelector)
        guard let connectionClass = NSClassFromString(className),
              class_getClassMethod(connectionClass, selector) != nil else {
            NSLog("Clip: original clipboard monitoring API unavailable.")
            return false
        }
        let connection = connectionClass as AnyObject
        _ = connection.perform(selector)
        
        let changedNotification = ["changed", "pasteboard", "apple", "com"].reversed().joined(separator: ".")
        NotificationCenter.default.addObserver(self, selector: #selector(PasteboardMonitor.pasteboardDidUpdate), name: Notification.Name(changedNotification), object: nil)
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

            if UIApplication.shared.applicationState != .background
            {
                guard !UIPasteboard.general.contains(pasteboardTypes: [UTI.clipping]) else { return }
                let count = UIPasteboard.general.changeCount
                guard self.lastForegroundChangeCount != count else { return }
                self.lastForegroundChangeCount = count
            }
            else
            {
                // Background change events do not establish that pasteboard
                // contents are readable. Do not read the contents here.
                guard now - self.lastEvent >= 0.35 else { return }
            }

            self.lastEvent = now
            self.notificationGeneration += 1
            let generation = self.notificationGeneration
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { settings in
                DispatchQueue.main.async {
                    guard generation == self.notificationGeneration else { return }
                    guard settings.authorizationStatus == .authorized ||
                          settings.authorizationStatus == .provisional ||
                          settings.authorizationStatus == .ephemeral else { return }

                    let content = UNMutableNotificationContent()
                    content.categoryIdentifier = UNNotificationCategory.clipboardReaderIdentifier
                    content.title = "تم تغيير الحافظة — Clipboard Changed" // Keep the existing shortcut title filter compatible.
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
}

private extension PasteboardMonitor
{
    func didChangePasteboard()
    {
        self.notificationGeneration += 1
        DatabaseManager.shared.refresh()
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["ClipboardChanged"])
        center.removeDeliveredNotifications(withIdentifiers: ["ClipboardChanged"])
    }
}
