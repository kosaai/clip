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
    var onDelete: (() -> Void)?

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        clippingView?.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
    }

    override func prepareForReuse()
    {
        super.prepareForReuse()
        self.onCopy = nil
        self.onDelete = nil
    }

    override func awakeFromNib()
    {
        super.awakeFromNib()
        
        self.clippingView.layer.cornerRadius = 24
        self.clippingView.layer.cornerCurve = .continuous
        self.clippingView.layer.masksToBounds = true
        self.clippingView.layer.borderWidth = 1
        self.clippingView.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
        self.clippingView.backgroundColor = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(white: 0.12, alpha: 1) : UIColor(white: 0.97, alpha: 1)
        }
        func clearEffects(_ view: UIView) {
            if let effect = view as? UIVisualEffectView { effect.effect = nil; effect.backgroundColor = .clear }
            for child in view.subviews { clearEffects(child) }
        }
        clearEffects(self.clippingView)
        self.clippingView.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 15, leading: 16, bottom: 15, trailing: 16)
        self.titleLabel.textColor = .clipPink
        self.dateLabel.textColor = .secondaryLabel
        self.contentLabel.textColor = .label
        self.contentLabel.font = .preferredFont(forTextStyle: .body)
        self.contentLabel.numberOfLines = 6
        self.locationButton.tintColor = .clipPink
        self.locationButton.accessibilityLabel = "الموقع"
        if let headerEffect = self.titleLabel.superview?.superview?.superview?.superview as? UIVisualEffectView {
            headerEffect.effect = nil
        }
        if let stack = self.clippingView.subviews.first(where: { $0 is UIStackView }) as? UIStackView {
            let copy = UIButton(type: .system)
            var copyConfig = UIButton.Configuration.filled()
            copyConfig.title = "نسخ"
            copyConfig.baseBackgroundColor = .clipPink
            copyConfig.baseForegroundColor = .systemBackground
            copyConfig.cornerStyle = .large
            copy.configuration = copyConfig
            copy.addAction(UIAction { [weak self] _ in self?.onCopy?() }, for: .touchUpInside)

            let delete = UIButton(type: .system)
            var deleteConfig = UIButton.Configuration.filled()
            deleteConfig.title = "حذف"
            deleteConfig.baseBackgroundColor = .tertiarySystemFill
            deleteConfig.baseForegroundColor = .clipPink
            deleteConfig.cornerStyle = .large
            delete.configuration = deleteConfig
            delete.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchUpInside)

            let actions = UIStackView(arrangedSubviews: [UIView(), delete, copy])
            actions.axis = .horizontal
            actions.alignment = .center
            actions.spacing = 8
            // Preserve the action buttons' minimum height during compressed cell sizing.
            copy.setContentCompressionResistancePriority(.required, for: .vertical)
            delete.setContentCompressionResistancePriority(.required, for: .vertical)
            actions.setContentCompressionResistancePriority(.required, for: .vertical)
            stack.addArrangedSubview(actions)
            NSLayoutConstraint.activate([
                copy.heightAnchor.constraint(greaterThanOrEqualToConstant: 34),
                delete.heightAnchor.constraint(greaterThanOrEqualToConstant: 34),
                actions.heightAnchor.constraint(greaterThanOrEqualToConstant: 34)
            ])
        }
        
        self.contentImageView.layer.cornerRadius = 10
        self.contentImageView.layer.masksToBounds = true
    }
}
