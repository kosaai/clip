//
//  UIColor+Clip.swift
//  Clip
//
//  Created by Riley Testut on 7/29/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit

/// Central semantic palette for Clip (teal + warm orange).
/// Dynamic colors resolve for light, dark and system appearance.
/// Text-bearing variants are darkened/lightened so normal text and
/// white-on-color buttons keep at least 4.5:1 contrast in both modes.
public extension UIColor
{
    private static func clipDynamic(light: UIColor, dark: UIColor) -> UIColor
    {
        UIColor { traits in traits.userInterfaceStyle == .dark ? dark : light }
    }

    private static func clipHex(_ hex: UInt32) -> UIColor
    {
        UIColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
    }

    /// Brand teal #0D9488 (brighter in dark mode for contrast).
    static let clipPrimary = clipDynamic(light: clipHex(0x0D9488), dark: clipHex(0x2DD4BF))
    /// Teal for text, tints and filled buttons (white text ≥ 4.5:1).
    static let clipPrimaryStrong = clipDynamic(light: clipHex(0x0F766E), dark: clipHex(0x0F766E))
    /// Warm orange accent #EA580C.
    static let clipAccent = clipDynamic(light: clipHex(0xEA580C), dark: clipHex(0xFB923C))
    /// Orange for filled primary actions (white text ≥ 4.5:1).
    static let clipAccentStrong = clipDynamic(light: clipHex(0xC2410C), dark: clipHex(0xC2410C))
    /// Comfortable page background.
    static let clipBackground = clipDynamic(light: clipHex(0xF0FDFA), dark: clipHex(0x0B1514))
    /// Card surface.
    static let clipCard = clipDynamic(light: .white, dark: clipHex(0x16211F))
    /// Soft tinted surface for secondary buttons and fields.
    static let clipMutedSurface = clipDynamic(light: clipHex(0xE2F2EE), dark: clipHex(0x1D2B29))
    /// Card/field border, visible in both modes.
    static let clipCardBorder = clipDynamic(light: clipHex(0xBFE8DD), dark: UIColor(white: 1, alpha: 0.14))
    /// Primary text.
    static let clipInk = clipDynamic(light: clipHex(0x134E4A), dark: clipHex(0xECFDF5))
    /// Secondary text (≥ 4.5:1 on card and background).
    static let clipMutedText = clipDynamic(light: clipHex(0x475569), dark: clipHex(0xA7C4BC))
    /// Destructive text/icon.
    static let clipDestructive = clipDynamic(light: clipHex(0xB91C1C), dark: clipHex(0xFCA5A5))

    /// Legacy name kept for existing call sites; now the accessible teal.
    static let clipPink = clipPrimaryStrong
    static let clipLightPink = clipMutedSurface
}
