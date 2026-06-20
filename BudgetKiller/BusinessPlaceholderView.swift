import SwiftUI

struct BusinessPlaceholderView: View {
    @Bindable var userSettings: UserProfileSettings

    private let theme = AppAssetPalette()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                headerSection
                notifySection
                featureShadowPreviewCard
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private var headerSection: some View {
        HStack(spacing: 12) {
            Image(systemName: "briefcase.fill")
                .font(.system(size: 32))
                .foregroundStyle(.linearGradient(
                    colors: [.purple, .blue],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ))
            VStack(alignment: .leading, spacing: 2) {
                Text("business.suite_title")
                    .font(.title2)
                    .fontWeight(.bold)
                Text("business.v1_preview")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
        }
        .padding()
        .background(theme.surfaceCard)
        .cornerRadius(14)
    }

    private var notifySection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "bell.badge.fill")
                    .foregroundColor(.orange)
                Text("business.release_notifications")
                    .font(.subheadline)
                    .fontWeight(.semibold)
            }

            Toggle(isOn: $userSettings.isBusinessNotifyEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("business.notify_toggle")
                        .font(.subheadline)
                    Text("business.notify_hint")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            .tint(.purple)
        }
        .padding()
        .background(theme.surfaceCard)
        .cornerRadius(14)
    }

    private var featureShadowPreviewCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "wand.and.stars")
                    .foregroundColor(.purple)
                Text("business.shadow_preview")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                Text("business.coming_soon")
                    .font(.caption2)
                    .fontWeight(.bold)
                    .foregroundColor(.purple)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.purple.opacity(0.12))
                    .cornerRadius(6)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("business.log_expense")
                    .font(.caption)
                    .foregroundColor(.secondary)

                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(.secondary.opacity(0.6))
                    Text("business.sample_search")
                        .font(.body)
                        .foregroundColor(.primary.opacity(0.45))
                    Rectangle()
                        .fill(Color.primary.opacity(0.35))
                        .frame(width: 2, height: 18)
                    Spacer()
                }
                .padding(12)
                .background(Color(.tertiarySystemGroupedBackground))
                .cornerRadius(10)
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color.purple.opacity(0.2), lineWidth: 1)
                )
                .allowsHitTesting(false)

                VStack(alignment: .leading, spacing: 6) {
                    Text("business.predictive_matches")
                        .font(.caption2)
                        .foregroundColor(.secondary)

                    HStack(spacing: 8) {
                        suggestionPill(
                            title: "business.pill_marketing",
                            subtitle: "business.pill_standard_parent",
                            isPrimary: false
                        )
                        suggestionPill(
                            title: "business.pill_facebook_ads",
                            subtitle: "business.pill_custom_subtype",
                            isPrimary: true
                        )
                    }

                    HStack(spacing: 8) {
                        suggestionPill(
                            title: "business.pill_marketing_facebook",
                            subtitle: "business.pill_suggested_entry",
                            isPrimary: true
                        )
                    }

                    vendorAttachmentRow
                }
            }
            .opacity(0.85)

            Text("business.caption")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding()
        .background(
            RoundedRectangle(cornerRadius: 14)
                .fill(theme.surfaceCard)
                .shadow(color: Color.black.opacity(0.06), radius: 8, x: 0, y: 4)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(
                    LinearGradient(
                        colors: [Color.purple.opacity(0.3), Color.blue.opacity(0.15)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
    }

    private var vendorAttachmentRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("business.attached_vendor")
                .font(.caption2)
                .foregroundColor(.secondary)

            HStack(spacing: 10) {
                Image(systemName: "storefront.fill")
                    .font(.caption)
                    .foregroundColor(.blue.opacity(0.7))
                    .frame(width: 28, height: 28)
                    .background(Color.blue.opacity(0.1))
                    .clipShape(Circle())

                VStack(alignment: .leading, spacing: 1) {
                    Text("business.vendor_meta")
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundColor(.primary.opacity(0.55))
                    Text("business.merchant_profile")
                        .font(.caption2)
                        .foregroundColor(.secondary.opacity(0.8))
                }

                Spacer(minLength: 4)

                Text("business.auto_linked")
                    .font(.caption2)
                    .fontWeight(.medium)
                    .foregroundColor(.blue.opacity(0.75))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.blue.opacity(0.1))
                    .cornerRadius(6)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Color(.tertiarySystemGroupedBackground).opacity(0.9))
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.blue.opacity(0.2), lineWidth: 1)
            )
            .allowsHitTesting(false)
        }
    }

    private func suggestionPill(title: LocalizedStringKey, subtitle: LocalizedStringKey, isPrimary: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .fontWeight(.semibold)
            Text(subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isPrimary ? Color.purple.opacity(0.14) : Color(.tertiarySystemGroupedBackground))
        .foregroundColor(isPrimary ? .purple : .primary)
        .cornerRadius(10)
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isPrimary ? Color.purple.opacity(0.35) : Color.clear, lineWidth: 1)
        )
        .allowsHitTesting(false)
    }
}

#Preview {
    @MainActor in
    BusinessPlaceholderView(userSettings: PreviewModelContainer.defaultSettings)
}
