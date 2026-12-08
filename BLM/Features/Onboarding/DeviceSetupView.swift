import SwiftUI

/// First-launch screen. The user picks iPad or iPhone, then continues. Layout uses the available space
/// only, so it works in portrait and landscape, and on every iPhone and iPad size.
struct DeviceSetupView: View {
    @EnvironmentObject private var onboarding: OnboardingState
    @Namespace private var selectionNamespace
    @State private var pending: SetupDevice?
    @State private var contentVisible = false
    @State private var ambientDrift = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { proxy in
            let compactHeight = proxy.size.height < 650
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: compactHeight ? 8 : 24)
                    header(compactHeight: compactHeight)
                        .opacity(contentVisible ? 1 : 0)
                        .offset(y: contentVisible ? 0 : 16)
                        .scaleEffect(contentVisible ? 1 : 0.975)
                        .blur(radius: contentVisible ? 0 : 8)
                    Spacer(minLength: compactHeight ? 12 : 36)
                    question
                        .staggered(index: 1, visible: contentVisible)
                    SystemGlassContainer(spacing: 24) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 16) { deviceCards }
                            VStack(spacing: 16) { deviceCards }
                        }
                    }
                    .padding(.top, 18)
                    .staggered(index: 2, visible: contentVisible)
                    Spacer(minLength: compactHeight ? 12 : 32)
                    continueButton
                        .staggered(index: 3, visible: contentVisible)
                    Spacer(minLength: compactHeight ? 8 : 24)
                }
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                .padding(.horizontal, min(24, max(12, proxy.size.width * 0.03)))
            }
        }
        .scrollIndicators(.hidden)
        .background(background)
        .onAppear {
            pending = onboarding.device
            if reduceMotion {
                contentVisible = true
            } else {
                withAnimation(.spring(response: 0.62, dampingFraction: 0.88).delay(0.08)) {
                    contentVisible = true
                }
                withAnimation(.easeInOut(duration: 10).repeatForever(autoreverses: true)) {
                    ambientDrift = true
                }
            }
        }
    }

    private func header(compactHeight: Bool) -> some View {
        VStack(spacing: compactHeight ? 8 : 14) {
            AnimatedBrandMark(size: compactHeight ? 68 : 96)
            Text("BLM")
                .font(.system(size: compactHeight ? 29 : 34, weight: .semibold))
                .foregroundStyle(.white)
            Text("Your AI. On Your Device.")
                .font(.system(size: 15))
                .foregroundStyle(Palette.secondaryText)
        }
    }

    private var question: some View {
        VStack(spacing: 7) {
            Text("Which device are you on?")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white.opacity(0.92))
            Text("Next, take a quick guided tour of BLM's main features.")
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    @ViewBuilder
    private var deviceCards: some View {
        ForEach(SetupDevice.allCases) { device in
            deviceCard(device)
        }
    }

    private func deviceCard(_ device: SetupDevice) -> some View {
        let isSelected = pending == device
        return Button {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.82)) {
                pending = device
            }
            Haptics.tap()
        } label: {
            VStack(spacing: 18) {
                DeviceIllustration(device: device)
                    .frame(height: 120)
                Text(device.title)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .padding(.horizontal, 18)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .fill(Color.white.opacity(0.075))
                        .matchedGeometryEffect(id: "setup.device.selection", in: selectionNamespace)
                }
            }
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 26, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8)
                }
            }
        }
        .adaptiveGlassButtonStyle()
        .buttonBorderShape(.roundedRectangle(radius: 26))
        .animation(.spring(response: 0.38, dampingFraction: 0.86), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var continueButton: some View {
        Button {
            guard let pending else { return }
            onboarding.complete(with: pending)
            Haptics.success()
        } label: {
            Text("Continue")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        }
        .adaptiveProminentGlassButtonStyle()
        .buttonBorderShape(.roundedRectangle(radius: 26))
        .disabled(pending == nil)
        .opacity(pending == nil ? 0.3 : 1)
        .animation(.spring(response: 0.42, dampingFraction: 0.88), value: pending)
    }

    /// Black background with two faint monochrome glass shapes behind the content.
    private var background: some View {
        ZStack {
            Palette.black
            GeometryReader { proxy in
                Ellipse()
                    .fill(Color.white.opacity(0.05))
                    .frame(width: proxy.size.width * 0.9, height: proxy.size.height * 0.35)
                    .blur(radius: 60)
                    .position(x: proxy.size.width * 0.2, y: proxy.size.height * 0.15)
                    .offset(x: ambientDrift ? 24 : -18, y: ambientDrift ? 12 : -10)
                Ellipse()
                    .fill(Color(white: 0.6).opacity(0.06))
                    .frame(width: proxy.size.width * 0.8, height: proxy.size.height * 0.3)
                    .blur(radius: 70)
                    .position(x: proxy.size.width * 0.85, y: proxy.size.height * 0.8)
                    .offset(x: ambientDrift ? -20 : 16, y: ambientDrift ? -14 : 10)
            }
        }
        .ignoresSafeArea()
    }
}

/// Minimal outline of a device with an empty screen and a home indicator. Drawn at its own aspect ratio.
struct DeviceIllustration: View {
    let device: SetupDevice

    var body: some View {
        let landscape = device == .iPad
        let corner: CGFloat = landscape ? 14 : 24
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color.white.opacity(0.03))
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .strokeBorder(Color.white.opacity(0.85), lineWidth: 1.6)
            RoundedRectangle(cornerRadius: corner * 0.6, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                .padding(7)
            Capsule()
                .fill(Color.white.opacity(0.7))
                .frame(width: landscape ? 36 : 40, height: 3)
                .padding(.bottom, 9)
        }
        .aspectRatio(landscape ? 1.44 : 0.47, contentMode: .fit)
    }
}

