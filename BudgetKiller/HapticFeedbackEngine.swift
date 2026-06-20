//
//  HapticFeedbackEngine.swift
//  BudgetKiller
//

import UIKit

enum HapticFeedbackEngine {
    static func triggerImpact(_ style: UIImpactFeedbackGenerator.FeedbackStyle, enabled: Bool) {
        guard enabled else { return }
        let generator = UIImpactFeedbackGenerator(style: style)
        generator.prepare()
        generator.impactOccurred()
    }

    static func triggerNotification(_ type: UINotificationFeedbackGenerator.FeedbackType, enabled: Bool) {
        guard enabled else { return }
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(type)
    }

    static func triggerSuccessDoublePulse(enabled: Bool) {
        guard enabled else { return }
        triggerNotification(.success, enabled: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            triggerNotification(.success, enabled: true)
        }
    }
}
