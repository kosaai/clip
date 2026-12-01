//
//  Keyboard.swift
//  ClipKit
//
//  Created by Riley Testut on 5/25/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import SwiftUI
import CoreData
import UIKit

import Roxas

@objc
private protocol RSTApplication: AnyObject
{
    @objc(openURL:options:completionHandler:)
    func open(_ url: URL, options: [UIApplication.OpenExternalURLOptionsKey : Any], completionHandler completion: (@MainActor @Sendable (Bool) -> Void)?)
}

public struct Keyboard: View
{
    private let inputViewController: UIInputViewController?
    private let needsInputModeSwitchKey: Bool
    private let hasFullAccess: Bool
    private let appearance: ClipKeyboardAppearance
    @Environment(\.colorScheme) private var systemColorScheme

    private var isDark: Bool {
        switch appearance {
        case .system: return systemColorScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }

    private var keyboardForeground: Color { isDark ? .white : Color(.clipPink) }
    private var keyboardBackground: Color { isDark ? Color(red: 0.12, green: 0.13, blue: 0.14) : Color(white: 0.93) }
    
    @FetchRequest(fetchRequest: PasteboardItem.historyFetchRequest())
    private var pasteboardItems: FetchedResults<PasteboardItem>
    
    @State private var activeMenu: NSManagedObjectID?
    @State private var editError: String?
    @Environment(\.horizontalSizeClass)
    private var horizontalSizeClass
    
    public init(inputViewController: UIInputViewController?,
                needsInputModeSwitchKey: Bool? = nil,
                hasFullAccess: Bool? = nil,
                appearance: ClipKeyboardAppearance = UserDefaults.shared.clipKeyboardAppearance)
    {
        self.inputViewController = inputViewController
        self.needsInputModeSwitchKey = needsInputModeSwitchKey ?? inputViewController?.needsInputModeSwitchKey ?? false
        self.hasFullAccess = hasFullAccess ?? inputViewController?.hasFullAccess ?? true
        self.appearance = appearance
    }
        
    public var body: some View {
        ZStack(alignment: .bottomTrailing) {
            
            if !self.hasFullAccess
            {
                ScrollView {
                VStack(spacing: 12) {
                    VStack(spacing: 16) {
                        Text("الوصول الكامل غير مفعّل")
                            .font(.title)
                        Text("اسمح بالوصول الكامل لهذه اللوحة من الإعدادات للوصول إلى المقاطع المحفوظة.")
                            .font(.body)
                    }
                    
                    Button(action: self.openSettings) {
                        Text("فتح الإعدادات")
                            .font(Font(UIFont.preferredFont(forTextStyle: .title3)))
                            .foregroundColor(keyboardForeground)
                    }
                    
                    Button(action: self.pasteUUID) {
                        Text("لصق معرّف عشوائي")
                            .font(Font(UIFont.preferredFont(forTextStyle: .title3)))
                            .foregroundColor(keyboardForeground)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding()
                .multilineTextAlignment(.center)
                }
                .padding(.bottom, self.needsInputModeSwitchKey ? 46 : 0)
            }
            else if PasteboardItem.visibleHistory(Array(self.pasteboardItems)).isEmpty
            {
                VStack(spacing: 16) {
                    Text("لا توجد مقاطع محفوظة")
                        .font(.title)
                    Text("ستظهر هنا العناصر التي نسختها إلى الحافظة.")
                        .font(.body)
                }
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
                .padding()
            }
            else
            {
                let list = List(PasteboardItem.visibleHistory(Array(self.pasteboardItems)), id: \.objectID) { (pasteboardItem) in
                    VStack(spacing: 6) {
                        ClippingCell(pasteboardItem: pasteboardItem, darkCard: isDark)
                            .contentShape(Rectangle())
                            .gesture(LongPressGesture(minimumDuration: 0.45).exclusively(before: TapGesture()).onEnded { result in
                                switch result {
                                case .first:
                                    withAnimation(.easeInOut(duration: 0.18)) {
                                        activeMenu = activeMenu == pasteboardItem.objectID ? nil : pasteboardItem.objectID
                                    }
                                case .second:
                                    if activeMenu != nil { activeMenu = nil }
                                    else { self.paste(pasteboardItem) }
                                }
                            })
                            .accessibilityAddTraits(.isButton)
                            .accessibilityAction { self.paste(pasteboardItem) }
                            .accessibilityAction(named: Text(pasteboardItem.isPinned ? "إلغاء التثبيت" : "تثبيت")) {
                                edit(pasteboardItem, pinned: !pasteboardItem.isPinned)
                            }
                            .accessibilityAction(named: Text("حذف")) { edit(pasteboardItem, delete: true) }
                        if activeMenu == pasteboardItem.objectID {
                            HStack {
                                Button {
                                    edit(pasteboardItem, pinned: !pasteboardItem.isPinned)
                                } label: {
                                    Label(pasteboardItem.isPinned ? "إلغاء التثبيت" : "تثبيت", systemImage: pasteboardItem.isPinned ? "pin.slash" : "pin")
                                        .frame(maxWidth: .infinity)
                                }
                                Button(role: .destructive) {
                                    edit(pasteboardItem, delete: true)
                                } label: {
                                    Label("حذف", systemImage: "trash")
                                        .frame(maxWidth: .infinity)
                                }
                            }
                            .font(.subheadline.weight(.semibold))
                            .buttonStyle(.bordered)
                            .padding(6)
                            .background(isDark ? Color(white: 0.20) : .white, in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                    .foregroundStyle(keyboardForeground)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(makeInsets())
                }
                .padding(.top, 8)
                .padding(.bottom, self.needsInputModeSwitchKey ? 46 : 0) // iPadOS sometimes places List too close to toolbar, so add padding.
                
                if #available(iOS 16.4, *)
                {
                    list
                        .scrollContentBackground(.hidden)
                        .scrollBounceBehavior(.always, axes: .vertical)
                }
                else
                {
                    list
                }
            }
            
            if self.needsInputModeSwitchKey
            {
                let offset = (self.horizontalSizeClass == .regular) ? 16.0 : 8.0
                
                SwitchKeyboardButton(inputViewController: self.inputViewController,
                                     tintColor: isDark ? .white : .clipPink,
                                     configuration: .init(textStyle: .title2))
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .padding(.vertical, 8)
                    .background(Blur())
                    .blurStyle(isDark ? .dark : .extraLight)
                    .clipShape(Circle())
                    .offset(x: offset, y: -offset)
            }
        }
        .background(keyboardBackground)
        .foregroundStyle(keyboardForeground)
        .environment(\.colorScheme, isDark ? .dark : .light)
        .tint(keyboardForeground)
        .overlay(alignment: .top) {
            if let editError {
                Button { self.editError = nil } label: {
                    Text("تعذّر تعديل المقطع: " + editError)
                        .font(.caption)
                        .padding(8)
                        .foregroundStyle(Color.white)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 12))
                }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar"))
        .edgesIgnoringSafeArea(.all)
        .onAppear {
            UITableView.appearance().backgroundColor = .clear
            UITableView.appearance().separatorStyle = .none
            UITableView.appearance().contentInset = UIEdgeInsets(top: 8, left: 0, bottom: 8, right: 0)
            
            UITableViewCell.appearance().backgroundColor = .clear
        }
    }
    
    private func makeInsets() -> EdgeInsets
    {
        var insets = EdgeInsets()
        insets.top = 6
        insets.bottom = 6
        insets.leading = 12
        insets.trailing = 12
        return insets
    }
}

private extension Keyboard
{
    @MainActor
    func edit(_ item: PasteboardItem, pinned: Bool? = nil, delete: Bool = false)
    {
        do {
            try DatabaseManager.shared.updateClipping(item, pinned: pinned, delete: delete)
            self.activeMenu = nil
        } catch { self.editError = error.localizedDescription }
    }

    func paste(_ pasteboardItem: PasteboardItem)
    {
        guard let text = pasteboardItem.preferredRepresentation?.stringValue else { return }
        
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        CFNotificationCenterPostNotification(center, .ignoreNextPasteboardChange, nil, nil, true)
        
        UIPasteboard.general.copy(pasteboardItem)
        
        self.paste(text)
    }
    
    func pasteUUID()
    {
        let uuid = UUID().uuidString
        self.paste(uuid)
    }
    
    func paste(_ text: String)
    {
        self.inputViewController?.textDocumentProxy.insertText(text)
        self.inputViewController?.inputView?.playInputClick()
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            self.inputViewController?.advanceToNextInputMode()
        }
    }
    
    func openSettings()
    {
        // NSExtensionContext.openURL() can only be called from Today extensions.
        // As a workaround, we can just call UIApplication.openURL(),
        // but we can't call it directly because it's marked as unavailable for extensions.
        guard
            let application = (UIApplication.self as AnyObject).value(forKey: "sharedApplication") as? UIApplication
        else { return }
        
        // UIApplication.openSettingsURLString doesn't work from keyboard extension,
        // so instead we open Clip which will then open Settings.
        let openURL = URL(string: "clip://settings")!
        
        let tempApp = unsafeBitCast(application, to: RSTApplication.self)
        tempApp.open(openURL, options: [:], completionHandler: nil)
    }
}

struct Keyboard_Previews: PreviewProvider
{
    static var previews: some View
    {
        Preview.prepare()
        
        let context = DatabaseManager.shared.persistentContainer.viewContext
        let date = Date().addingTimeInterval(-1 * 60 * 60)
        
        _ = PasteboardItem.make(item: "Hello SwiftUI!" as NSString, date: date, context: context)
        _ = PasteboardItem.make(item: NSURL(string: "https://rileytestut.com")!, date: date, context: context)
        _ = PasteboardItem.make(item: "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat. Duis aute irure dolor in reprehenderit in voluptate velit esse cillum dolore eu fugiat nulla pariatur. Excepteur sint occaecat cupidatat non proident, sunt in culpa qui officia deserunt mollit anim id est laborum." as NSString, date: date, context: context)
                
        return Group {
            Keyboard(inputViewController: nil, needsInputModeSwitchKey: true)
            Keyboard(inputViewController: nil, needsInputModeSwitchKey: true, hasFullAccess: false)
        }
        .background(Color(.lightGray))
        .environment(\.managedObjectContext, context)
        .previewLayout(.fixed(width: 375, height: 500))
    }
}
