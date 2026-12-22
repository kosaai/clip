//
//  UIColor+Clip.swift
//  Clip
//
//  Created by Riley Testut on 7/29/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit

/// Central semantic palette for Clip (magenta + clean neutrals).
/// Direction from the installed ui-ux-pro-max skill: flat design,
/// spacious low-density cards, one strong accent, 44pt touch targets,
/// 150-200ms transitions and staggered list entrance. The accent is
/// magenta to match the first-launch onboarding and the reference
/// cards; no green or orange anywhere in the app or keyboard.
/// Dynamic colors resolve for light, dark and system appearance.
/// Text-bearing variants keep at least 4.5:1 contrast in both modes:
/// #C4006B on white is 5.9:1, #FF4DA6 on the dark card is 5.9:1,
/// and white on #C4006B filled buttons is 5.9:1.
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

    /// Brand magenta #E6007E (brighter in dark mode for contrast).
    static let clipPrimary = clipDynamic(light: clipHex(0xE6007E), dark: clipHex(0xFF4DA6))
    /// Magenta for text, tints and filled buttons (≥ 4.5:1 both modes).
    static let clipPrimaryStrong = clipDynamic(light: clipHex(0xC4006B), dark: clipHex(0xFF4DA6))
    /// Filled primary actions always use the deep magenta so white
    /// text stays ≥ 4.5:1 in light and dark mode alike.
    static let clipFilled = clipHex(0xC4006B)
    /// Accent is the same magenta family: one accent only.
    static let clipAccent = clipPrimary
    static let clipAccentStrong = clipFilled
    /// Calm page background: light gray in light mode, near-black in dark.
    static let clipBackground = clipDynamic(light: clipHex(0xF4F4F6), dark: clipHex(0x101012))
    /// Card surface: white in light mode, raised charcoal in dark mode.
    static let clipCard = clipDynamic(light: .white, dark: clipHex(0x1C1C1F))
    /// Soft tinted surface for secondary buttons and fields.
    static let clipMutedSurface = clipDynamic(light: clipHex(0xFCE7F1), dark: clipHex(0x2A2A2E))
    /// Card/field border, visible in both modes.
    static let clipCardBorder = clipDynamic(light: clipHex(0xE7E7EC), dark: UIColor(white: 1, alpha: 0.10))
    /// Primary text.
    static let clipInk = clipDynamic(light: clipHex(0x17171A), dark: clipHex(0xF5F5F7))
    /// Secondary text (≥ 4.5:1 on card and background).
    static let clipMutedText = clipDynamic(light: clipHex(0x52525B), dark: clipHex(0xA1A1AA))
    /// Destructive text/icon.
    static let clipDestructive = clipDynamic(light: clipHex(0xB91C1C), dark: clipHex(0xFCA5A5))

    /// Legacy names kept for existing call sites; now the magenta.
    static let clipPink = clipPrimaryStrong
    static let clipLightPink = clipMutedSurface
}
