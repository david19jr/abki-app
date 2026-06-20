//
//  LiquidGlassCard.swift
//  BudgetKiller
//

import SwiftUI

private struct LiquidGlassCardModifier: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)

    func body(content: Content) -> some View {
        content
            .background {
                shape
                    .fill(Color(.secondarySystemGroupedBackground))
            }
            .background(.ultraThinMaterial)
            .clipShape(shape)
            .overlay {
                shape
                    .stroke(
                        LinearGradient(
                            colors: [
                                Color.white.opacity(0.6),
                                Color.white.opacity(0.2),
                                Color.white.opacity(0.45),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            }
            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 6)
            .shadow(color: Color.black.opacity(0.02), radius: 3, x: 0, y: 2)
    }
}

extension View {
    func liquidGlassCard() -> some View {
        modifier(LiquidGlassCardModifier())
    }
}
