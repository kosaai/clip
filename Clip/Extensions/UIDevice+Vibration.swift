//
//  UIDevice+Vibration.swift
//  DeltaCore
//
//  Created by Riley Testut on 11/28/16.
//  Copyright © 2016 Riley Testut. All rights reserved.
//

import UIKit
import AudioToolbox

public extension UIDevice
{
    enum FeedbackSupportLevel: Int
    {
        case unsupported // iPhone 6 or earlier, or non-iPhone (e.g. iPad)
        case basic // iPhone 6s
        case feedbackGenerator // iPhone 7 and later
    }
}

public extension UIDevice
{
    var feedbackSupportLevel: FeedbackSupportLevel
    {
        return self.userInterfaceIdiom == .phone ? .feedbackGenerator : .unsupported
    }
    
    var isVibrationSupported: Bool {
        #if targetEnvironment(simulator)
            // Return false for iOS simulator
            return false
        #else
            // All iPhones support some form of vibration, and potentially future non-iPhone devices will support taptic feedback
            return self.feedbackSupportLevel != .unsupported
        #endif
    }
    
    func vibrate()
    {
        guard self.isVibrationSupported else { return }
        
        switch self.feedbackSupportLevel
        {
        case .unsupported: break
        case .basic, .feedbackGenerator: AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        }
    }
}
