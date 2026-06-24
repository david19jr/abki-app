//
//  LiquidGlassCard.swift
//  BudgetKiller
//

import SwiftUI

enum LiquidGlassCardTint {
    case standard
    case silverMetallic
    case goldChampagne
}

private struct LiquidGlassCardModifier: ViewModifier {
    private let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
    let tint: LiquidGlassCardTint

    func body(content: Content) -> some View {
        content
            .background {
                shape
                    .fill(Color(.secondarySystemGroupedBackground))
            }
            .background {
                metallicUnderlay
                    .clipShape(shape)
            }
            .background(.ultraThinMaterial)
            .clipShape(shape)
            .overlay {
                metallicMeshOverlay
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
            .overlay {
                shape
                    .stroke(borderGradient, lineWidth: 1)
            }
            .shadow(color: Color.black.opacity(0.05), radius: 10, x: 0, y: 6)
            .shadow(color: Color.black.opacity(0.02), radius: 3, x: 0, y: 2)
    }

    @ViewBuilder
    private var metallicUnderlay: some View {
        switch tint {
        case .standard:
            EmptyView()
        case .silverMetallic:
            LinearGradient(
                colors: [
                    Color(white: 0.96),
                    Color(white: 0.82),
                    Color(white: 0.90),
                    Color(white: 0.74),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .overlay {
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.55),
                        Color.clear,
                        Color.white.opacity(0.18),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        case .goldChampagne:
            LinearGradient(
                colors: [
                    Color(red: 0.98, green: 0.93, blue: 0.78),
                    Color(red: 0.88, green: 0.74, blue: 0.42),
                    Color(red: 0.95, green: 0.84, blue: 0.58),
                    Color(red: 0.80, green: 0.64, blue: 0.30),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }

    @ViewBuilder
    private var metallicMeshOverlay: some View {
        switch tint {
        case .standard:
            EmptyView()
        case .silverMetallic:
            LinearGradient(
                colors: [
                    Color.white.opacity(0.35),
                    Color.clear,
                    Color.white.opacity(0.12),
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .blendMode(.softLight)
        case .goldChampagne:
            ZStack {
                RadialGradient(
                    colors: [
                        Color(red: 1.0, green: 0.95, blue: 0.72).opacity(0.55),
                        Color.clear,
                    ],
                    center: .topLeading,
                    startRadius: 8,
                    endRadius: 180
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.98, green: 0.82, blue: 0.45).opacity(0.35),
                        Color.clear,
                    ],
                    center: .bottomTrailing,
                    startRadius: 12,
                    endRadius: 160
                )
                LinearGradient(
                    colors: [
                        Color.white.opacity(0.28),
                        Color.clear,
                        Color(red: 0.92, green: 0.78, blue: 0.38).opacity(0.22),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .blendMode(.overlay)
            }
        }
    }

    private var borderGradient: LinearGradient {
        switch tint {
        case .standard:
            LinearGradient(
                colors: [
                    Color.white.opacity(0.6),
                    Color.white.opacity(0.2),
                    Color.white.opacity(0.45),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .silverMetallic:
            LinearGradient(
                colors: [
                    Color.white.opacity(0.85),
                    Color(white: 0.72).opacity(0.55),
                    Color.white.opacity(0.70),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        case .goldChampagne:
            LinearGradient(
                colors: [
                    Color(red: 1.0, green: 0.96, blue: 0.78).opacity(0.95),
                    Color(red: 0.86, green: 0.68, blue: 0.28).opacity(0.65),
                    Color(red: 0.98, green: 0.90, blue: 0.62).opacity(0.85),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
    }
}

extension View {
    func liquidGlassCard(tint: LiquidGlassCardTint = .standard) -> some View {
        modifier(LiquidGlassCardModifier(tint: tint))
    }
}
