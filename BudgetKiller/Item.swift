//
//  Item.swift
//  BudgetKiller
//
//  Created by David Jr. on 6/18/26.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
