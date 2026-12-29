import SwiftUI

/// The first thing a new install shows. It explains what the app is for and
/// then gets out of the way: the budget itself is set up by the sheet the
/// editor already presents when there is no active period, so this screen
/// doesn't duplicate that form.
struct OnboardingView: View {
    /// Set once and never shown again. A plain flag rather than a repository:
    /// nothing in the domain reads it.
    @AppStorage("onboardingCompleted") private var onboardingCompleted = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 14) {
                // Exported from Minus.icon, since an app icon can't be loaded
                // as an image. Re-export it if the icon changes.
                Image("AppLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 104, height: 104)
                    .accessibilityHidden(true)

                Text(verbatim: "Minus")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.minus.textPrimary)

                Text("Record what you spend as fast as you can type it.")
                    .font(.system(size: 17))
                    .foregroundStyle(Color.minus.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 32)

            Spacer()

            VStack(alignment: .leading, spacing: 22) {
                point(
                    icon: "square.grid.3x3",
                    title: String(localized: "A numpad, not a form"),
                    detail: String(localized: "Type the amount, add a category if you want one, done.")
                )
                point(
                    icon: "calendar",
                    title: String(localized: "A budget per period"),
                    detail: String(localized: "Set a total and a stretch of time, and see what's left to spend today.")
                )
                point(
                    icon: "arrow.triangle.2.circlepath",
                    title: String(localized: "Your data stays yours"),
                    detail: String(localized: "Everything lives on your device, and exports to a CSV you can take anywhere.")
                )
            }
            .padding(.horizontal, 32)

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.25)) { onboardingCompleted = true }
            } label: {
                Text("Set up my budget")
                    .font(.system(size: 18, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(Color.minus.primaryAction)
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.minus.background.ignoresSafeArea())
    }

    private func point(icon: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.minus.primaryAction)
                .frame(width: 40, height: 40)
                .background(Color.minus.primaryAction.opacity(0.18))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.minus.textPrimary)
                Text(detail)
                    .font(.system(size: 14))
                    .foregroundStyle(Color.minus.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

#Preview {
    OnboardingView()
}
