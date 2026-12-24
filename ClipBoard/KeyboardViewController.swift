//
//  KeyboardViewController.swift
//  ClipBoard
//
//  Created by Riley Testut on 5/25/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import UIKit
import SwiftUI
import Roxas

import ClipKit

class KeyboardViewController: UIInputViewController
{
    private var hostingViewController: UIHostingController<AnyView>!
    private var heightConstraint: NSLayoutConstraint!
    private var appliedAppearance: ClipKeyboardAppearance?
    private var appliedFullAccess: Bool?
    
    override init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?)
    {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
        UserDefaults.shared.registerAppDefaults()
        
        if DatabaseManager.shared.persistentContainer.persistentStoreCoordinator.persistentStores.isEmpty
        {
            if !self.hasFullAccess
            {
                // Use temporary in-memory store if we don't have full access.
                // Without a shared App Group container the keyboard keeps
                // its own persistent store instead of losing every copy.
                let inMemoryStoreDescription = NSPersistentStoreDescription()
                inMemoryStoreDescription.type = NSInMemoryStoreType
                DatabaseManager.shared.persistentContainer.persistentStoreDescriptions = [inMemoryStoreDescription]
            }
            
            DatabaseManager.shared.persistentContainer.shouldAddStoresAsynchronously = false
            DatabaseManager.shared.prepare { (result) in
                switch result
                {
                case .failure(let error): print("Failed to prepare database:", error)
                case .success: break
                }
            }
        }
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func viewDidLoad()
    {
        super.viewDidLoad()
        
        self.inputView?.allowsSelfSizing = true
        
        self.hostingViewController = UIHostingController(rootView: self.makeRootView())
        self.appliedAppearance = UserDefaults.shared.clipKeyboardAppearance
        self.appliedFullAccess = self.hasFullAccess
        self.hostingViewController.view.backgroundColor = .clear
        
        self.addChild(self.hostingViewController)
        self.inputView?.addSubview(self.hostingViewController.view, pinningEdgesWith: .zero)
        self.hostingViewController.didMove(toParent: self)
        
        self.applyKeyboardSettings()
    }

    override func viewWillAppear(_ animated: Bool)
    {
        super.viewWillAppear(animated)
        DatabaseManager.shared.refresh()
        self.applyKeyboardSettings()

        // Catch up on anything copied while the app was suspended: opening
        // the keyboard is a foreground moment where the clipboard can be
        // read. Deduplicated by changeCount, so this is a no-op when the
        // current clipboard was already captured.
        if self.hasFullAccess {
            DatabaseManager.shared.captureCurrentPasteboard(location: nil, isBackgroundAttempt: false) { _ in }
        }
    }

    private func makeRootView() -> AnyView
    {
        AnyView(Keyboard(inputViewController: self, appearance: UserDefaults.shared.clipKeyboardAppearance)
            .environment(\.managedObjectContext, DatabaseManager.shared.persistentContainer.viewContext))
    }

    private func applyKeyboardSettings()
    {
        let appearance = UserDefaults.shared.clipKeyboardAppearance
        let style: UIUserInterfaceStyle = appearance == .system ? .unspecified : (appearance == .dark ? .dark : .light)
        self.overrideUserInterfaceStyle = style
        self.hostingViewController.overrideUserInterfaceStyle = style
        if appliedAppearance != appearance || appliedFullAccess != self.hasFullAccess {
            self.hostingViewController.rootView = self.makeRootView()
            self.appliedAppearance = appearance
            self.appliedFullAccess = self.hasFullAccess
        }
        self.heightConstraint?.constant = self.preferredKeyboardHeight()
        self.view.setNeedsUpdateConstraints()
        self.view.setNeedsLayout()
    }

    private func preferredKeyboardHeight() -> CGFloat
    {
        let screen = self.view.window?.windowScene?.screen ?? UIScreen.main
        let bounds = screen.bounds
        let landscape = bounds.width > bounds.height
        let height = bounds.height
        let ratio: CGFloat
        let minimum: CGFloat
        let maximum: CGFloat
        switch UserDefaults.shared.clipKeyboardSize {
        case .normal:
            ratio = landscape ? 0.40 : 0.32
            minimum = landscape ? 140 : 230
            maximum = landscape ? 190 : 300
        case .medium:
            ratio = landscape ? 0.48 : 0.41
            minimum = landscape ? 165 : 280
            maximum = landscape ? 230 : 400
        case .large:
            ratio = landscape ? 0.57 : 0.50
            minimum = landscape ? 190 : 320
            maximum = landscape ? 270 : 520
        }
        return min(maximum, min(height * 0.60, max(minimum, height * ratio)))
    }

    override func updateViewConstraints()
    {
        super.updateViewConstraints()
                
        if self.heightConstraint == nil
        {
            for constraint in self.view.constraintsAffectingLayout(for: .vertical)
            {
                // UIKit embeds height constraint, even if allowsSelfSizing is true.
                // Must set to non-required priority, or else it will conflict with
                // our own self-sizing constraint (annoyingly).
                constraint.priority = .defaultHigh
            }
            
            self.heightConstraint = self.view.heightAnchor.constraint(equalToConstant: self.preferredKeyboardHeight())
            self.heightConstraint.isActive = true
        }
    }
    
    override func viewWillLayoutSubviews()
    {
        if let heightConstraint = self.heightConstraint
        {
            heightConstraint.constant = self.preferredKeyboardHeight()
        }
        
        super.viewWillLayoutSubviews()
    }
}
