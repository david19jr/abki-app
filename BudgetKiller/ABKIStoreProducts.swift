//
//  ABKIStoreProducts.swift
//  BudgetKiller
//

import Foundation

/// StoreKit 2 product identifiers — mirrored in `Products.storekit` for local testing.
enum ABKIStoreProductID {
    static let basicLifetime = "abki.basic.lifetime"
    static let proMonthly = "abki.pro.monthly"

    static let all: [String] = [
        basicLifetime,
        proMonthly
    ]
}
