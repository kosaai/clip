//
//  LocationManager.swift
//  Clip
//
//  Created by Riley Testut on 11/6/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import CoreLocation
import Combine
import UIKit

extension LocationManager
{
    typealias Status = Result<Void, Swift.Error>
    
    enum Error: LocalizedError, RecoverableError
    {
        case requiresAlwaysAuthorization
        
        var failureReason: String? {
            switch self
            {
            case .requiresAlwaysAuthorization: return NSLocalizedString("يتطلّب \u{2066}Keep\u{2069} السماح بالوصول إلى الموقع دائمًا.", comment: "")
            }
        }
        
        var recoverySuggestion: String? {
            switch self
            {
            case .requiresAlwaysAuthorization: return NSLocalizedString("اسمح ل\u{2066}Keep\u{2069} بالوصول إلى الموقع «دائمًا» في الإعدادات حتى يتمكّن من العمل في الخلفية.", comment: "")
            }
        }
        
        var recoveryOptions: [String] {
            switch self
            {
            case .requiresAlwaysAuthorization: return [NSLocalizedString("فتح الإعدادات", comment: "")]
            }
        }
        
        func attemptRecovery(optionIndex recoveryOptionIndex: Int) -> Bool
        {
            return false
        }
        
        func attemptRecovery(optionIndex recoveryOptionIndex: Int, resultHandler handler: @escaping (Bool) -> Void)
        {
            switch self
            {
            case .requiresAlwaysAuthorization:
                let openURL = URL(string: UIApplication.openSettingsURLString)!
                UIApplication.shared.open(openURL, options: [:], completionHandler: handler)
            }
        }
    }
}

class LocationManager: NSObject, ObservableObject
{
    @PublishedPipeline({ removeDuplicatesPipeline($0) })
    var status: Status? = nil
    
    var location: CLLocation? {
        return self.locationManager.location
    }

    var isAuthorizedAlways: Bool {
        return self.locationManager.authorizationStatus == .authorizedAlways
    }

    private let locationManager: CLLocationManager
    
    override init()
    {
        self.locationManager = CLLocationManager()
        // Continuous updates keep the app alive in the background so
        // pasteboard changes are noticed. A maximum distance filter with
        // reduced accuracy meant almost no updates while stationary, so
        // iOS suspended the app and copies were missed.
        self.locationManager.distanceFilter = kCLDistanceFilterNone
        self.locationManager.pausesLocationUpdatesAutomatically = false
        self.locationManager.allowsBackgroundLocationUpdates = true
        self.locationManager.activityType = .other

        self.locationManager.desiredAccuracy = kCLLocationAccuracyBest
        
        super.init()
        
        self.locationManager.delegate = self
    }
    
    func start()
    {
        switch self.locationManager.authorizationStatus
        {
        case .authorizedAlways:
            // Idempotent, and restarts updates iOS may have stopped
            // while the app was suspended. Returning early on a previous
            // success used to leave the app without keep-alive updates.
            if self.locationManager.accuracyAuthorization == .reducedAccuracy {
                // Reduced accuracy delivers updates so rarely that iOS
                // suspends the app between them and copy notifications
                // arrive minutes late.
                self.locationManager.requestTemporaryFullAccuracyAuthorization(withPurposeKey: "ClipboardMonitoring")
            }
            self.locationManager.startUpdatingLocation()
        case .notDetermined, .authorizedWhenInUse:
            switch self.status
            {
            case .success: return
            case .failure, nil: break
            }
            self.locationManager.requestAlwaysAuthorization()
        case .denied, .restricted:
            self.status = .failure(Error.requiresAlwaysAuthorization)
        @unknown default:
            self.status = .failure(Error.requiresAlwaysAuthorization)
        }
    }

    func stop()
    {
        self.locationManager.stopUpdatingLocation()
        self.status = nil
    }
}

private extension LocationManager
{
    static func removeDuplicatesPipeline<T: Publisher>(_ publisher: T) -> AnyPublisher<Status?, Never>
    where T.Output == Status?, T.Failure == Never
    {
        return publisher
            .removeDuplicates { (a, b) in
                switch (a, b)
                {
                case (nil, nil), (.success(()), .success(())): return true
                case (.failure(let errorA as NSError), .failure(let errorB as NSError)): return errorA.domain == errorB.domain && errorA.code == errorB.code
                case (nil, _), (.success, _), (.failure, _): return false
                }
            }
            .eraseToAnyPublisher()
    }
}

extension LocationManager: CLLocationManagerDelegate
{
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager)
    {
        switch manager.authorizationStatus
        {
        case .notDetermined: break
        case .restricted, .denied, .authorizedWhenInUse: self.status = .failure(Error.requiresAlwaysAuthorization)
        case .authorizedAlways: self.start()
        @unknown default: break
        }
    }
    
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation])
    {
        self.status = .success(())
        // Each background location wake-up is a chance to notice a copy
        // even if no pasteboard notification was delivered.
        ApplicationMonitor.shared.pasteboardMonitor.pollForChanges()
    }
    
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Swift.Error)
    {
        if let error = error as? CLError
        {
            guard error.code != .denied else {
                self.status = .failure(Error.requiresAlwaysAuthorization)
                return
            }
        }
        
        self.status = .failure(error)
    }
}
