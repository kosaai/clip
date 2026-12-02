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

private enum ClipboardFilter: String, CaseIterable {
    case all, pinned, links
    var title: String {
        switch self {
        case .all: return "الكل"
        case .pinned: return "المثبّتة"
        case .links: return "الروابط"
        }
    }
}

public struct Keyboard: View
{
    private let inputViewController: UIInputViewController?
    private let needsInputModeSwitchKey: Bool
    private let hasFullAccess: Bool
    private let appearance: ClipKeyboardAppearance
    @Environment(\.colorScheme) private var systemColorScheme
    @FetchRequest(fetchRequest: PasteboardItem.historyFetchRequest())
    private var pasteboardItems: FetchedResults<PasteboardItem>

    @State private var filter: ClipboardFilter = .all
    @State private var grid = false
    @State private var editing = false
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motion: Animation? { reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86) }
    @State private var activeMenu: NSManagedObjectID?
    @State private var menuAnchor = CGRect.zero
    @State private var editError: String?

    private var isDark: Bool {
        switch appearance {
        case .system: return systemColorScheme == .dark
        case .light: return false
        case .dark: return true
        }
    }

    private var keyboardForeground: Color { isDark ? .white : Color(white: 0.09) }
    private var keyboardBackground: Color { isDark ? Color(white: 0.10) : .white }
    private var muted: Color { isDark ? Color(white: 0.67) : Color(white: 0.43) }
    private var surface: Color { isDark ? Color(white: 0.19) : Color(white: 0.965) }
    private var border: Color { isDark ? Color.white.opacity(0.13) : Color.black.opacity(0.08) }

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

    private var filteredItems: [PasteboardItem] {
        return PasteboardItem.visibleHistory(Array(pasteboardItems)).filter { item in
            if filter == .pinned && !item.isPinned { return false }
            if filter == .links && !Self.isLink(item) { return false }
            return true
        }
    }

    private var menuItem: PasteboardItem? {
        guard let id = activeMenu else { return nil }
        return pasteboardItems.first { $0.objectID == id && !$0.isDeleted && !$0.isMarkedForDeletion }
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack {
                VStack(spacing: 0) {
                    if hasFullAccess {
                        toolbar
                        filters
                        ScrollView {
                            VStack(spacing: 8) {
                                if filteredItems.isEmpty {
                                    Text(filter == .all ? "لا توجد مقاطع محفوظة" : "لا توجد مقاطع مطابقة")
                                        .font(.subheadline)
                                        .foregroundStyle(muted)
                                        .frame(maxWidth: .infinity, minHeight: 65)
                                        .padding(8)
                                } else {
                                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: grid ? 2 : 1),
                                              alignment: .center, spacing: 8) {
                                        ForEach(filteredItems, id: \.objectID) { item in
                                            gridCard(item)
                                        }
                                    }
                                }
                            }
                            .padding(.top, 2)
                        }
                        .scrollIndicators(.hidden)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ScrollView {
                            VStack(spacing: 10) {
                                Text("الوصول الكامل غير مفعّل").font(.headline)
                                Text("اسمح بالوصول الكامل لهذه اللوحة من الإعدادات للوصول إلى المقاطع المحفوظة.")
                                    .font(.subheadline).foregroundStyle(muted)
                                Button("فتح الإعدادات", action: openSettings)
                                Button("لصق معرّف عشوائي", action: pasteUUID)
                            }
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(10)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .opacity(appeared || reduceMotion ? 1 : 0)
                .offset(y: appeared || reduceMotion ? 0 : 14)
                .onAppear { withAnimation(motion) { appeared = true } }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(keyboardBackground)

                if let item = menuItem {
                    Color.black.opacity(0.08)
                        .contentShape(Rectangle())
                        .onTapGesture { closeMenu() }
                    menu(item)
                        .frame(width: min(200, max(120, geometry.size.width - 24)))
                        .position(menuPosition(in: geometry.size))
                }

                if let editError {
                    VStack {
                        Button {
                            self.editError = nil
                        } label: {
                            Text("تعذّر تعديل المقطع: " + editError)
                                .font(.caption)
                                .padding(8)
                                .foregroundStyle(Color.white)
                                .background(Color.black, in: RoundedRectangle(cornerRadius: 12))
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                }
            }
            .coordinateSpace(name: "clipboardKeyboard")
            .clipped()
        }
        .background(keyboardBackground)
        .foregroundStyle(keyboardForeground)
        .tint(keyboardForeground)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar"))
        .ignoresSafeArea(.container, edges: [.top, .bottom])
    }

    private var toolbar: some View {
        HStack(spacing: 7) {
            Button {
                closeMenu()
                DatabaseManager.shared.savePasteboard(location: nil) { result in
                    if case .failure(let error) = result {
                        if case PasteboardError.duplicateItem = error { return }
                        editError = error.localizedDescription
                    }
                }
            } label: {
                HStack(spacing: 6) { Image(systemName: "plus"); Text("إضافة نسخة") }
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .foregroundStyle(keyboardBackground)
                    .background(keyboardForeground, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            Button {
                closeMenu()
                withAnimation(motion) { grid.toggle() }
            } label: {
                Image(systemName: "square.grid.2x2")
                    .foregroundStyle(grid ? keyboardBackground : keyboardForeground)
                    .frame(width: 40, height: 34)
                    .background(grid ? keyboardForeground : surface, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("تغيير العرض")
            Button {
                closeMenu()
                withAnimation(motion) { editing.toggle() }
            } label: {
                Label(editing ? "تم" : "تحرير", systemImage: editing ? "checkmark" : "pencil")
                    .font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 9)
                    .frame(height: 34)
                    .background(surface, in: RoundedRectangle(cornerRadius: 10))
            }
            .buttonStyle(.plain)
            if needsInputModeSwitchKey {
                SwitchKeyboardButton(inputViewController: inputViewController,
                                     tintColor: isDark ? .white : .black,
                                     configuration: .init(pointSize: 20))
                    .frame(width: 34, height: 34)
                    .background(surface, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityLabel("تبديل لوحة المفاتيح")
            }
        }
        .padding(.top, 5)
        .padding(.bottom, 7)
    }

    private var filters: some View {
        HStack(spacing: 6) {
            ForEach(ClipboardFilter.allCases, id: \.self) { value in
                Button {
                    closeMenu()
                    withAnimation(motion) { filter = value }
                } label: {
                    HStack(spacing: 4) {
                        if value == .pinned {
                            Image(systemName: "pin").font(.system(size: 11, weight: .semibold))
                        }
                        Text(value.title).font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 15)
                    .frame(height: 29)
                    .foregroundStyle(filter == value ? keyboardForeground : muted)
                    .background(filter == value ? surface : Color.clear, in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(filter == value ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Text("\(filteredItems.count) نسخة")
                .font(.system(size: 10))
                .foregroundStyle(muted)
        }
        .padding(.bottom, 5)
    }

    private func gridCard(_ item: PasteboardItem) -> some View {
        GeometryReader { proxy in
            HStack(spacing: 7) {
                Button {
                    if editing {
                        menuAnchor = proxy.frame(in: .named("clipboardKeyboard"))
                        withAnimation(motion) { activeMenu = item.objectID }
                    } else { paste(item) }
                } label: {
                    KeyboardGridCard(item: item, dark: isDark, compact: !grid)
                }
                .buttonStyle(.plain)
                .accessibilityAction(named: Text(item.isPinned ? "إلغاء التثبيت" : "تثبيت")) {
                    edit(item, pinned: !item.isPinned)
                }
                Button {
                    if editing { edit(item, delete: true) }
                    else {
                        menuAnchor = proxy.frame(in: .named("clipboardKeyboard"))
                        withAnimation(motion) { activeMenu = item.objectID }
                    }
                } label: {
                    Image(systemName: editing ? "minus.circle.fill" : "ellipsis.circle")
                        .font(.system(size: 22))
                        .foregroundStyle(editing ? Color.red : keyboardForeground)
                        .frame(width: grid ? 24 : 31, height: 44)
                        .frame(maxHeight: .infinity, alignment: grid ? .top : .center)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(editing ? "حذف" : "خيارات المقطع")
            }
            .padding(.horizontal, grid ? 8 : 10)
            .padding(.vertical, 7)
            .background(surface, in: RoundedRectangle(cornerRadius: 12))
        }
        .frame(height: grid ? 99 : 61)
    }

    private func menuPosition(in size: CGSize) -> CGPoint {
        let width = min(200, max(120, size.width - 24))
        let height: CGFloat = 135
        let minX = min(width / 2 + 8, size.width / 2)
        let maxX = max(minX, size.width - width / 2 - 8)
        let minY = min(height / 2 + 6, size.height / 2)
        let maxY = max(minY, size.height - height / 2 - 6)
        let buttonX = menuAnchor.minX + (grid ? 20 : 25)
        let buttonY = grid ? menuAnchor.minY + 29 : menuAnchor.midY
        let proposedX = buttonX + width / 2 + 20 <= size.width - 8 ? buttonX + width / 2 + 20 : buttonX - width / 2 - 20
        let proposedY = buttonY
        return CGPoint(x: min(maxX, max(minX, proposedX)),
                       y: min(maxY, max(minY, proposedY)))
    }

    private func menu(_ item: PasteboardItem) -> some View {
        VStack(spacing: 0) {
            menuRow(item.isPinned ? "إلغاء التثبيت" : "تثبيت", icon: item.isPinned ? "pin.slash" : "pin") {
                edit(item, pinned: !item.isPinned)
            }
            Divider()
            menuRow(item.preferredRepresentation?.type == .image ? "نسخ الصورة" : "لصق", icon: "doc.on.doc") {
                closeMenu()
                paste(item)
            }
            .disabled(item.preferredRepresentation?.stringValue == nil && item.preferredRepresentation?.imageValue == nil)
            Divider()
            menuRow("حذف", icon: "trash") { edit(item, delete: true) }
        }
        .background(keyboardBackground.opacity(0.98), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(border))
        .shadow(color: Color.black.opacity(0.19), radius: 14, y: 5)
        .transition(.offset(y: reduceMotion ? 0 : 10).combined(with: .opacity))
    }

    private func menuRow(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Image(systemName: icon)
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 14)
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func closeMenu() {
        withAnimation(.easeInOut(duration: 0.15)) { activeMenu = nil }
    }

    fileprivate static func isLink(_ item: PasteboardItem) -> Bool {
        guard let representation = item.preferredRepresentation else { return false }
        if representation.type == .url { return true }
        guard let text = representation.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: text), let scheme = url.scheme?.lowercased() else { return false }
        return (scheme == "https" || scheme == "http") && url.host != nil
    }
}

private struct KeyboardGridCard: View {
    @ObservedObject var item: PasteboardItem
    let dark: Bool
    var compact = false

    private var text: String { item.preferredRepresentation?.stringValue ?? "" }
    private var textDirection: LayoutDirection {
        guard let scalar = text.unicodeScalars.first(where: { CharacterSet.letters.contains($0) }) else { return .rightToLeft }
        let value = scalar.value
        return (0x0590...0x08FF).contains(value) || (0xFB1D...0xFDFF).contains(value) || (0xFE70...0xFEFF).contains(value)
            ? .rightToLeft : .leftToRight
    }

    private static let timeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "ar")
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    var body: some View {
        let link = Keyboard.isLink(item)
        let isImage = item.preferredRepresentation?.type == .image
        let type = link ? "رابط" : (isImage ? "صورة" : "نص")
        let icon = item.isPinned ? "pin.fill" : (link ? "link" : (isImage ? "photo" : "doc.on.doc"))
        HStack(spacing: 10) {
            if compact {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundStyle(dark ? Color(white: 0.62) : Color(white: 0.55))
                    .frame(width: 30)
            }
            VStack(alignment: .leading, spacing: 3) {
                if isImage, let image = item.preferredRepresentation?.imageValue {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: compact ? 30 : 52)
                } else {
                Text(text)
                    .font(.system(size: 14, weight: .medium))
                    .lineSpacing(2)
                    .lineLimit(compact ? 1 : 3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, textDirection)
                }
                Text((item.isPinned ? "مثبّتة · " : "") + Self.timeFormatter.localizedString(for: item.date, relativeTo: Date()))
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .foregroundStyle(dark ? Color(white: 0.62) : Color(white: 0.48))
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !compact { Spacer(minLength: 0) }
            }
        }
        .foregroundStyle(dark ? Color.white : Color.black)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: compact ? .leading : .topLeading)
        .contentShape(Rectangle())
        .clipped()
        .accessibilityLabel((item.isPinned ? "مثبّت، " : "") + type + "، " + text)
    }
}

private extension Keyboard
{
    @MainActor
    func edit(_ item: PasteboardItem, pinned: Bool? = nil, delete: Bool = false)
    {
        do {
            try DatabaseManager.shared.updateClipping(item, pinned: pinned, delete: delete)
            self.closeMenu()
        } catch {
            self.closeMenu()
            self.editError = error.localizedDescription
        }
    }

    func paste(_ pasteboardItem: PasteboardItem)
    {
        guard !pasteboardItem.isDeleted, !pasteboardItem.isMarkedForDeletion else { return }
        if pasteboardItem.preferredRepresentation?.type == .image {
            UIPasteboard.general.copy(pasteboardItem)
            self.inputViewController?.inputView?.playInputClick()
            return
        }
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
        
        guard UserDefaults.shared.clipSwitchKeyboardAfterPaste else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            guard UserDefaults.shared.clipSwitchKeyboardAfterPaste else { return }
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
