import SwiftUI

/// The pairing for the student to judge: the number to compare first, what is asking and from
/// where, the warning, and the two buttons last, so they are read before they are reached.
struct WebLoginAskingView: View {
    let asking: WebLoginAsking
    let onApprove: () -> Void
    let onDeny: () -> Void
    @Environment(\.locale) private var locale

    private var client: WebClient { asking.pairing.client }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.lg) {
                Text(String(localized: "web_login_title"))
                    .font(TigerDuckTheme.Typography.title)
                    .accessibilityAddTraits(.isHeader)
                confirmationNumber
                details
                if let point = WebLoginMapArea.point(of: client) {
                    WebLoginMapView(
                        point: point,
                        label: WebLoginFormat.mapLabel(client, locale: locale),
                        place: WebLoginFormat.place(client, locale: locale),
                        fromTaiwan: WebLoginMapArea.isFromTaiwan(client.country)
                    )
                }
                warning
                if let failure = asking.failure {
                    Text(failure.messageKey)
                        .font(.subheadline)
                        .foregroundStyle(Color.badgeRedText)
                }
                decisions
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, TigerDuckTheme.Spacing.lg)
            .padding(.vertical, TigerDuckTheme.Spacing.sm)
            .frame(maxWidth: .infinity)
        }
    }

    private var confirmationNumber: some View {
        VStack(spacing: TigerDuckTheme.Spacing.sm) {
            Text(verbatim: asking.pairing.confirmationNumber)
                .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                .kerning(8)
                // Read digit by digit, as it is compared.
                .accessibilityLabel(Text(verbatim: asking.pairing.confirmationNumber.map(String.init).joined(separator: " ")))
            Text(String(localized: "web_login_number_hint"))
                .font(.subheadline)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .card()
    }

    private var details: some View {
        VStack(spacing: TigerDuckTheme.Spacing.md) {
            WebLoginDetailRow(titleKey: "web_login_device", value: WebLoginFormat.device(client))
            WebLoginDetailRow(titleKey: "web_login_ip_address", value: WebLoginFormat.network(client.network))
            WebLoginDetailRow(titleKey: "web_login_location", value: WebLoginFormat.place(client, locale: locale))
            if let requested = asking.pairing.createdAt {
                WebLoginDetailRow(titleKey: "web_login_requested", value: requested.formatted(date: .omitted, time: .shortened))
            }
            if let left = asking.secondsLeft {
                WebLoginDetailRow(titleKey: "web_login_expires_in", value: WebLoginFormat.countdown(left))
                    .monospacedDigit()
            }
        }
        .card()
    }

    private var warning: some View {
        Label {
            Text(String(localized: "web_login_warning"))
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(TigerDuckTheme.Spacing.lg)
        .background(Color.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.md))
    }

    /// Both off while a decision is out, so a second tap sends nothing.
    private var decisions: some View {
        VStack(spacing: TigerDuckTheme.Spacing.sm) {
            Button(action: onApprove) {
                LoadingButtonLabel(isLoading: asking.sending == .approve) {
                    Text(String(localized: "web_login_approve")).fontWeight(.semibold)
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            Button(action: onDeny) {
                LoadingButtonLabel(isLoading: asking.sending == .deny) {
                    Text(String(localized: "web_login_deny"))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .disabled(asking.sending != nil)
        .padding(.bottom, TigerDuckTheme.Spacing.lg)
    }
}

private struct WebLoginDetailRow: View {
    let titleKey: LocalizedStringResource
    let value: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: TigerDuckTheme.Spacing.xs) {
                    Text(titleKey).foregroundStyle(Color.textSecondary)
                    Text(verbatim: value)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: TigerDuckTheme.Spacing.lg) {
                    Text(titleKey).foregroundStyle(Color.textSecondary)
                    Text(verbatim: value)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func card() -> some View {
        padding(TigerDuckTheme.Spacing.lg)
            .background(
                Color.secondarySystemGroupedBackgroundCompat,
                in: RoundedRectangle(cornerRadius: TigerDuckTheme.CornerRadius.lg)
            )
    }
}
