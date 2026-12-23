//
//  ClippingTableViewCell.swift
//  Clip
//
//  Created by Riley Testut on 6/13/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import ClipKit

@objc(ClippingTableViewCell)
class ClippingTableViewCell: UITableViewCell
{
    @IBOutlet var clippingView: UIView!
    
    @IBOutlet var titleLabel: UILabel!
    @IBOutlet var dateLabel: UILabel!
    @IBOutlet var contentLabel: UILabel!
    @IBOutlet var contentImageView: UIImageView!
    @IBOutlet var locationButton: UIButton!
    
    @IBOutlet var bottomConstraint: NSLayoutConstraint!
    
    var onCopy: (() -> Void)?
    var onShare: (() -> Void)?
    var onDelete: (() -> Void)?

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        clippingView?.layer.borderColor = UIColor.clipCardBorder.resolvedColor(with: traitCollection).cgColor
    }

    override func prepareForReuse()
    {
        super.prepareForReuse()
        self.resetContent()
    }

    /// Clears every trace of the previous card, so a reused cell never
    /// shows stale text/image or fires the previous card's actions, and
    /// an interrupted entrance/deletion animation cannot leave it faded
    /// or shifted.
    func resetContent()
    {
        self.onCopy = nil
        self.onShare = nil
        self.onDelete = nil
        self.titleLabel?.text = nil
        self.dateLabel?.text = nil
        self.contentLabel?.text = nil
        self.contentLabel?.isHidden = false
        self.contentImageView?.image = nil
        self.contentImageView?.isHidden = true
        self.locationButton?.isHidden = true
        self.alpha = 1
        self.transform = .identity
    }

    override func awakeFromNib()
    {
        super.awakeFromNib()
        
        self.clippingView.layer.cornerRadius = 22
        self.clippingView.layer.cornerCurve = .continuous
        self.clippingView.layer.masksToBounds = true
        self.clippingView.layer.borderWidth = 1
        self.clippingView.layer.borderColor = UIColor.clipCardBorder.resolvedColor(with: traitCollection).cgColor
        self.clippingView.backgroundColor = .clipCard
        func clearEffects(_ view: UIView) {
            if let effect = view as? UIVisualEffectView { effect.effect = nil; effect.backgroundColor = .clear }
            for child in view.subviews { clearEffects(child) }
        }
        clearEffects(self.clippingView)
        self.clippingView.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 18, bottom: 16, trailing: 18)
        self.titleLabel.textColor = .clipPrimaryStrong
        self.dateLabel.textColor = .clipPrimaryStrong
        self.contentLabel.textColor = .clipInk
        self.contentLabel.font = .preferredFont(forTextStyle: .body)
        self.contentLabel.numberOfLines = 6
        self.locationButton.tintColor = .clipPrimaryStrong
        self.locationButton.accessibilityLabel = "الموقع"
        if let headerEffect = self.titleLabel.superview?.superview?.superview?.superview as? UIVisualEffectView {
            headerEffect.effect = nil
        }
        if let stack = self.clippingView.subviews.first(where: { $0 is UIStackView }) as? UIStackView {
            // Clear action hierarchy: copy is the prominent magenta action,
            // share is a quiet secondary, delete is muted destructive.
            func actionButton(title: String, icon: String, background: UIColor, foreground: UIColor, label: String, handler: @escaping () -> Void) -> UIButton {
                let button = UIButton(type: .system)
                var config = UIButton.Configuration.filled()
                config.title = title
                config.image = UIImage(systemName: icon)
                config.imagePadding = 6
                config.baseBackgroundColor = background
                config.baseForegroundColor = foreground
                config.cornerStyle = .capsule
                config.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 16, bottom: 10, trailing: 16)
                config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
                    var attributes = attributes
                    let base = UIFont.preferredFont(forTextStyle: .subheadline)
                    attributes.font = UIFont(descriptor: base.fontDescriptor.withSymbolicTraits(.traitBold) ?? base.fontDescriptor, size: 0)
                    return attributes
                }
                button.configuration = config
                button.accessibilityLabel = label
                button.addAction(UIAction { _ in handler() }, for: .touchUpInside)
                button.setContentCompressionResistancePriority(.required, for: .vertical)
                button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
                return button
            }

            let copy = actionButton(title: "نسخ", icon: "doc.on.doc", background: .clipFilled, foreground: .white, label: "نسخ المقطع") { [weak self] in self?.onCopy?() }
            let share = actionButton(title: "مشاركة", icon: "square.and.arrow.up", background: .clipMutedSurface, foreground: .clipPrimaryStrong, label: "مشاركة المقطع") { [weak self] in self?.onShare?() }
            let delete = actionButton(title: "حذف", icon: "trash", background: .clipMutedSurface, foreground: .clipDestructive, label: "حذف المقطع") { [weak self] in self?.onDelete?() }

            let actions = UIStackView(arrangedSubviews: [UIView(), delete, share, copy])
            actions.axis = .horizontal
            actions.alignment = .center
            actions.spacing = 8
            actions.setContentCompressionResistancePriority(.required, for: .vertical)
            stack.addArrangedSubview(actions)
            actions.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
        
        self.contentImageView.layer.cornerRadius = 10
        self.contentImageView.layer.masksToBounds = true
    }
}
