//
//  UIColor+Clip.swift
//  Clip
//
//  Created by Riley Testut on 7/29/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit

public extension UIColor
{
    static let clipPink = UIColor { traits in
        traits.userInterfaceStyle == .dark ? .white : UIColor(white: 0.12, alpha: 1)
    }
    static let clipLightPink = UIColor(named: "LightPink", in: Bundle(for: DatabaseManager.self), compatibleWith: nil)!
}
