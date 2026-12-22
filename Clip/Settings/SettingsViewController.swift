//
//  SettingsViewController.swift
//  Clip
//
//  Created by Riley Testut on 6/14/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import SwiftUI
import CoreData

import ClipKit

extension SettingsViewController
{
    private enum Section: CaseIterable
    {
        case historyLimit
        case location
    }
    
    static let settingsDidChangeNotification: Notification.Name = Notification.Name("SettingsDidChangeNotification")
}

class SettingsViewController: UITableViewController
{
    @IBOutlet private var showLocationIconSwitch: UISwitch!
    
    override func viewDidLoad()
    {
        super.viewDidLoad()
        
        self.showLocationIconSwitch.isOn = UserDefaults.shared.showLocationIcon
        self.showLocationIconSwitch.onTintColor = .clipPrimaryStrong
        self.tableView.tintColor = .clipPrimaryStrong
        self.tableView.backgroundColor = .clipBackground
    }

}

private extension SettingsViewController
{
    @IBAction func toggleShowLocationIcon(_ sender: UISwitch)
    {
        UserDefaults.shared.showLocationIcon = sender.isOn
        
        NotificationCenter.default.post(name: SettingsViewController.settingsDidChangeNotification, object: nil)
    }
}

extension SettingsViewController
{
    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell
    {
        let cell = super.tableView(tableView, cellForRowAt: indexPath)
        
        switch Section.allCases[indexPath.section]
        {
        case .historyLimit:
            let limit = HistoryLimit.allCases[indexPath.row]
            cell.accessoryType = (limit == UserDefaults.shared.historyLimit) ? .checkmark : .none
            
        case .location: break
        }
        
        return cell
    }
    
    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath)
    {
        guard Section.allCases[indexPath.section] == .historyLimit else { return }
        
        let historyLimit = HistoryLimit.allCases[indexPath.row]
        UserDefaults.shared.historyLimit = historyLimit
        
        tableView.reloadData()
        
        tableView.deselectRow(at: indexPath, animated: true)
        NotificationCenter.default.post(name: SettingsViewController.settingsDidChangeNotification, object: nil)
    }
}


// The active settings screen is a full-screen native SwiftUI page.
// The old storyboard controller remains available to decode older storyboards.
extension SettingsViewController
{
    @MainActor static func makePage() -> UIViewController
    {
        let controller = UIHostingController(rootView: SettingsPage()
            .environment(\.managedObjectContext, DatabaseManager.shared.persistentContainer.viewContext)
            .environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "ar")))
        controller.modalPresentationStyle = .fullScreen
        controller.isModalInPresentation = true
        controller.overrideUserInterfaceStyle = .unspecified
        return controller
    }
}

private struct SettingsPage: View
{
    @Environment(\.dismiss) private var dismiss
    @AppStorage("clipSwitchKeyboardAfterPaste", store: UserDefaults.shared) private var switchKeyboardAfterPaste = true
    @AppStorage("clipKeyboardSize", store: UserDefaults.shared) private var keyboardSize: ClipKeyboardSize = .normal
    @AppStorage("clipKeyboardAppearance", store: UserDefaults.shared) private var keyboardAppearance: ClipKeyboardAppearance = .light
    @AppStorage("historyLimit", store: UserDefaults.shared) private var historyLimit: Int = 25
    @AppStorage("showLocationIcon", store: UserDefaults.shared) private var showLocationIcon = true
    @AppStorage("clipSaveImages", store: UserDefaults.shared) private var saveImages = true
    @State private var showShortcut = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("حجم لوحة المفاتيح", selection: $keyboardSize) {
                        ForEach(ClipKeyboardSize.allCases) { size in
                            Text(size.title).tag(size)
                        }
                    }
                    .pickerStyle(.menu)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("المظهر")
                        Picker("المظهر", selection: $keyboardAppearance) {
                            ForEach(ClipKeyboardAppearance.allCases) { appearance in
                                Text(appearance.title).tag(appearance)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityLabel("المظهر")
                    }

                    Picker("بعد لصق النص", selection: $switchKeyboardAfterPaste) {
                        Text("الانتقال إلى اللوحة التالية").tag(true)
                        Text("البقاء في الحافظة").tag(false)
                    }
                    .pickerStyle(.menu)
                } header: {
                    Text("لوحة المفاتيح")
                } footer: {
                    Text("العادي قريب من حجم لوحة مفاتيح الآيفون، والمتوسط يعرض مساحة إضافية، والكبير يشغل نحو نصف الشاشة. تُطبّق التغييرات عند فتح اللوحة مجددًا.")
                }

                Section {
                    Picker("الاحتفاظ بآخر", selection: $historyLimit) {
                        ForEach(HistoryLimit.allCases, id: \.rawValue) { limit in
                            Text("\(limit.rawValue.formatted(.number.locale(Locale(identifier: "ar")))) عنصر").tag(limit.rawValue)
                        }
                    }
                    .pickerStyle(.menu)
                    Toggle("حفظ الصور المنسوخة", isOn: $saveImages)
                    Toggle("إظهار رموز الموقع", isOn: $showLocationIcon)
                    NavigationLink {
                        PinnedClippingsPage()
                    } label: {
                        Label("العناصر المثبّتة", systemImage: "pin")
                    }
                } header: {
                    Text("الحافظة")
                } footer: {
                    Text("العناصر المثبّتة لا تُحتسب ضمن الحد المحدد للمقاطع الأخيرة. إيقاف حفظ الصور يمنع حفظ الصور الجديدة دون حذف الصور السابقة.")
                }

                if ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
                    Section("الحفظ التلقائي") {
                        Button {
                            showShortcut = true
                        } label: {
                            Label("إضافة اختصار", systemImage: "plus.circle")
                        }
                    }
                }
            }
            .navigationTitle("الإعدادات")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("تم") { dismiss() }
                }
            }
            .tint(Color(uiColor: .clipPrimaryStrong))
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .clipBackground))
            .onChange(of: keyboardAppearance) { _, appearance in
                let style: UIUserInterfaceStyle = appearance == .system ? .unspecified : (appearance == .dark ? .dark : .light)
                for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                    for window in scene.windows { window.overrideUserInterfaceStyle = style }
                }
            }
            .onChange(of: historyLimit) { _, _ in notifyHistorySettingsChanged() }
            .onChange(of: showLocationIcon) { _, _ in notifyHistorySettingsChanged() }
            .sheet(isPresented: $showShortcut) {
                AutomaticSavingSetupView()
            }
        }
        .preferredColorScheme(keyboardAppearance == .system ? nil : (keyboardAppearance == .dark ? .dark : .light))
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar"))
    }

    private func notifyHistorySettingsChanged() {
        NotificationCenter.default.post(name: SettingsViewController.settingsDidChangeNotification, object: nil)
    }
}

private struct PinnedClippingsPage: View
{
    @FetchRequest(sortDescriptors: [NSSortDescriptor(keyPath: \PasteboardItem.date, ascending: false)],
                  predicate: NSPredicate(format: "isPinned == YES AND isMarkedForDeletion == NO"))
    private var items: FetchedResults<PasteboardItem>
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView("لا توجد عناصر مثبّتة", systemImage: "pin.slash",
                                       description: Text("اضغط مطولًا على أي مقطع لتثبيته."))
            } else {
                List(items, id: \.objectID) { item in
                    VStack(alignment: .leading, spacing: 10) {
                        ClippingCell(pasteboardItem: item)
                        Button {
                            unpin(item)
                        } label: {
                            Label("إلغاء التثبيت", systemImage: "pin.slash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
                .background(Color(uiColor: .clipBackground))
            }
        }
        .navigationTitle("العناصر المثبّتة")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { DatabaseManager.shared.refresh() }
        .alert("تعذّر تعديل المقطع", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("حسنًا", role: .cancel) { errorMessage = nil }
        } message: { Text(errorMessage ?? "") }
    }

    @MainActor private func unpin(_ item: PasteboardItem) {
        do { try DatabaseManager.shared.updateClipping(item, pinned: false) }
        catch { errorMessage = error.localizedDescription }
    }
}
