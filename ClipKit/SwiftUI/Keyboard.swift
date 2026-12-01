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
    @State private var searchVisible = false
    @State private var editingSearch = false
    @State private var searchQuery = ""
    @State private var arabicKeys = true
    @State private var symbolKeys = false
    @State private var activeMenu: NSManagedObjectID?
    @State private var menuAnchor = CGRect.zero
    @State private var editError: String?
    @State private var status = "اضغط مطولًا لإدارة المقطع"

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
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return PasteboardItem.visibleHistory(Array(pasteboardItems)).filter { item in
            if filter == .pinned && !item.isPinned { return false }
            if filter == .links && !Self.isLink(item) { return false }
            return query.isEmpty || (item.preferredRepresentation?.stringValue ?? "")
                .range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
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
                    Capsule()
                        .fill(isDark ? Color.white.opacity(0.25) : Color(white: 0.83))
                        .frame(width: 32, height: 4)
                        .padding(.top, 6)
                        .padding(.bottom, 8)
                        .accessibilityHidden(true)

                    if hasFullAccess {
                        toolbar
                        filters
                        if searchVisible { searchBar }
                        ScrollView {
                            VStack(spacing: 8) {
                                if searchVisible && editingSearch { searchKeys }
                                if filteredItems.isEmpty {
                                    Text(searchQuery.isEmpty && filter == .all ? "لا توجد مقاطع محفوظة" : "لا توجد مقاطع مطابقة")
                                        .font(.subheadline)
                                        .foregroundStyle(muted)
                                        .frame(maxWidth: .infinity, minHeight: 65)
                                        .padding(8)
                                } else {
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                                              alignment: .center, spacing: 8) {
                                        ForEach(filteredItems, id: \.objectID) { item in
                                            gridCard(item)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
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
                    footer
                }
                .padding(.horizontal, 12)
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
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(keyboardForeground)
                Image(systemName: "doc.on.doc.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(keyboardBackground)
            }
            .frame(width: 29, height: 29)
            .accessibilityHidden(true)
            Text("الحافظة").font(.system(size: 17, weight: .bold))
            Spacer()
            Button {
                closeMenu()
                withAnimation(.easeInOut(duration: 0.18)) {
                    searchVisible.toggle()
                    editingSearch = searchVisible
                    if !searchVisible { searchQuery = "" }
                }
            } label: {
                Image(systemName: searchVisible ? "xmark" : "magnifyingglass")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 34, height: 34)
                    .background(surface, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(searchVisible ? "إغلاق البحث" : "البحث")
        }
        .padding(.horizontal, 3)
        .padding(.bottom, 8)
    }

    private var filters: some View {
        HStack(spacing: 6) {
            ForEach(ClipboardFilter.allCases, id: \.self) { value in
                Button {
                    closeMenu()
                    withAnimation(.easeInOut(duration: 0.15)) { filter = value }
                } label: {
                    HStack(spacing: 4) {
                        if value == .pinned {
                            Image(systemName: "pin").font(.system(size: 11, weight: .semibold))
                        }
                        Text(value.title).font(.system(size: 12, weight: .semibold))
                    }
                    .padding(.horizontal, 15)
                    .frame(height: 29)
                    .foregroundStyle(filter == value ? keyboardBackground : keyboardForeground)
                    .background(filter == value ? keyboardForeground : surface, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(filter == value ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.bottom, 5)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(muted)
            Button {
                editingSearch = true
            } label: {
                Text(searchQuery.isEmpty ? "البحث في النصوص..." : searchQuery)
                    .lineLimit(1)
                    .foregroundStyle(searchQuery.isEmpty ? muted : keyboardForeground)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                    editingSearch = true
                } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(muted) }
                .buttonStyle(.plain)
                .accessibilityLabel("مسح البحث")
            }
            Button(editingSearch ? "تم" : "تعديل") {
                editingSearch.toggle()
            }
            .font(.caption.weight(.semibold))
            .buttonStyle(.plain)
        }
        .font(.system(size: 13))
        .padding(8)
        .background(surface, in: RoundedRectangle(cornerRadius: 12))
        .padding(.bottom, 4)
    }

    // Keyboard extensions cannot invoke another system keyboard reliably.
    // These local search keys update only the filter, not the host text field.
    private var searchKeys: some View {
        let rows: [[String]] = symbolKeys
            ? [Array("1234567890").map(String.init), Array("@._-/:?&").map(String.init)]
            : (arabicKeys
                ? [Array("ضصثقفغعهخح").map(String.init), Array("شسيبلاتنمك").map(String.init), Array("ئءؤرلاىةوزظ").map(String.init), Array("ذجدطأإآ").map(String.init)]
                : [Array("qwertyuiop").map(String.init), Array("asdfghjkl").map(String.init), Array("zxcvbnm").map(String.init)])
        return VStack(spacing: 4) {
            ForEach(rows.indices, id: \.self) { index in
                HStack(spacing: 3) {
                    ForEach(rows[index].indices, id: \.self) { key in
                        let character = rows[index][key]
                        searchKey(character) { searchQuery += character }
                    }
                }
            }
            HStack(spacing: 4) {
                searchKey(arabicKeys ? "ABC" : "عربي") {
                    arabicKeys.toggle()
                    symbolKeys = false
                }
                searchKey(symbolKeys ? "أب" : "123") { symbolKeys.toggle() }
                searchKey("مسافة") { searchQuery += " " }
                searchKey("⌫") {
                    if !searchQuery.isEmpty { searchQuery.removeLast() }
                }
                searchKey("تم") { editingSearch = false }
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(6)
        .background(surface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func searchKey(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .frame(maxWidth: .infinity, minHeight: 27)
                .background(keyboardBackground, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(border))
        }
        .buttonStyle(.plain)
    }

    private func gridCard(_ item: PasteboardItem) -> some View {
        GeometryReader { proxy in
            KeyboardGridCard(item: item, dark: isDark)
                .contentShape(Rectangle())
                .gesture(LongPressGesture(minimumDuration: 0.45, maximumDistance: 10)
                    .exclusively(before: TapGesture())
                    .onEnded { result in
                        switch result {
                        case .first:
                            menuAnchor = proxy.frame(in: .named("clipboardKeyboard"))
                            withAnimation(.easeInOut(duration: 0.15)) { activeMenu = item.objectID }
                        case .second:
                            paste(item)
                        }
                    })
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { paste(item) }
                .accessibilityAction(named: Text(item.isPinned ? "إلغاء التثبيت" : "تثبيت")) {
                    edit(item, pinned: !item.isPinned)
                }
                .accessibilityAction(named: Text("حذف")) { edit(item, delete: true) }
        }
        .frame(height: 108)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle().fill(border).frame(height: 1)
            HStack(spacing: 8) {
                if needsInputModeSwitchKey {
                    SwitchKeyboardButton(inputViewController: inputViewController,
                                         tintColor: isDark ? .white : .clipPink,
                                         configuration: .init(pointSize: 24))
                        .frame(width: 34, height: 34)
                        .accessibilityLabel("تبديل لوحة المفاتيح")
                } else {
                    Color.clear.frame(width: 34, height: 34)
                }
                Spacer(minLength: 0)
                Text(status)
                    .font(.system(size: 10))
                    .foregroundStyle(muted)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Button {
                    if editingSearch {
                        if !searchQuery.isEmpty { searchQuery.removeLast() }
                    } else {
                        inputViewController?.textDocumentProxy.deleteBackward()
                    }
                } label: {
                    Image(systemName: "delete.left")
                        .font(.system(size: 23, weight: .regular))
                        .frame(width: 34, height: 34)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("حذف الحرف السابق")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
        }
        .padding(.top, 5)
    }

    private func menuPosition(in size: CGSize) -> CGPoint {
        let width = min(200, max(120, size.width - 24))
        let height: CGFloat = 135
        let minX = min(width / 2 + 8, size.width / 2)
        let maxX = max(minX, size.width - width / 2 - 8)
        let minY = min(height / 2 + 6, size.height / 2)
        let maxY = max(minY, size.height - height / 2 - 6)
        let proposedY = menuAnchor.minY >= height + 8
            ? menuAnchor.minY - height / 2 - 6 : menuAnchor.maxY + height / 2 + 6
        return CGPoint(x: min(maxX, max(minX, menuAnchor.midX)),
                       y: min(maxY, max(minY, proposedY)))
    }

    private func menu(_ item: PasteboardItem) -> some View {
        VStack(spacing: 0) {
            menuRow(item.isPinned ? "إلغاء التثبيت" : "تثبيت", icon: item.isPinned ? "pin.slash" : "pin") {
                edit(item, pinned: !item.isPinned)
            }
            Divider()
            menuRow("لصق", icon: "doc.on.doc") {
                closeMenu()
                paste(item)
            }
            .disabled(item.preferredRepresentation?.stringValue == nil)
            Divider()
            menuRow("حذف", icon: "trash") { edit(item, delete: true) }
        }
        .background(keyboardBackground.opacity(0.98), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(border))
        .shadow(color: Color.black.opacity(0.19), radius: 14, y: 5)
        .transition(.scale(scale: 0.95).combined(with: .opacity))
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                Text(type).font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 3)
                Text(Self.timeFormatter.localizedString(for: item.date, relativeTo: Date()))
                    .font(.system(size: 10))
                    .lineLimit(1)
                    .foregroundStyle(dark ? Color(white: 0.68) : Color(white: 0.42))
            }
            .foregroundStyle(dark ? Color(white: 0.83) : Color(white: 0.33))
            if isImage {
                Label("صورة محفوظة", systemImage: "photo")
                    .font(.system(size: 13))
            } else {
                Text(text)
                    .font(.system(size: 13))
                    .lineSpacing(3)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, textDirection)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(dark ? Color.white : Color.black)
        .padding(.horizontal, 11)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(dark ? Color(white: item.isPinned ? 0.25 : 0.19) : Color(white: item.isPinned ? 0.94 : 0.965),
                    in: RoundedRectangle(cornerRadius: 17, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous)
            .strokeBorder(dark ? Color.white.opacity(item.isPinned ? 0.35 : 0.12) : Color.black.opacity(item.isPinned ? 0.26 : 0.07)))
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
            self.status = delete ? "تم حذف المقطع" : (pinned == true ? "تم تثبيت المقطع" : "تم إلغاء التثبيت")
        } catch {
            self.closeMenu()
            self.editError = error.localizedDescription
        }
    }

    func paste(_ pasteboardItem: PasteboardItem)
    {
        guard !pasteboardItem.isDeleted, !pasteboardItem.isMarkedForDeletion, let text = pasteboardItem.preferredRepresentation?.stringValue else { return }
        self.status = "تم لصق النص"
        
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
