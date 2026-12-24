//
//  SceneDelegate.swift
//  Clip
//
//  Created by Riley Testut on 10/30/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import UIKit
import SwiftUI
import AppIntents
import CoreLocation
import MapKit
import UserNotifications
import ClipKit

import Roxas

enum ClipOnboarding
{
    private static let completedKey = "didShowClipOnboardingV1"

    static var isCompleted: Bool {
        UserDefaults.standard.bool(forKey: completedKey)
    }

    static func markCompleted() {
        UserDefaults.standard.set(true, forKey: completedKey)
    }
}

class SceneDelegate: UIResponder, UIWindowSceneDelegate
{
    var window: UIWindow?
    private var isPresentingOnboarding = false

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions)
    {
        // Use this method to optionally configure and attach the UIWindow `window` to the provided UIWindowScene `scene`.
        // If using a storyboard, the `window` property will automatically be initialized and attached to the scene.
        // This delegate does not imply the connecting scene or session are new (see `application:configurationForConnectingSceneSession` instead).
        guard let _ = (scene as? UIWindowScene) else { return }
        self.window?.tintColor = .clipPrimaryStrong
        self.applyAppearance()
        
        if let context = connectionOptions.urlContexts.first
        {
            self.open(context)
        }
    }

    private func applyAppearance() {
        let appearance = UserDefaults.shared.clipKeyboardAppearance
        self.window?.overrideUserInterfaceStyle = appearance == .system ? .unspecified : (appearance == .dark ? .dark : .light)
    }

    func sceneWillEnterForeground(_ scene: UIScene)
    {
        // Called as the scene transitions from the background to the foreground.
        // Use this method to undo the changes made on entering the background.

        self.applyAppearance()
        ApplicationMonitor.shared.willEnterForeground()
        ApplicationMonitor.shared.resumeMonitoring()

        DatabaseManager.shared.refresh()
        self.captureCurrentClipboard()
    }

    /// Saves whatever is on the clipboard now if it changed since the last
    /// capture. This is the reliable catch-up path on every iOS version:
    /// background capture depends on iOS keeping the app alive and on the
    /// Shortcuts automation, so anything missed is saved on return instead
    /// of being lost.
    private func captureCurrentClipboard()
    {
        let location = ApplicationMonitor.shared.locationManager.location
        DatabaseManager.shared.captureCurrentPasteboard(location: location, isBackgroundAttempt: false) { _ in }
    }

    func sceneDidBecomeActive(_ scene: UIScene)
    {
        ApplicationMonitor.shared.resumeMonitoring()
        self.captureCurrentClipboard()

        // First-launch onboarding is shown only in a visible app scene,
        // never by a background intent, and only until it is completed
        // or dismissed once.
        guard !ClipOnboarding.isCompleted, !self.isPresentingOnboarding,
              let root = self.window?.rootViewController,
              root.viewIfLoaded?.window != nil,
              root.presentedViewController == nil else { return }

        self.isPresentingOnboarding = true
        let controller = ClipOnboardingViewController()
        controller.modalPresentationStyle = .fullScreen
        controller.onFinish = { [weak self] in
            self?.isPresentingOnboarding = false
        }
        root.present(controller, animated: true)
    }

    func sceneDidEnterBackground(_ scene: UIScene)
    {
        // Called as the scene transitions from the foreground to the background.
        // Use this method to save data, release shared resources, and store enough scene-specific state information
        // to restore the scene back to its current state.
        
        #if targetEnvironment(simulator)
        // Audio extension hack to access pasteboard doesn't work in simulator, so for testing just start background task.
        RSTBeginBackgroundTask("com.rileytestut.Clip.simulatorBackgroundTask")
        #endif

        ApplicationMonitor.shared.didEnterBackground()
        DatabaseManager.shared.purge()
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>)
    {
        guard let context = URLContexts.first else { return }
        self.open(context)
    }
}

private extension SceneDelegate
{
    func open(_ context: UIOpenURLContext)
    {
        guard context.url.scheme?.lowercased() == "clip" && context.url.host?.lowercased() == "settings" else { return }
        
        let openURL = URL(string: UIApplication.openSettingsURLString)!
        UIApplication.shared.open(openURL, options: [:], completionHandler: nil)
    }
}



// MARK: - First-launch onboarding (English, shown once)

private extension UIColor
{
    static func onboardingHex(_ hex: UInt32, alpha: CGFloat = 1) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }

    static let onboardingMagenta = UIColor.onboardingHex(0xD6006D)
    static let onboardingInk = UIColor.onboardingHex(0x111111)
    static let onboardingGray = UIColor.onboardingHex(0x5F6672)
}

private final class OnboardingGradientView: UIView
{
    private let gradientLayer = CAGradientLayer()

    init(colors: [UIColor], startPoint: CGPoint = CGPoint(x: 0, y: 0), endPoint: CGPoint = CGPoint(x: 1, y: 1))
    {
        super.init(frame: .zero)
        self.gradientLayer.colors = colors.map(\.cgColor)
        self.gradientLayer.startPoint = startPoint
        self.gradientLayer.endPoint = endPoint
        self.layer.addSublayer(self.gradientLayer)
        self.isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews()
    {
        super.layoutSubviews()
        self.gradientLayer.frame = self.bounds
        self.gradientLayer.cornerRadius = self.layer.cornerRadius
    }
}

private enum ClipOnboardingStep: Int, CaseIterable
{
    case notifications
    case location
    case shortcut

    var title: String {
        switch self {
        case .notifications: return "السماح بالإشعارات"
        case .location: return "السماح بالوصول إلى الموقع"
        case .shortcut: return "إضافة \u{2066}Shortcut\u{2069}"
        }
    }

    var subtitle: String {
        switch self {
        case .notifications:
            return "يستخدم \u{2066}Keep\u{2069} الإشعارات لحفظ ما تنسخه في الخلفية. يمكنك كتمها لاحقًا من الإعدادات."
        case .location:
            return "يحتاج \u{2066}Keep\u{2069} إلى الموقع ليعمل في الخلفية. اختر «السماح أثناء استخدام التطبيق»، ثم «السماح دائمًا» عند الطلب."
        case .shortcut:
            return "أضف \u{2066}Shortcut\u{2069} الخاص بـ\u{2066}Keep\u{2069} لحفظ الحافظة تلقائيًا دون فتح التطبيق."
        }
    }

    var primaryButtonTitle: String {
        switch self {
        case .notifications: return "السماح بالإشعارات"
        case .location: return "السماح بالموقع"
        case .shortcut: return "إضافة \u{2066}Shortcut\u{2069}"
        }
    }
}

/// Programmatic iPhone illustration matching the reference onboarding art:
/// orange frame, pink/orange/purple gradient screen, Dynamic Island and a
/// glass card. No external image assets are used.
private final class OnboardingPhoneView: UIView
{
    private let screenView = OnboardingGradientView(colors: [
        .onboardingHex(0xFFE2D1), .onboardingHex(0xFFC9DE),
        .onboardingHex(0xF4C8F0), .onboardingHex(0xFFF1E4)
    ])
    private let fadeMask = CAGradientLayer()
    private let cardContainer = UIView()

    override init(frame: CGRect)
    {
        super.init(frame: frame)
        self.semanticContentAttribute = .forceLeftToRight
        self.isAccessibilityElement = false
        self.accessibilityElementsHidden = true

        self.backgroundColor = .black
        self.layer.cornerRadius = 44
        self.layer.cornerCurve = .continuous
        // No drop shadow: with the fade mask it left a grey rectangular
        // artifact around the phone corners.
        // Bottom of the phone dissolves into the white sheet, like the reference.
        self.fadeMask.colors = [
            UIColor.white.cgColor,
            UIColor.white.cgColor,
            UIColor.white.withAlphaComponent(0).cgColor
        ]
        self.fadeMask.locations = [0, 0.80, 1]
        self.fadeMask.startPoint = CGPoint(x: 0.5, y: 0)
        self.fadeMask.endPoint = CGPoint(x: 0.5, y: 1)
        self.layer.mask = self.fadeMask

        self.screenView.layer.cornerRadius = 42
        self.screenView.layer.cornerCurve = .continuous
        self.screenView.clipsToBounds = true
        self.screenView.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(self.screenView)

        let island = UIView()
        island.backgroundColor = .black
        island.layer.cornerRadius = 13
        island.translatesAutoresizingMaskIntoConstraints = false
        self.screenView.addSubview(island)

        self.cardContainer.translatesAutoresizingMaskIntoConstraints = false
        self.screenView.addSubview(self.cardContainer)

        NSLayoutConstraint.activate([
            self.screenView.topAnchor.constraint(equalTo: self.topAnchor, constant: 2.5),
            self.screenView.leadingAnchor.constraint(equalTo: self.leadingAnchor, constant: 2.5),
            self.screenView.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -2.5),
            self.screenView.bottomAnchor.constraint(equalTo: self.bottomAnchor, constant: -2.5),
            island.topAnchor.constraint(equalTo: self.screenView.topAnchor, constant: 14),
            island.centerXAnchor.constraint(equalTo: self.screenView.centerXAnchor),
            island.widthAnchor.constraint(equalToConstant: 76),
            island.heightAnchor.constraint(equalToConstant: 22),
            self.cardContainer.leadingAnchor.constraint(equalTo: self.screenView.leadingAnchor, constant: 14),
            self.cardContainer.trailingAnchor.constraint(equalTo: self.screenView.trailingAnchor, constant: -14),
            self.cardContainer.centerYAnchor.constraint(equalTo: self.screenView.centerYAnchor, constant: 4)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews()
    {
        super.layoutSubviews()
        self.fadeMask.frame = self.bounds
    }

    func configure(step: ClipOnboardingStep)
    {
        self.cardContainer.subviews.forEach { $0.removeFromSuperview() }
        let card: UIView
        switch step {
        case .notifications: card = self.makeNotificationsCard()
        case .location: card = self.makeLocationCard()
        case .shortcut: card = self.makeShortcutCard()
        }
        card.translatesAutoresizingMaskIntoConstraints = false
        self.cardContainer.addSubview(card)
        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: self.cardContainer.topAnchor),
            card.leadingAnchor.constraint(equalTo: self.cardContainer.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: self.cardContainer.trailingAnchor),
            card.bottomAnchor.constraint(equalTo: self.cardContainer.bottomAnchor)
        ])
    }

    private func label(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor = .onboardingInk, alignment: NSTextAlignment = .right) -> UILabel
    {
        let label = UILabel()
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.baseWritingDirection = .rightToLeft
        paragraph.lineHeightMultiple = 1.32
        paragraph.lineBreakMode = .byWordWrapping
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
        label.numberOfLines = 0
        label.lineBreakMode = .byWordWrapping
        label.semanticContentAttribute = .forceRightToLeft
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        label.setContentHuggingPriority(.required, for: .vertical)
        return label
    }

    private func pill(_ text: String) -> UILabel
    {
        let label = self.label(text, size: 13, weight: .semibold, alignment: .center)
        label.numberOfLines = 1
        label.backgroundColor = UIColor.white.withAlphaComponent(0.45)
        label.layer.cornerRadius = 18
        label.layer.cornerCurve = .continuous
        label.clipsToBounds = true
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        label.heightAnchor.constraint(equalToConstant: 34).isActive = true
        return label
    }

    private func glassCard(stack: UIStackView) -> UIView
    {
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialLight))
        blur.layer.cornerRadius = 28
        blur.layer.cornerCurve = .continuous
        blur.clipsToBounds = true
        blur.layer.borderWidth = 1
        blur.layer.borderColor = UIColor.white.withAlphaComponent(0.55).cgColor
        blur.layer.shadowColor = UIColor.black.cgColor
        blur.layer.shadowOpacity = 0.16
        blur.layer.shadowRadius = 18
        blur.layer.shadowOffset = CGSize(width: 0, height: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        blur.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: 14),
            stack.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -14),
            stack.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor, constant: -14)
        ])
        return blur
    }

    /// Pink rounded-square icon like the reference shortcut card.
    private func cardIcon(systemName: String) -> UIView
    {
        let container = UIView()
        container.layer.cornerRadius = 12
        container.layer.cornerCurve = .continuous
        container.clipsToBounds = true
        container.setContentHuggingPriority(.required, for: .horizontal)
        container.setContentCompressionResistancePriority(.required, for: .horizontal)
        container.widthAnchor.constraint(equalToConstant: 46).isActive = true
        container.heightAnchor.constraint(equalToConstant: 46).isActive = true
        let gradient = OnboardingGradientView(colors: [.onboardingHex(0xFF7AC2), .onboardingHex(0xE6007E)])
        gradient.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(gradient)
        let symbol = UIImageView(image: UIImage(systemName: systemName, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)))
        symbol.tintColor = .white
        symbol.contentMode = .center
        symbol.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(symbol)
        NSLayoutConstraint.activate([
            gradient.topAnchor.constraint(equalTo: container.topAnchor),
            gradient.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            gradient.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            gradient.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            symbol.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            symbol.centerYAnchor.constraint(equalTo: container.centerYAnchor)
        ])
        return container
    }

    private func makeNotificationsCard() -> UIView
    {
        let buttons = UIStackView(arrangedSubviews: [self.pill("عدم السماح"), self.pill("السماح")])
        buttons.axis = .horizontal
        buttons.spacing = 10
        buttons.distribution = .fillEqually

        let iconRow = UIStackView(arrangedSubviews: [self.cardIcon(systemName: "bell.fill"), UIView()])
        iconRow.axis = .horizontal
        iconRow.semanticContentAttribute = .forceLeftToRight

        let stack = UIStackView(arrangedSubviews: [
            iconRow,
            self.label("يريد \u{2066}Keep\u{2069} إرسال إشعارات إليك", size: 15, weight: .bold),
            self.label("قد تتضمن الإشعارات تنبيهات وأصواتًا وشارات على الأيقونة. يمكنك ضبطها من الإعدادات.", size: 12, weight: .regular, color: .onboardingHex(0x4A4A52)),
            buttons
        ])
        stack.axis = .vertical
        stack.spacing = 12
        return self.glassCard(stack: stack)
    }

    private func makeLocationCard() -> UIView
    {
        let map = OnboardingMapView()
        map.heightAnchor.constraint(equalToConstant: 88).isActive = true

        let stack = UIStackView(arrangedSubviews: [
            self.label("السماح لـ\u{2066}Keep\u{2069} باستخدام موقعك؟", size: 14.5, weight: .bold, alignment: .center),
            map,
            self.pill("السماح مرة واحدة"),
            self.pill("السماح أثناء الاستخدام"),
            self.pill("عدم السماح")
        ])
        stack.axis = .vertical
        stack.spacing = 7
        return self.glassCard(stack: stack)
    }

    private func makeShortcutCard() -> UIView
    {
        let card = UIView()
        card.layer.cornerRadius = 30
        card.layer.cornerCurve = .continuous
        card.clipsToBounds = true
        card.layer.shadowColor = UIColor.onboardingHex(0xFF2E63).cgColor
        card.layer.shadowOpacity = 0.35
        card.layer.shadowRadius = 20
        card.layer.shadowOffset = CGSize(width: 0, height: 10)

        let gradient = OnboardingGradientView(colors: [.onboardingHex(0xFF8A8A), .onboardingHex(0xFF5A76)])
        gradient.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(gradient)

        let icon = self.cardIcon(systemName: "clipboard.fill")

        let ellipsis = UILabel()
        ellipsis.text = "•••"
        ellipsis.font = .systemFont(ofSize: 15, weight: .bold)
        ellipsis.textColor = .white
        ellipsis.textAlignment = .center
        ellipsis.backgroundColor = UIColor.white.withAlphaComponent(0.25)
        ellipsis.layer.cornerRadius = 21
        ellipsis.clipsToBounds = true
        ellipsis.setContentHuggingPriority(.required, for: .horizontal)
        ellipsis.setContentCompressionResistancePriority(.required, for: .horizontal)
        ellipsis.widthAnchor.constraint(equalToConstant: 42).isActive = true
        ellipsis.heightAnchor.constraint(equalToConstant: 42).isActive = true

        let topRow = UIStackView(arrangedSubviews: [icon, UIView(), ellipsis])
        topRow.axis = .horizontal
        topRow.alignment = .center
        topRow.semanticContentAttribute = .forceLeftToRight

        let title = UILabel()
        title.text = "استخدم \u{2066}Keep\u{2069}"
        title.font = .systemFont(ofSize: 24, weight: .bold)
        title.textColor = .white
        title.textAlignment = .right
        title.semanticContentAttribute = .forceRightToLeft
        let stack = UIStackView(arrangedSubviews: [topRow, title])
        stack.axis = .vertical
        stack.spacing = 18
        stack.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(stack)

        NSLayoutConstraint.activate([
            gradient.topAnchor.constraint(equalTo: card.topAnchor),
            gradient.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            gradient.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            gradient.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 20),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -20),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -22)
        ])
        return card
    }
}

/// Real Apple map (MapKit) for the location card, not a drawing.
/// Interaction is off so it reads as part of the permission card; when
/// location is already authorised it centres on the user, otherwise on
/// a neutral city view. The Apple Maps attribution stays visible.
private final class OnboardingMapView: UIView
{
    override init(frame: CGRect)
    {
        super.init(frame: frame)
        self.layer.cornerRadius = 16
        self.layer.cornerCurve = .continuous
        self.clipsToBounds = true

        let mapView = MKMapView()
        mapView.mapType = .standard
        mapView.isUserInteractionEnabled = false
        mapView.showsCompass = false
        mapView.showsScale = false
        mapView.pointOfInterestFilter = .excludingAll
        mapView.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(mapView)

        let status = CLLocationManager().authorizationStatus
        if (status == .authorizedWhenInUse || status == .authorizedAlways),
           let location = ApplicationMonitor.shared.locationManager.location {
            mapView.showsUserLocation = true
            mapView.setRegion(MKCoordinateRegion(center: location.coordinate,
                                                 latitudinalMeters: 900,
                                                 longitudinalMeters: 900), animated: false)
        } else {
            let center = CLLocationCoordinate2D(latitude: 52.5200, longitude: 13.4050)
            mapView.setRegion(MKCoordinateRegion(center: center,
                                                 latitudinalMeters: 1400,
                                                 longitudinalMeters: 1400), animated: false)
            let pin = MKPointAnnotation()
            pin.coordinate = center
            mapView.addAnnotation(pin)
        }

        let precise = UILabel()
        precise.text = "  الموقع الدقيق: مفعّل  "
        precise.font = .systemFont(ofSize: 11, weight: .semibold)
        precise.textColor = .systemBlue
        precise.backgroundColor = UIColor.white.withAlphaComponent(0.92)
        precise.layer.cornerRadius = 9
        precise.clipsToBounds = true
        precise.semanticContentAttribute = .forceRightToLeft
        precise.translatesAutoresizingMaskIntoConstraints = false
        self.addSubview(precise)

        NSLayoutConstraint.activate([
            mapView.topAnchor.constraint(equalTo: self.topAnchor),
            mapView.leadingAnchor.constraint(equalTo: self.leadingAnchor),
            mapView.trailingAnchor.constraint(equalTo: self.trailingAnchor),
            mapView.bottomAnchor.constraint(equalTo: self.bottomAnchor),
            precise.topAnchor.constraint(equalTo: self.topAnchor, constant: 8),
            precise.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -8)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

final class ClipOnboardingViewController: UIViewController, CLLocationManagerDelegate
{
    var onFinish: (() -> Void)?

    private var step: ClipOnboardingStep = .notifications
    private var isWorking = false
    private var awaitingWhenInUse = false
    private let locationManager = CLLocationManager()

    private let phoneView = OnboardingPhoneView()
    private let badgeLabel = UILabel()
    private let badgeRow = UIStackView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let primaryButton = UIButton(type: .system)
    private let secondaryButton = UIButton(type: .system)
    private let contentStack = UIStackView()

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad()
    {
        super.viewDidLoad()
        self.overrideUserInterfaceStyle = .light
        self.view.semanticContentAttribute = .forceLeftToRight
        self.locationManager.delegate = self
        self.buildLayout()
        self.render(step: .notifications, animated: false)
    }

    private func buildLayout()
    {
        let backdrop = OnboardingGradientView(
            colors: [.onboardingHex(0xD93A3A), .onboardingHex(0xE6007E)],
            startPoint: CGPoint(x: 0.5, y: 0), endPoint: CGPoint(x: 0.5, y: 1)
        )
        backdrop.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(backdrop)

        let sheet = UIView()
        sheet.backgroundColor = .white
        sheet.layer.cornerRadius = 36
        sheet.layer.cornerCurve = .continuous
        sheet.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        sheet.semanticContentAttribute = .forceLeftToRight
        sheet.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(sheet)

        let closeButton = UIButton(type: .system)
        closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)), for: .normal)
        closeButton.tintColor = .onboardingInk
        closeButton.backgroundColor = .white
        closeButton.layer.cornerRadius = 24
        closeButton.layer.borderWidth = 1
        closeButton.layer.borderColor = UIColor.onboardingHex(0xE3E5EA).cgColor
        closeButton.accessibilityLabel = "إغلاق"
        closeButton.addTarget(self, action: #selector(self.finish), for: .touchUpInside)
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        sheet.addSubview(closeButton)

        self.badgeLabel.text = "جديد في \u{2066}iOS 27\u{2069}"
        self.badgeLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        self.badgeLabel.textColor = .onboardingHex(0xE63B3B)
        self.badgeLabel.textAlignment = .center
        self.badgeLabel.semanticContentAttribute = .forceRightToLeft
        self.badgeLabel.backgroundColor = UIColor.onboardingHex(0xFF2E63).withAlphaComponent(0.10)
        self.badgeLabel.layer.cornerRadius = 17
        self.badgeLabel.layer.borderWidth = 1
        self.badgeLabel.layer.borderColor = UIColor.onboardingHex(0xFF2E63).withAlphaComponent(0.25).cgColor
        self.badgeLabel.clipsToBounds = true
        self.badgeLabel.heightAnchor.constraint(equalToConstant: 34).isActive = true
        self.badgeLabel.widthAnchor.constraint(equalToConstant: 150).isActive = true

        self.titleLabel.font = .systemFont(ofSize: 27, weight: .bold)
        self.titleLabel.textColor = .onboardingInk
        self.titleLabel.textAlignment = .center
        self.titleLabel.semanticContentAttribute = .forceRightToLeft
        self.titleLabel.numberOfLines = 0
        self.titleLabel.adjustsFontForContentSizeCategory = true

        self.subtitleLabel.font = .systemFont(ofSize: 16, weight: .regular)
        self.subtitleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        self.titleLabel.setContentCompressionResistancePriority(.required, for: .vertical)
        self.subtitleLabel.textColor = .onboardingGray
        self.subtitleLabel.textAlignment = .center
        self.subtitleLabel.semanticContentAttribute = .forceRightToLeft
        self.subtitleLabel.numberOfLines = 0
        self.subtitleLabel.adjustsFontForContentSizeCategory = true

        self.badgeRow.addArrangedSubview(UIView())
        self.badgeRow.addArrangedSubview(self.badgeLabel)
        self.badgeRow.addArrangedSubview(UIView())
        self.badgeRow.axis = .horizontal

        self.contentStack.axis = .vertical
        self.contentStack.alignment = .fill
        self.contentStack.spacing = 10
        self.contentStack.semanticContentAttribute = .forceLeftToRight
        let phoneContainer = UIView()
        self.phoneView.translatesAutoresizingMaskIntoConstraints = false
        phoneContainer.addSubview(self.phoneView)
        NSLayoutConstraint.activate([
            self.phoneView.topAnchor.constraint(equalTo: phoneContainer.topAnchor),
            self.phoneView.bottomAnchor.constraint(equalTo: phoneContainer.bottomAnchor),
            self.phoneView.centerXAnchor.constraint(equalTo: phoneContainer.centerXAnchor)
        ])
        [phoneContainer, self.badgeRow, self.titleLabel, self.subtitleLabel].forEach {
            self.contentStack.addArrangedSubview($0)
        }
        self.contentStack.setCustomSpacing(8, after: phoneContainer)
        self.contentStack.setCustomSpacing(10, after: self.badgeRow)
        self.contentStack.translatesAutoresizingMaskIntoConstraints = false

        sheet.addSubview(self.contentStack)

        self.configure(button: self.primaryButton, background: .onboardingMagenta, foreground: .white, border: nil)
        self.primaryButton.addTarget(self, action: #selector(self.primaryTapped), for: .touchUpInside)
        self.configure(button: self.secondaryButton, background: .white, foreground: .onboardingInk, border: .onboardingHex(0xE3E5EA))
        self.secondaryButton.setTitle("ليس الآن", for: .normal)
        self.secondaryButton.addTarget(self, action: #selector(self.finish), for: .touchUpInside)

        let buttons = UIStackView(arrangedSubviews: [self.primaryButton, self.secondaryButton])
        buttons.axis = .vertical
        buttons.spacing = 12
        buttons.semanticContentAttribute = .forceLeftToRight
        buttons.translatesAutoresizingMaskIntoConstraints = false
        sheet.addSubview(buttons)

        // Preferred phone width; on shorter screens the height cap above
        // wins so the title and full subtitle stay on screen.
        let phoneWidth = self.phoneView.widthAnchor.constraint(equalTo: self.contentStack.widthAnchor, multiplier: 0.62)
        phoneWidth.priority = UILayoutPriority(750)
        phoneWidth.isActive = true

        NSLayoutConstraint.activate([
            backdrop.topAnchor.constraint(equalTo: self.view.topAnchor),
            backdrop.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            backdrop.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            backdrop.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),

            sheet.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 22),
            sheet.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            sheet.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            sheet.bottomAnchor.constraint(equalTo: self.view.bottomAnchor),

            closeButton.topAnchor.constraint(equalTo: sheet.topAnchor, constant: 14),
            closeButton.trailingAnchor.constraint(equalTo: sheet.trailingAnchor, constant: -20),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),

            self.contentStack.topAnchor.constraint(equalTo: closeButton.bottomAnchor, constant: 2),
            self.contentStack.leadingAnchor.constraint(equalTo: sheet.leadingAnchor, constant: 26),
            self.contentStack.trailingAnchor.constraint(equalTo: sheet.trailingAnchor, constant: -26),
            self.contentStack.bottomAnchor.constraint(lessThanOrEqualTo: buttons.topAnchor, constant: -12),

            self.phoneView.widthAnchor.constraint(lessThanOrEqualToConstant: 216),
            self.phoneView.heightAnchor.constraint(equalTo: self.phoneView.widthAnchor, multiplier: 1.62),
            self.phoneView.heightAnchor.constraint(lessThanOrEqualTo: self.view.heightAnchor, multiplier: 0.42),

            buttons.leadingAnchor.constraint(equalTo: sheet.leadingAnchor, constant: 24),
            buttons.trailingAnchor.constraint(equalTo: sheet.trailingAnchor, constant: -24),
            buttons.bottomAnchor.constraint(equalTo: sheet.safeAreaLayoutGuide.bottomAnchor, constant: -18),
            self.primaryButton.heightAnchor.constraint(equalToConstant: 58),
            self.secondaryButton.heightAnchor.constraint(equalToConstant: 54)
        ])
    }

    private func configure(button: UIButton, background: UIColor, foreground: UIColor, border: UIColor?)
    {
        var configuration = UIButton.Configuration.filled()
        configuration.baseBackgroundColor = background
        configuration.baseForegroundColor = foreground
        configuration.cornerStyle = .capsule
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = .systemFont(ofSize: 18, weight: .semibold)
            return attributes
        }
        if let border {
            configuration.background.strokeColor = border
            configuration.background.strokeWidth = 1
        }
        button.configuration = configuration
        button.semanticContentAttribute = .forceLeftToRight
    }

    private static func arabicText(_ text: String, size: CGFloat, weight: UIFont.Weight, color: UIColor) -> NSAttributedString
    {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.baseWritingDirection = .rightToLeft
        paragraph.lineHeightMultiple = 1.38
        paragraph.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: weight),
            .foregroundColor: color,
            .paragraphStyle: paragraph
        ])
    }

    private func render(step: ClipOnboardingStep, animated: Bool)
    {
        self.step = step
        let apply = {
            self.phoneView.configure(step: step)
            self.badgeRow.isHidden = step != .shortcut
            self.titleLabel.attributedText = Self.arabicText(step.title, size: 25, weight: .bold, color: .onboardingInk)
            self.subtitleLabel.attributedText = Self.arabicText(step.subtitle, size: 15.5, weight: .regular, color: .onboardingGray)
            self.primaryButton.setTitle(step.primaryButtonTitle, for: .normal)
            self.primaryButton.accessibilityLabel = step.primaryButtonTitle
            self.secondaryButton.isHidden = step != .shortcut
            self.primaryButton.isEnabled = true
            self.isWorking = false
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(with: self.contentStack, duration: 0.28, options: [.transitionCrossDissolve, .allowAnimatedContent], animations: apply)
        } else {
            apply()
        }
    }

    private func advance()
    {
        guard let next = ClipOnboardingStep(rawValue: self.step.rawValue + 1) else {
            self.finish()
            return
        }
        self.render(step: next, animated: true)
    }

    @objc private func primaryTapped()
    {
        guard !self.isWorking else { return }
        self.isWorking = true
        self.primaryButton.isEnabled = false

        switch self.step {
        case .notifications:
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { [weak self] _, _ in
                DispatchQueue.main.async { self?.advance() }
            }
        case .location:
            self.requestLocation()
        case .shortcut:
            self.openShortcut()
        }
    }

    private func requestLocation()
    {
        switch self.locationManager.authorizationStatus {
        case .authorizedAlways:
            ApplicationMonitor.shared.locationManager.start()
            self.advance()
        case .authorizedWhenInUse:
            // Ask for "Always" through the shared location manager, but do
            // not hold the user on this step waiting for that second prompt:
            // it can appear over the next step, and LocationManager starts
            // background updates itself once "Always" is granted.
            ApplicationMonitor.shared.locationManager.start()
            self.advance()
        case .notDetermined:
            self.awaitingWhenInUse = true
            self.locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            self.advance()
        @unknown default:
            self.advance()
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager)
    {
        let status = manager.authorizationStatus
        guard self.awaitingWhenInUse, status != .notDetermined else { return }
        self.awaitingWhenInUse = false
        // First answer received: move on immediately. If only "While Using"
        // was granted, start() requests "Always" without blocking this
        // transition (previously we waited for that second prompt, or a
        // full 8-second fallback when no callback arrived).
        if status == .authorizedWhenInUse || status == .authorizedAlways {
            ApplicationMonitor.shared.locationManager.start()
        }
        self.advance()
    }

    private var shortcutImportURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "ClipAutomationShortcutURL") as? String,
              let url = URL(string: value),
              url.scheme == "https",
              url.host?.lowercased() == "www.icloud.com",
              url.path.hasPrefix("/shortcuts/"),
              url.pathComponents.count == 3 else { return nil }
        return url
    }

    private func openShortcut()
    {
        guard let url = self.shortcutImportURL else {
            let alert = UIAlertController(
                title: "إضافة Shortcut",
                message: "أنشئ أتمتة شخصية في Shortcuts تشغّل Save Clipping عند وصول إشعار Clip، ثم اسمح لها بالتشغيل فورًا.",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "تم", style: .default) { [weak self] _ in self?.finish() })
            self.present(alert, animated: true)
            return
        }
        ClipOnboarding.markCompleted()
        self.dismiss(animated: true) { [weak self] in
            self?.onFinish?()
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    @objc private func finish()
    {
        ClipOnboarding.markCompleted()
        self.dismiss(animated: true) { [weak self] in
            self?.onFinish?()
        }
    }
}


// A separately presented onboarding screen, not a row or footer in Settings.
// A genuine, tested iCloud shortcut may be configured as ClipAutomationShortcutURL
// in the app Info.plist. Without it, show honest manual configuration instructions.
struct AutomaticSavingSetupView: View
{
    @Environment(\.dismiss) private var dismiss
    @State private var showInstructions = false
    @State private var showOpenError = false

    private var importURL: URL? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "ClipAutomationShortcutURL") as? String,
              let url = URL(string: value),
              url.scheme == "https",
              url.host?.lowercased() == "www.icloud.com",
              url.path.hasPrefix("/shortcuts/"),
              url.pathComponents.count == 3 else { return nil }
        return url
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 20, weight: .semibold))
                        .frame(width: 44, height: 44)
                        .background(.thinMaterial, in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("إغلاق")
            }
            .padding(.horizontal, 22)
            .padding(.top, 16)

            ScrollView {
                VStack(spacing: 18) {
                    phonePreview
                        .frame(maxWidth: 310)
                        .frame(height: 300)
                        .accessibilityHidden(true)

                    Text("جديد في آي أو إس ٢٧")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(uiColor: .clipAccentStrong))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(Color(uiColor: .clipAccent).opacity(0.14), in: Capsule())

                    Text("إضافة اختصار")
                        .font(.largeTitle.bold())
                    Text("احفظ محتوى الحافظة تلقائيًا دون فتح \u{2066}Keep\u{2069}.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    if importURL == nil {
                        Text("أعدّ التحكم التلقائي مرة واحدة في تطبيق الاختصارات.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 26)
                .padding(.bottom, 20)
            }

            VStack(spacing: 12) {
                Button {
                    if let url = importURL {
                        UIApplication.shared.open(url, options: [:]) { success in
                            if !success {
                                DispatchQueue.main.async { showOpenError = true }
                            }
                        }
                    } else {
                        showInstructions = true
                    }
                } label: {
                    Text("إضافة اختصار")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .foregroundStyle(.white)
                        .background(Color(uiColor: .clipAccentStrong), in: Capsule())
                }
                .buttonStyle(.plain)

                Button { dismiss() } label: {
                    Text("ليس الآن")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(.thinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
        .background(Color(uiColor: .clipBackground))
        .sheet(isPresented: $showInstructions) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("إنشاء التحكم التلقائي")
                            .font(.title2.bold())
                        Text("١. أنشئ تحكمًا تلقائيًا عند تلقي إشعار من \u{2066}Keep\u{2069}، واضبط فلتر العنوان على عبارة تغيّر الحافظة المتوافقة مع الاختصار الحالي.")
                        Text("٢. أضف إجراء حفظ مقطع، واختر الحافظة في خانة المحتوى، دون إضافة شروط أخرى.")
                        Text("٣. اختر التشغيل فورًا إن ظهر، ثم شغّل الاختصار مرة واحدة واسمح بالوصول المطلوب.")
                        Text("أبقِ إشعارات \u{2066}Keep\u{2069} مفعّلة. يمكنك إيقاف الشعارات والأصوات من الإعدادات.")
                            .foregroundStyle(.secondary)
                        ShortcutsLink()
                            .frame(maxWidth: .infinity)
                    }
                    .padding(24)
                }
                .navigationTitle("إعداد الاختصار")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("تم") { showInstructions = false }
                    }
                }
            }
        }
        .alert("تعذّر فتح الاختصار", isPresented: $showOpenError) {
            Button("الإعداد يدويًا") { showInstructions = true }
            Button("إلغاء", role: .cancel) {}
        } message: {
            Text("يمكنك إعداد الحفظ التلقائي في تطبيق الاختصارات.")
        }
    }

    private var phonePreview: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 38)
                .fill(LinearGradient(colors: [Color.white, Color.gray.opacity(0.18), Color(uiColor: .systemBackground)], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: 38)
                .strokeBorder(Color.primary.opacity(0.8), lineWidth: 5)
            Capsule()
                .fill(Color.black)
                .frame(width: 90, height: 24)
                .padding(.top, 14)
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Image("OnboardingIcon")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    Spacer()
                    Image(systemName: "ellipsis")
                }
                Text("حفظ مقطع")
                    .font(.title3.bold())
            }
            .foregroundStyle(.white)
            .padding(20)
            .background(LinearGradient(colors: [Color(uiColor: .clipPrimaryStrong), Color(uiColor: .clipInk)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 26))
            .padding(.horizontal, 28)
            .padding(.top, 98)
        }
    }
}
