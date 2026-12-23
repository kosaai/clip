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

    private var keyboardForeground: Color { Color(uiColor: .clipInk) }
    private var keyboardBackground: Color { Color(uiColor: .clipBackground) }
    private var muted: Color { Color(uiColor: .clipMutedText) }
    private var surface: Color { Color(uiColor: .clipCard) }
    private var border: Color { Color(uiColor: .clipCardBorder) }
    private var primary: Color { Color(uiColor: .clipPrimaryStrong) }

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
                            VStack(spacing: 10) {
                                if filteredItems.isEmpty {
                                    Text(filter == .all ? "لا توجد مقاطع محفوظة" : "لا توجد مقاطع مطابقة")
                                        .font(.subheadline)
                                        .foregroundStyle(muted)
                                        .frame(maxWidth: .infinity, minHeight: 65)
                                        .padding(8)
                                } else {
                                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: grid ? 2 : 1),
                                              alignment: .center, spacing: 10) {
                                        ForEach(Array(filteredItems.enumerated()), id: \.element.objectID) { index, item in
                                            gridCard(item)
                                                .opacity(appeared || reduceMotion ? 1 : 0)
                                                .offset(y: appeared || reduceMotion ? 0 : 16)
                                                .animation(reduceMotion ? nil : .spring(response: 0.38, dampingFraction: 0.85).delay(min(Double(index), 8) * 0.045), value: appeared)
                                                .transition(reduceMotion ? .identity : .asymmetric(insertion: .opacity, removal: .opacity.combined(with: .scale(scale: 0.96))))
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
                        .environment(\.layoutDirection, .rightToLeft)
                        .frame(width: min(200, max(120, geometry.size.width - 24)))
                        .position(menuPosition(in: geometry.size))
                        .environment(\.layoutDirection, .leftToRight)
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
                                .background(Color(uiColor: .clipFilled), in: RoundedRectangle(cornerRadius: 12))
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
        .tint(primary)
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar"))
        .ignoresSafeArea(.container, edges: [.top, .bottom])
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            Button {
                closeMenu()
                withAnimation(motion) { grid.toggle() }
            } label: {
                Image(systemName: "square.grid.2x2")
                    .foregroundStyle(grid ? Color.white : primary)
                    .frame(width: 44, height: 44)
                    .background(grid ? Color(uiColor: .clipFilled) : surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(grid ? Color.clear : border))
            }
            .buttonStyle(ClipPressStyle())
            .accessibilityLabel("تغيير العرض")
            Button {
                closeMenu()
                withAnimation(motion) { editing.toggle() }
            } label: {
                Label(editing ? "تم" : "تحرير", systemImage: editing ? "checkmark" : "pencil")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(editing ? Color.white : primary)
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(editing ? Color(uiColor: .clipFilled) : surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(editing ? Color.clear : border))
            }
            .buttonStyle(ClipPressStyle())
            if needsInputModeSwitchKey {
                SwitchKeyboardButton(inputViewController: inputViewController,
                                     tintColor: .clipPrimaryStrong,
                                     configuration: .init(pointSize: 20))
                    .frame(width: 44, height: 44)
                    .background(surface, in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(border))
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
                    .padding(.horizontal, 16)
                    .frame(height: 42)
                    .foregroundStyle(filter == value ? Color.white : muted)
                    .background(filter == value ? Color(uiColor: .clipFilled) : surface, in: Capsule())
                    .overlay(Capsule().strokeBorder(filter == value ? Color.clear : border))
                }
                .buttonStyle(ClipPressStyle())
                .accessibilityAddTraits(filter == value ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Text("\(filteredItems.count) نسخة")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(primary)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color(uiColor: .clipPrimary).opacity(0.12), in: Capsule())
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
                .buttonStyle(ClipPressStyle())
                .accessibilityAction(named: Text(item.isPinned ? "إلغاء التثبيت" : "تثبيت")) {
                    edit(item, pinned: !item.isPinned)
                }
                GeometryReader { buttonProxy in
                Button {
                    if editing { edit(item, delete: true) }
                    else {
                        menuAnchor = buttonProxy.frame(in: .named("clipboardKeyboard"))
                        withAnimation(motion) { activeMenu = item.objectID }
                    }
                } label: {
                    Image(systemName: editing ? "minus.circle.fill" : "ellipsis.circle")
                        .font(.system(size: 22))
                        .foregroundStyle(editing ? Color(uiColor: .clipDestructive) : muted)
                        .frame(width: grid ? 24 : 31, height: 44)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .contentShape(Rectangle())
                }
                .buttonStyle(ClipPressStyle())
                .accessibilityLabel(editing ? "حذف" : "خيارات المقطع")
                }
                .frame(width: grid ? 24 : 31, height: 44)
            }
            .padding(.horizontal, grid ? 10 : 14)
            .padding(.vertical, 12)
            .background(surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(border))
            .shadow(color: Color.black.opacity(isDark ? 0.30 : 0.06), radius: 10, y: 4)
        }
        .frame(height: grid ? 122 : 104)
    }

    private func menuPosition(in size: CGSize) -> CGPoint {
        let width = min(200, max(120, size.width - 24))
        let height: CGFloat = 135
        let minX = min(width / 2 + 8, size.width / 2)
        let maxX = max(minX, size.width - width / 2 - 8)
        let minY = min(height / 2 + 6, size.height / 2)
        let maxY = max(minY, size.height - height / 2 - 6)
        let buttonX = menuAnchor.midX
        let buttonY = menuAnchor.midY
        let proposedX = buttonX + width / 2 + menuAnchor.width / 2 + 4 <= size.width - 8 ? buttonX + width / 2 + menuAnchor.width / 2 + 4 : buttonX - width / 2 - menuAnchor.width / 2 - 4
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
            .disabled(item.preferredRepresentation?.stringValue == nil && item.preferredRepresentation?.type != .image)
            Divider()
            menuRow("حذف", icon: "trash") { edit(item, delete: true) }
        }
        .background(surface.opacity(0.98), in: RoundedRectangle(cornerRadius: 18))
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
                    .foregroundStyle(title == "حذف" ? Color(uiColor: .clipDestructive) : primary)
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 14)
            .frame(height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(ClipPressStyle())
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

/// Modern press feedback without layout shift; respects Reduce Motion.
private struct ClipPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.82 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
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

    /// Short relative time like the reference cards: 5s, 28s, 1m, 2h, 3d.
    private var shortTime: String {
        let seconds = max(0, Int(Date().timeIntervalSince(item.date)))
        switch seconds {
        case ..<60: return "\(seconds)s"
        case ..<3600: return "\(seconds / 60)m"
        case ..<86400: return "\(seconds / 3600)h"
        default: return "\(seconds / 86400)d"
        }
    }

    private var isNumber: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && trimmed.allSatisfy { $0.isNumber || "+-. ".contains($0) }
    }

    var body: some View {
        let link = Keyboard.isLink(item)
        let isImage = item.preferredRepresentation?.type == .image
        let type = isImage ? "صورة" : (link ? "رابط" : (isNumber ? "رقم" : "نص"))
        let magenta = Color(uiColor: .clipPrimaryStrong)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(type)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(magenta)
                if item.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(magenta)
                        .accessibilityLabel("مثبّت")
                }
                Spacer(minLength: 0)
                Text(shortTime)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(magenta)
            }
            .environment(\.layoutDirection, .leftToRight)
            if isImage, let image = item.preferredRepresentation?.thumbnail(maxPixelSize: 240) {
                Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: compact ? 44 : 52)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text(text)
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .lineLimit(compact ? 2 : 3)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .environment(\.layoutDirection, textDirection)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Color(uiColor: .clipInk))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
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
        // Close the menu instantly so its animation cannot fight the
        // card-removal animation; the delete itself is the one animation.
        self.activeMenu = nil
        do {
            if delete {
                var deleteError: Error?
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
                    do { try DatabaseManager.shared.updateClipping(item, pinned: pinned, delete: delete) }
                    catch { deleteError = error }
                }
                if let deleteError { throw deleteError }
            } else {
                try DatabaseManager.shared.updateClipping(item, pinned: pinned, delete: delete)
            }
        } catch {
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
