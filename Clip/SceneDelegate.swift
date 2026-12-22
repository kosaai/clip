//
//  SceneDelegate.swift
//  Clip
//
//  Created by Riley Testut on 10/30/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import UIKit
import SwiftUI
import AppIntents
import ClipKit

import Roxas

class SceneDelegate: UIResponder, UIWindowSceneDelegate
{
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions)
    {
        // Use this method to optionally configure and attach the UIWindow `window` to the provided UIWindowScene `scene`.
        // If using a storyboard, the `window` property will automatically be initialized and attached to the scene.
        // This delegate does not imply the connecting scene or session are new (see `application:configurationForConnectingSceneSession` instead).
        guard let _ = (scene as? UIWindowScene) else { return }
        self.window?.tintColor = .clipPrimaryStrong
        self.applyAppearance()
        
        if let context = connectionOptions.urlContexts.first
        {
            self.open(context)
        }
    }

    private func applyAppearance() {
        let appearance = UserDefaults.shared.clipKeyboardAppearance
        self.window?.overrideUserInterfaceStyle = appearance == .system ? .unspecified : (appearance == .dark ? .dark : .light)
    }

    func sceneWillEnterForeground(_ scene: UIScene)
    {
        // Called as the scene transitions from the background to the foreground.
        // Use this method to undo the changes made on entering the background.
        
        self.applyAppearance()
        guard DatabaseManager.shared.isStarted else { return }
        
        DatabaseManager.shared.refresh()

        // On iOS 27 the notification-triggered Shortcuts automation owns
        // automatic capture. Reading the clipboard again on foreground entry
        // repeats the last item (potentially with different representations).
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27 else { return }

        let location = ApplicationMonitor.shared.locationManager.location
        DatabaseManager.shared.savePasteboard(location: location) { (result) in
            do
            {
                try result.get()
                print("Saved clipboard upon returning to foreground!")
            }
            catch PasteboardError.noItem, PasteboardError.duplicateItem
            {
                // Ignore
            }
            catch
            {
                print("Failed to save clipboard upon returning to app.")
            }
        }
    }
    
    func sceneDidBecomeActive(_ scene: UIScene)
    {
        // This setup is shown only in a visible app scene, never by a background intent.
        guard ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 else { return }
        guard !UserDefaults.standard.bool(forKey: "didShowAutomaticSavingSetupV3"),
              let root = self.window?.rootViewController,
              root.viewIfLoaded?.window != nil,
              root.presentedViewController == nil else { return }

        let controller = UIHostingController(rootView: AutomaticSavingSetupView().environment(\.layoutDirection, .rightToLeft).environment(\.locale, Locale(identifier: "ar")))
        controller.modalPresentationStyle = .pageSheet
        root.present(controller, animated: true) {
            UserDefaults.standard.set(true, forKey: "didShowAutomaticSavingSetupV3")
        }
    }

    func sceneDidEnterBackground(_ scene: UIScene)
    {
        // Called as the scene transitions from the foreground to the background.
        // Use this method to save data, release shared resources, and store enough scene-specific state information
        // to restore the scene back to its current state.
        
        #if targetEnvironment(simulator)
        // Audio extension hack to access pasteboard doesn't work in simulator, so for testing just start background task.
        RSTBeginBackgroundTask("com.rileytestut.Clip.simulatorBackgroundTask")
        #endif
        
        DatabaseManager.shared.purge()
    }
    
    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>)
    {
        guard let context = URLContexts.first else { return }
        self.open(context)
    }
}

private extension SceneDelegate
{
    func open(_ context: UIOpenURLContext)
    {
        guard context.url.scheme?.lowercased() == "clip" && context.url.host?.lowercased() == "settings" else { return }
        
        let openURL = URL(string: UIApplication.openSettingsURLString)!
        UIApplication.shared.open(openURL, options: [:], completionHandler: nil)
    }
}



// A separately presented onboarding screen, not a row or footer in Settings.
// A genuine, tested iCloud shortcut may be configured as ClipAutomationShortcutURL
// in the app Info.plist. Without it, show honest manual configuration instructions.
struct AutomaticSavingSetupView: View
{
    @Environment(\.dismiss) private var dismiss
    @State private var showInstructions = false
    @State private var showOpenError = false

    private var importURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "ClipAutomationShortcutURL") as? String,
              let url = URL(string: value),
              url.scheme == "https",
              url.host?.lowercased() == "www.icloud.com",
              url.path.hasPrefix("/shortcuts/"),
              url.pathComponents.count == 3 else { return nil }
        return url
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(.thinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("إغلاق")
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)

            ScrollView {
                VStack(spacing: 18) {
                    phonePreview
                        .frame(maxWidth: 310)
                        .frame(height: 300)
                        .accessibilityHidden(true)

                    Text("جديد في آي أو إس ٢٧")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(uiColor: .clipAccentStrong))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color(uiColor: .clipAccent).opacity(0.14), in: Capsule())

                    Text("إضافة اختصار")
                        .font(.largeTitle.bold())
                    Text("احفظ محتوى الحافظة تلقائيًا دون فتح كليب.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    if importURL == nil {
                        Text("أعدّ التحكم التلقائي مرة واحدة في تطبيق الاختصارات.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 26)
                .padding(.bottom, 20)
            }

            VStack(spacing: 12) {
                Button {
                    if let url = importURL {
                        UIApplication.shared.open(url, options: [:]) { success in
                            if !success {
                                DispatchQueue.main.async { showOpenError = true }
                            }
                        }
                    } else {
                        showInstructions = true
                    }
                } label: {
                    Text("إضافة اختصار")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(.white)
                        .background(Color(uiColor: .clipAccentStrong), in: Capsule())
                }
                .buttonStyle(.plain)

                Button { dismiss() } label: {
                    Text("ليس الآن")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(.thinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .background(Color(uiColor: .clipBackground))
        .sheet(isPresented: $showInstructions) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("إنشاء التحكم التلقائي")
                            .font(.title2.bold())
                        Text("١. أنشئ تحكمًا تلقائيًا عند تلقي إشعار من كليب، واضبط فلتر العنوان على عبارة تغيّر الحافظة المتوافقة مع الاختصار الحالي.")
                        Text("٢. أضف إجراء حفظ مقطع، واختر الحافظة في خانة المحتوى، دون إضافة شروط أخرى.")
                        Text("٣. اختر التشغيل فورًا إن ظهر، ثم شغّل الاختصار مرة واحدة واسمح بالوصول المطلوب.")
                        Text("أبقِ إشعارات كليب مفعّلة. يمكنك إيقاف الشعارات والأصوات من الإعدادات.")
                            .foregroundStyle(.secondary)
                        ShortcutsLink()
                            .frame(maxWidth: .infinity)
                    }
                    .padding(24)
                }
                .navigationTitle("إعداد الاختصار")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("تم") { showInstructions = false }
                    }
                }
            }
        }
        .alert("تعذّر فتح الاختصار", isPresented: $showOpenError) {
            Button("الإعداد يدويًا") { showInstructions = true }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("يمكنك إعداد الحفظ التلقائي في تطبيق الاختصارات.")
        }
    }

    private var phonePreview: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 38)
                .fill(LinearGradient(colors: [Color.white, Color.gray.opacity(0.18), Color(uiColor: .systemBackground)], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 38)
                .strokeBorder(Color.primary.opacity(0.8), lineWidth: 5)
            Capsule()
                .fill(Color.black)
                .frame(width: 90, height: 24)
                .padding(.top, 14)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image("OnboardingIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Spacer()
                    Image(systemName: "ellipsis")
                }
                Text("حفظ مقطع")
                    .font(.title3.bold())
            }
            .foregroundStyle(.white)
            .padding(20)
            .background(LinearGradient(colors: [Color(uiColor: .clipPrimaryStrong), Color(uiColor: .clipInk)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26))
            .padding(.horizontal, 28)
            .padding(.top, 98)
        }
    }
}
