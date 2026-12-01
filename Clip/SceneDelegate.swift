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
        
        if let context = connectionOptions.urlContexts.first
        {
            self.open(context)
        }
    }

    func sceneWillEnterForeground(_ scene: UIScene)
    {
        // Called as the scene transitions from the background to the foreground.
        // Use this method to undo the changes made on entering the background.
        
        guard DatabaseManager.shared.isStarted else { return }
        
        DatabaseManager.shared.refresh()
        
        guard !UIPasteboard.general.hasImages else {
            // Our duplicate detection does not work for images,
            // so don't automatically save images upon returning to foreground.
            return
        }
        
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
        guard !UserDefaults.standard.bool(forKey: "didShowAutomaticSavingSetupV1"),
              let root = self.window?.rootViewController,
              root.viewIfLoaded?.window != nil,
              root.presentedViewController == nil else { return }

        let controller = UIHostingController(rootView: AutomaticSavingSetupView())
        controller.modalPresentationStyle = .pageSheet
        root.present(controller, animated: true) {
            UserDefaults.standard.set(true, forKey: "didShowAutomaticSavingSetupV1")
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
private struct AutomaticSavingSetupView: View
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
                .accessibilityLabel("Close")
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)

            ScrollView {
                VStack(spacing: 18) {
                    phonePreview
                        .frame(maxWidth: 310)
                        .frame(height: 300)
                        .accessibilityHidden(true)

                    Text("New for iOS 27")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.pink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color.pink.opacity(0.10), in: Capsule())

                    Text("Add Shortcut")
                        .font(.largeTitle.bold())
                    Text("Save your clipboard automatically, without opening Clip.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    if importURL == nil {
                        Text("Set up the notification automation once in Shortcuts.")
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
                    Text("Add Shortcut")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(.white)
                        .background(Color.pink, in: Capsule())
                }
                .buttonStyle(.plain)

                Button { dismiss() } label: {
                    Text("Not Now")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(.thinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .background(Color(uiColor: .systemBackground))
        .sheet(isPresented: $showInstructions) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("Create the automation")
                            .font(.title2.bold())
                        Text("1. In Shortcuts, create a notification automation for this installed Clip app. Set the title filter to Contains: Clipboard Changed.")
                        Text("2. Add Get Clipboard, then this app’s Save Clipping action. Set Content to the Clipboard output. Do not leave it empty or add an If condition.")
                        Text("3. Choose Run Immediately if offered. Run the shortcut once and allow the requested access.")
                        Text("Keep Clip notifications enabled. You can turn off banners and sounds in Settings.")
                            .foregroundStyle(.secondary)
                        ShortcutsLink()
                            .frame(maxWidth: .infinity)
                    }
                    .padding(24)
                }
                .navigationTitle("Shortcut Setup")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { showInstructions = false }
                    }
                }
            }
        }
        .alert("Unable to Open Shortcut", isPresented: $showOpenError) {
            Button("Set Up Manually") { showInstructions = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You can still configure automatic saving in Shortcuts.")
        }
    }

    private var phonePreview: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 38)
                .fill(LinearGradient(colors: [.orange.opacity(0.22), .pink.opacity(0.33), Color(uiColor: .systemBackground)], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 38)
                .strokeBorder(Color.primary.opacity(0.8), lineWidth: 5)
            Capsule()
                .fill(Color.black)
                .frame(width: 90, height: 24)
                .padding(.top, 14)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image(systemName: "clipboard.fill")
                        .font(.title2)
                        .padding(10)
                        .background(.white.opacity(0.22), in: RoundedRectangle(cornerRadius: 12))
                    Spacer()
                    Image(systemName: "ellipsis")
                }
                Text("Save Clipping")
                    .font(.title3.bold())
            }
            .foregroundStyle(.white)
            .padding(20)
            .background(LinearGradient(colors: [.red.opacity(0.85), .pink], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26))
            .padding(.horizontal, 28)
            .padding(.top, 98)
        }
    }
}
