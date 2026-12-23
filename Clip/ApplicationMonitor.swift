//
//  ApplicationMonitor.swift
//  Clip
//
//  Created by Riley Testut on 6/27/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import AVFoundation
import UserNotifications
import Combine

private enum UserNotification: String
{
    case appStoppedRunning = "com.rileytestut.Clip.AppStoppedRunning"
}

private extension CFNotificationName
{
    static let altstoreRequestAppState: CFNotificationName = CFNotificationName("com.altstore.RequestAppState.com.rileytestut.Clip" as CFString)
    static let altstoreAppIsRunning: CFNotificationName = CFNotificationName("com.altstore.AppState.Running.com.rileytestut.Clip" as CFString)
}

private let ReceivedApplicationState: @convention(c) (CFNotificationCenter?, UnsafeMutableRawPointer?, CFNotificationName?, UnsafeRawPointer?, CFDictionary?) -> Void =
{ (center, observer, name, object, userInfo) in
    DispatchQueue.main.async { ApplicationMonitor.shared.receivedApplicationStateRequest() }
}

class ApplicationMonitor
{
    static let shared = ApplicationMonitor()
    
    let pasteboardMonitor = PasteboardMonitor()
    let locationManager = LocationManager()
    
    private(set) var isMonitoring = false
    
    private var backgroundTaskID: UIBackgroundTaskIdentifier?
    private var isInBackground = false
}

extension ApplicationMonitor
{
    func start()
    {
        guard !self.isMonitoring else { return }
        self.isMonitoring = true
        
        self.cancelApplicationQuitNotification() // Cancel any notifications from a previous launch.
        
        self.pasteboardMonitor.start() { (result) in
            switch result
            {
            case .success:
                // On first launch the onboarding screen explains location
                // access before the system prompt and starts this itself.
                if ClipOnboarding.isCompleted {
                    self.locationManager.start()
                }
                self.registerForNotifications()
                
            case .failure(let error):
                self.isMonitoring = false
                NSLog("Clip: clipboard monitor unavailable: %@", error.localizedDescription)
                self.sendNotification(title: NSLocalizedString("تعذّرت مراقبة الحافظة", comment: ""), message: error.localizedDescription)
            }
        }
    }
}

extension ApplicationMonitor
{
    /// Called whenever the app returns to the foreground: clear any stale
    /// "stopped" notification and restart monitoring pieces that iOS may
    /// have suspended or that only became permitted while we were away
    /// (for example "Always" location granted in Settings).
    func resumeMonitoring()
    {
        self.cancelApplicationQuitNotification()
        guard self.isMonitoring else {
            self.start()
            return
        }
        if ClipOnboarding.isCompleted, self.locationManager.isAuthorizedAlways {
            self.locationManager.start()
        }
    }

    func didEnterBackground()
    {
        self.isInBackground = true
        guard self.isMonitoring else { return }
        self.scheduleApplicationQuitNotification()
    }

    func willEnterForeground()
    {
        self.isInBackground = false
        self.cancelApplicationQuitNotification()
    }
}

private extension ApplicationMonitor
{
    func registerForNotifications()
    {
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterAddObserver(center, nil, ReceivedApplicationState, CFNotificationName.altstoreRequestAppState.rawValue, nil, .deliverImmediately)
    }
    
    func scheduleApplicationQuitNotification()
    {
        // Heartbeat every 4 minutes while the app is alive in the
        // background; the notification only fires if no heartbeat ran
        // for 12 minutes, i.e. iOS really stopped the app. It is a single
        // notification, not a repeating nag every few seconds.
        let delay = 240 as TimeInterval
        
        let content = UNMutableNotificationContent()
        content.title = NSLocalizedString("توقّف التطبيق عن العمل", comment: "")
        content.body = NSLocalizedString("اضغط على هذا الإشعار لاستئناف مراقبة الحافظة.", comment: "")
        
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay * 3, repeats: false)
        
        let request = UNNotificationRequest(identifier: UserNotification.appStoppedRunning.rawValue, content: content, trigger: trigger)
        UNUserNotificationCenter.current().add(request)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard self.isMonitoring, self.isInBackground else { return }
            // If app is still running at this point, we schedule another notification with same identifier.
            // This prevents the currently scheduled notification from displaying, and starts another countdown timer.
            self.scheduleApplicationQuitNotification()
        }
    }
    
    func cancelApplicationQuitNotification()
    {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [UserNotification.appStoppedRunning.rawValue])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [UserNotification.appStoppedRunning.rawValue])
    }
    
    func sendNotification(title: String, message: String)
    {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}

private extension ApplicationMonitor
{
    func receivedApplicationStateRequest()
    {
        guard UIApplication.shared.applicationState != .background else { return }
        
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, CFNotificationName(CFNotificationName.altstoreAppIsRunning.rawValue), nil, nil, true)
    }
}
