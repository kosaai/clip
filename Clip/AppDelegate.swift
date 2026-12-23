//
//  AppDelegate.swift
//  Clip
//
//  Created by Riley Testut on 6/10/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import AppIntents
import UniformTypeIdentifiers
import ImageIO
import UserNotifications
import CoreLocation

import ClipKit
import Roxas

@main
class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool
    {
        // Override point for customization after application launch.
        print(RoxasVersionNumber)
        UIView.appearance().semanticContentAttribute = .forceRightToLeft
        
        self.window?.tintColor = .clipPrimaryStrong
        
        UserDefaults.shared.registerAppDefaults()
        
        func printError<T>(from result: Result<T, Error>, title: String)
        {
            guard let error = result.error else { return }
            print(title, error)
        }
        
        DatabaseManager.shared.prepare() { printError(from: $0, title: "Database Error:") }
        
        self.registerForNotifications()
        ApplicationMonitor.shared.start()
        
        return true
    }

    func applicationWillResignActive(_ application: UIApplication) {
        // Sent when the application is about to move from active to inactive state. This can occur for certain types of temporary interruptions (such as an incoming phone call or SMS message) or when the user quits the application and it begins the transition to the background state.
        // Use this method to pause ongoing tasks, disable timers, and invalidate graphics rendering callbacks. Games should use this method to pause the game.
    }

    func applicationDidEnterBackground(_ application: UIApplication)
    {
        #if targetEnvironment(simulator)
        // Audio extension hack to access pasteboard doesn't work in simulator, so for testing just start background task.
        RSTBeginBackgroundTask("com.rileytestut.Clip.simulatorBackgroundTask")
        #endif
        
        DatabaseManager.shared.purge()
    }

    func applicationWillEnterForeground(_ application: UIApplication)
    {
        DatabaseManager.shared.refresh()
    }

    func applicationDidBecomeActive(_ application: UIApplication) {
        // Restart any tasks that were paused (or not yet started) while the application was inactive. If the application was previously in the background, optionally refresh the user interface.
    }

    func applicationWillTerminate(_ application: UIApplication) {
        // Called when the application is about to terminate. Save data if appropriate. See also applicationDidEnterBackground:.
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate
{
    private func registerForNotifications()
    {
        let category = UNNotificationCategory(identifier: UNNotificationCategory.clipboardReaderIdentifier, actions: [], intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([category])
        
        UNUserNotificationCenter.current().delegate = self
        // On first launch the onboarding screen explains notifications
        // before the system prompt; it requests authorization itself.
        guard ClipOnboarding.isCompleted else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { (success, error) in
        }
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void)
    {
        completionHandler([.banner, .list])
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler completionHandler: @escaping () -> Void)
    {
        guard response.notification.request.content.categoryIdentifier == UNNotificationCategory.clipboardReaderIdentifier else { completionHandler(); return }
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              response.notification.request.content.userInfo[UNNotification.errorMessageUserInfoKey] == nil else { completionHandler(); return }
        
        DispatchQueue.main.async {
            let location = ApplicationMonitor.shared.locationManager.location
            DatabaseManager.shared.prepare { preparation in
                DispatchQueue.main.async {
                    switch preparation {
                    case .failure(let error):
                        NSLog("Clip: cannot save from notification: %@", error.localizedDescription)
                        completionHandler()
                    case .success:
                        self.saveNotificationClipboard(location: location, completionHandler: completionHandler)
                    }
                }
            }
        }
    }

    private func saveNotificationClipboard(location: CLLocation?, completionHandler: @escaping () -> Void)
    {
        DatabaseManager.shared.savePasteboard(location: location) { (result) in
                switch result
                {
                case .success: break
                case .failure(PasteboardError.duplicateItem): break
                    
                case .failure(let error):
                    DispatchQueue.main.async {
                        let alertController = UIAlertController(title: NSLocalizedString("تعذّر حفظ الحافظة", comment: ""), message: error.localizedDescription, preferredStyle: .alert)
                        alertController.addAction(UIAlertAction(title: "حسنًا", style: .default))
                        self.window?.rootViewController?.present(alertController, animated: true, completion: nil)
                    }
                }
                
                completionHandler()
        }
    }
}


// The automation supplies clipboard content explicitly; the intent never reads
// UIPasteboard directly and does not request foreground presentation.
struct SaveClippingIntent: AppIntent
{
    static var title: LocalizedStringResource = "حفظ مقطع"
    static var description = IntentDescription("احفظ النص من الاختصارات في \u{2066}Keep\u{2069} دون فتح التطبيق.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "المحتوى")
    var content: String

    static var parameterSummary: some ParameterSummary {
        Summary("حفظ \(\.$content) في \u{2066}Keep\u{2069}")
    }

    @MainActor
    func perform() async throws -> some IntentResult
    {
        guard !content.isEmpty else { throw PasteboardError.noItem }
        // The shortcut must use the same database as Clip and its keyboard.
        guard Bundle.main.sharedAppGroupURL != nil else {
            throw PasteboardError.sharedStorageUnavailable
        }
        UserDefaults.shared.registerAppDefaults()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DatabaseManager.shared.prepare { preparation in
                switch preparation {
                case .failure(let error):
                    continuation.resume(throwing: error)
                case .success:
                    DispatchQueue.main.async {
                        DatabaseManager.shared.saveText(self.content) { result in
                            switch result {
                            case .success, .failure(PasteboardError.duplicateItem), .failure(PasteboardError.unsupportedItem):
                                continuation.resume(returning: ())
                            case .failure(let error):
                                continuation.resume(throwing: error)
                            }
                        }
                    }
                }
            }
        }
        return .result()
    }
}

// Expose the text-saving action in the system Shortcuts gallery. An iOS 27
// personal automation supplies the output of Get Clipboard as Content.
// No clipboard access is attempted by Clip in the background.
struct ClipAppShortcuts: AppShortcutsProvider
{
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SaveClippingIntent(),
            phrases: ["احفظ مقطعًا في \(.applicationName)"],
            shortTitle: "حفظ مقطع",
            systemImageName: "clipboard"
        )
    }
}


struct SaveImageClippingIntent: AppIntent {
    static var title: LocalizedStringResource = "حفظ صورة"
    static var description = IntentDescription("احفظ الصورة الأصلية من الاختصارات في الحافظة.")
    static var openAppWhenRun: Bool = false

    @Parameter(title: "الصورة")
    var image: IntentFile

    static var parameterSummary: some ParameterSummary {
        Summary("حفظ الصورة \(\.$image) في \u{2066}Keep\u{2069}")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard Bundle.main.sharedAppGroupURL != nil else { throw PasteboardError.sharedStorageUnavailable }
        UserDefaults.shared.registerAppDefaults()
        guard UserDefaults.shared.object(forKey: "clipSaveImages") as? Bool ?? true else { return .result() }
        let data = image.data
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let identifier = CGImageSourceGetType(source) as String?,
              UTType(identifier)?.conforms(to: .image) == true else {
            throw PasteboardError.unsupportedImageFormat
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            DatabaseManager.shared.prepare { preparation in
                switch preparation {
                case .failure(let error): continuation.resume(throwing: error)
                case .success:
                    DispatchQueue.main.async {
                        DatabaseManager.shared.saveImageData(data, typeIdentifier: identifier) { result in
                            switch result {
                            case .success, .failure(PasteboardError.duplicateItem): continuation.resume(returning: ())
                            case .failure(let error): continuation.resume(throwing: error)
                            }
                        }
                    }
                }
            }
        }
        return .result()
    }
}
