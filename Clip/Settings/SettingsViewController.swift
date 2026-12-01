//
//  SettingsViewController.swift
//  Clip
//
//  Created by Riley Testut on 6/14/19.
//  Copyright © 2019 Riley Testut. All rights reserved.
//

import UIKit
import AppIntents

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
        self.configureShortcutsFooter()
    }

    override func viewDidLayoutSubviews()
    {
        super.viewDidLayoutSubviews()
        guard let footer = self.tableView.tableFooterView else { return }
        let width = self.tableView.bounds.width
        guard width > 0 else { return }
        let size = footer.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height), withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel)
        let height = ceil(size.height)
        if footer.frame.width != width || footer.frame.height != height {
            footer.frame = CGRect(x: 0, y: 0, width: width, height: height)
            self.tableView.tableFooterView = footer
        }
    }

    private func configureShortcutsFooter()
    {
        let heading = UILabel()
        heading.text = NSLocalizedString("Automatic Saving", comment: "Shortcuts setup heading")
        heading.font = .preferredFont(forTextStyle: .headline)
        heading.adjustsFontForContentSizeCategory = true
        heading.numberOfLines = 0

        let instructions = UILabel()
        instructions.text = NSLocalizedString("Add a shortcut: create a personal automation for Clip’s Clipboard Changed notification, then add Get Clipboard and Save Clipping. Pass the clipboard into Content and choose Run Immediately.", comment: "Automatic clipboard saving instructions")
        instructions.font = .preferredFont(forTextStyle: .footnote)
        instructions.adjustsFontForContentSizeCategory = true
        instructions.textColor = .secondaryLabel
        instructions.numberOfLines = 0

        let button = ShortcutsUIButton(style: .automatic)
        button.accessibilityHint = NSLocalizedString("Opens Clip actions in Shortcuts.", comment: "Shortcuts button hint")
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let stack = UIStackView(arrangedSubviews: [heading, instructions, button])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false

        let footer = UIView(frame: CGRect(x: 0, y: 0, width: self.tableView.bounds.width, height: 200))
        footer.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 20, leading: 20, bottom: 24, trailing: 20)
        footer.addSubview(stack)
        let margins = footer.layoutMarginsGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: margins.topAnchor),
            stack.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: margins.bottomAnchor)
        ])
        self.tableView.tableFooterView = footer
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
        
        self.dismiss(animated: true, completion: nil)
    }
}
