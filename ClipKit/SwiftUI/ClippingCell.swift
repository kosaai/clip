//
//  ClippingCell.swift
//  ClipKit
//
//  Created by Riley Testut on 5/25/20.
//  Copyright © 2020 Riley Testut. All rights reserved.
//

import SwiftUI
import CoreData

private extension Formatter
{
    static let clipFormatter: DateComponentsFormatter = {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ar")
        formatter.calendar = calendar
        formatter.unitsStyle = .abbreviated
        formatter.maximumUnitCount = 1
        formatter.allowedUnits = [.second, .minute, .hour, .day]
        return formatter
    }()
}

public struct ClippingCell: View
{
    @ObservedObject var pasteboardItem: PasteboardItem
    
    private let darkCard: Bool

    public init(pasteboardItem: PasteboardItem, darkCard: Bool = false)
    {
        self.pasteboardItem = pasteboardItem
        self.darkCard = darkCard
    }
        
    public var body: some View {
        let representation = self.pasteboardItem.preferredRepresentation
        let dateString = Formatter.clipFormatter.string(from: self.pasteboardItem.date, to: Date())
        let trimmed = (representation?.stringValue ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let isNumber = representation?.type == .text && !trimmed.isEmpty && trimmed.allSatisfy { $0.isNumber || "+-. ".contains($0) }
        let typeName = isNumber ? "رقم" : (representation?.type.localizedName ?? "غير معروف")

        return Group {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    if pasteboardItem.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.caption)
                            .accessibilityLabel("مثبّت")
                    }
                    Text(typeName)
                        .font(.headline)
                    
                    Spacer()
                                            
                    Text(dateString ?? "")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color(uiColor: .clipPrimaryStrong))
                }
                .foregroundColor(Color(uiColor: .clipPrimaryStrong))
                
                if representation?.stringValue != nil
                {
                    Text(representation!.stringValue!)
                        .font(.subheadline)
                        .lineLimit(6)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
        }
        .environment(\.layoutDirection, .rightToLeft)
        .environment(\.locale, Locale(identifier: "ar"))
        .background(darkCard ? Color(uiColor: .clipCard) : Color(uiColor: .clipCard))
        .foregroundStyle(darkCard ? Color.white : Color(uiColor: .clipInk))
        .environment(\.colorScheme, darkCard ? .dark : .light)
        .frame(minWidth: 0, maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color(uiColor: .clipCardBorder)))
        .shadow(color: Color.black.opacity(0.06), radius: 10, y: 4)
    }
}

struct ClippingCell_Previews: PreviewProvider
{
    static var previews: some View
    {
        Preview.prepare()
        
        let context = DatabaseManager.shared.persistentContainer.viewContext
        let date = Date().addingTimeInterval(-1 * 60 * 60)
        
        let item = PasteboardItem.make(item: "Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua. Ut enim ad minim veniam, quis nostrud exercitation ullamco laboris nisi ut aliquip ex ea commodo consequat. Duis aute irure dolor in reprehenderit in voluptate velit esse cillum dolore eu fugiat nulla pariatur. Excepteur sint occaecat cupidatat non proident, sunt in culpa qui officia deserunt mollit anim id est laborum." as NSString, date: date, context: context)
        
        return ClippingCell(pasteboardItem: item)
            .background(Color(uiColor: .clipBackground))
            .environment(\.managedObjectContext, context)
            .previewLayout(.sizeThatFits)
    }
}
