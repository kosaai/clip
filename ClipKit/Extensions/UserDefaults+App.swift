//
//  UserDefaults+App.swift
//  Clip
//
//  Created by Riley Testut on 6/14/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import Foundation

import Roxas

@objc public enum HistoryLimit: Int, CaseIterable
{
    case _10 = 10
    case _25 = 25
    case _50 = 50
    case _100 = 100
}

public enum ClipKeyboardSize: String, CaseIterable, Identifiable
{
    case normal, medium, large
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .normal: return "عادي"
        case .medium: return "متوسط"
        case .large: return "كبير"
        }
    }
}

public enum ClipKeyboardAppearance: String, CaseIterable, Identifiable
{
    case system, light, dark
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .system: return "حسب النظام"
        case .light: return "فاتح"
        case .dark: return "داكن"
        }
    }
}

public extension UserDefaults
{
    static let shared: UserDefaults = {
        guard let appGroup = Bundle.main.accessibleAppGroup else { return .standard }
        return UserDefaults(suiteName: appGroup) ?? .standard
    }()
    
    var clipSwitchKeyboardAfterPaste: Bool {
        get { object(forKey: "clipSwitchKeyboardAfterPaste") as? Bool ?? true }
        set { set(newValue, forKey: "clipSwitchKeyboardAfterPaste") }
    }

    var clipKeyboardSize: ClipKeyboardSize {
        get { ClipKeyboardSize(rawValue: string(forKey: "clipKeyboardSize") ?? "") ?? .normal }
        set { set(newValue.rawValue, forKey: "clipKeyboardSize") }
    }

    var clipKeyboardAppearance: ClipKeyboardAppearance {
        get { ClipKeyboardAppearance(rawValue: string(forKey: "clipKeyboardAppearance") ?? "") ?? .light }
        set { set(newValue.rawValue, forKey: "clipKeyboardAppearance") }
    }

    @NSManaged var historyLimit: HistoryLimit
    @NSManaged var maximumClippingSize: Int
    @NSManaged var showLocationIcon: Bool
}

public extension UserDefaults
{
    func registerAppDefaults()
    {
        self.register(defaults: [
            "clipSwitchKeyboardAfterPaste": true,
            "clipKeyboardSize": ClipKeyboardSize.normal.rawValue,
            "clipKeyboardAppearance": ClipKeyboardAppearance.light.rawValue,
            #keyPath(UserDefaults.historyLimit): HistoryLimit._25.rawValue,
            #keyPath(UserDefaults.maximumClippingSize): 10 * .bytesPerMegabyte,
            #keyPath(UserDefaults.showLocationIcon): true
        ])
    }
}
