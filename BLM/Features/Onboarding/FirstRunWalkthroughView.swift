import SwiftUI

/// A swipeable first-run guide. It explains model setup, chat, voice, agents, and privacy
/// without requiring network access or changing any model / permission settings.
struct FirstRunWalkthroughView: View {
    @EnvironmentObject private var onboarding: OnboardingState
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedPage = 0
    @State private var glowBreathing = false
    @Namespace private var indicatorNamespace

    private let pages = WalkthroughPage.all

    private var motionDisabled: Bool {
        reduceMotion || settings.reduceAnimations
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Palette.black.ignoresSafeArea()
                backgroundGlow(size: geometry.size)

                VStack(spacing: 0) {
                    topBar
                    pagePager(availableHeight: geometry.size.height)
                    pageIndicator
                    navigationBar
                }
                .frame(maxWidth: 820)
                .padding(.horizontal, 22)
                .padding(.top, 12)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            selectedPage = 0
            guard !motionDisabled else { return }
            withAnimation(.easeInOut(duration: 5.2).repeatForever(autoreverses: true)) {
                glowBreathing = true
            }
        }
        .onChange(of: motionDisabled) { _, disabled in
            if disabled {
                glowBreathing = false
            } else {
                withAnimation(.easeInOut(duration: 5.2).repeatForever(autoreverses: true)) {
                    glowBreathing = true
                }
            }
        }
        .animation(motionDisabled ? nil : .spring(response: 0.38, dampingFraction: 0.88), value: selectedPage)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            AnimatedBrandMark(size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("BLM")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("GETTING STARTED")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(Palette.secondaryText)
            }
            Spacer()
            Button("Skip") {
                finishWalkthrough()
            }
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(.white.opacity(0.78))
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .liquidGlass(in: Capsule(), interactive: true)
        }
        .padding(.bottom, 8)
    }

    private func pagePager(availableHeight: CGFloat) -> some View {
        TabView(selection: $selectedPage) {
            ForEach(pages) { page in
                pageContent(page, availableHeight: availableHeight)
                    .tag(page.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel("Getting started guide")
    }

    private func pageContent(_ page: WalkthroughPage, availableHeight: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(page.artworkName)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 620)
                    .frame(height: artworkHeight(for: availableHeight))
                    .blendMode(.screen)
                    .padding(.top, 4)
                    .accessibilityHidden(true)
                    .softAppear(delay: 0.04, distance: 14, scale: 0.975)

                VStack(spacing: 8) {
                    Text(page.eyebrow.uppercased())
                        .font(.system(size: 10, weight: .bold))
                        .tracking(1.8)
                        .foregroundStyle(Palette.secondaryText)
                    Text(page.title)
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(page.summary)
                        .font(.system(size: 14))
                        .foregroundStyle(.white.opacity(0.66))
                        .multilineTextAlignment(.center)
                        .lineSpacing(3)
                        .frame(maxWidth: 590)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .softAppear(delay: 0.08, distance: 10, scale: 0.99)

                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(page.tips.enumerated()), id: \.element.id) { index, tip in
                        WalkthroughTipRow(tip: tip)
                            .softAppear(delay: 0.12 + Double(index) * 0.055, distance: 8, scale: 0.99)
                    }
                }
                .frame(maxWidth: 600, alignment: .leading)
                .padding(16)
                .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.8)
                    FlowingGlow(cornerRadius: 20, isActive: !motionDisabled)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .opacity(0.32)
                }
                .padding(.horizontal, 8)

                if page.id == 1 {
                    deviceReadinessPanel
                        .padding(.horizontal, 8)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 8)
            .padding(.vertical, 14)
        }
        .scrollIndicators(.hidden)
        .transition(motionDisabled ? .identity : .opacity.combined(with: .scale(scale: 0.985)))
    }

    private func artworkHeight(for availableHeight: CGFloat) -> CGFloat {
        let compact = availableHeight < 760
        return compact ? 150 : 230
    }

    private var deviceReadinessPanel: some View {
        let profile = DeviceProfile.current()
        let memory = String(format: "%.0f GB memory", profile.physicalMemoryGB)
        let freeGB = Double(profile.freeStorageBytes) / 1_000_000_000
        let storage = profile.freeStorageBytes > 0
            ? String(format: "%.1f GB available", freeGB)
            : "Storage estimate unavailable"

        return HStack(spacing: 12) {
            Image(systemName: "ipad.landscape")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 38, height: 38)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text("This device")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
                Text("\(memory) · \(storage)")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.secondaryText)
            }
            Spacer(minLength: 0)
        }
        .padding(13)
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.8)
        }
    }

    private var pageIndicator: some View {
        HStack(spacing: 7) {
            ForEach(pages) { page in
                Group {
                    if page.id == selectedPage {
                        Capsule()
                            .fill(Color.white.opacity(0.96))
                            .frame(width: 25, height: 6)
                            .matchedGeometryEffect(id: "active-step-indicator", in: indicatorNamespace)
                    } else {
                        Circle()
                            .fill(Color.white.opacity(0.24))
                            .frame(width: 7, height: 7)
                    }
                }
            }
        }
        .padding(.vertical, 12)
        .animation(motionDisabled ? nil : .spring(response: 0.42, dampingFraction: 0.78), value: selectedPage)
        .accessibilityLabel("Step \(selectedPage + 1) of \(pages.count)")
    }

    private var navigationBar: some View {
        HStack(spacing: 12) {
            if selectedPage > 0 {
                Button {
                    move(to: selectedPage - 1)
                } label: {
                    Label("Back", systemImage: "chevron.left")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(minWidth: 96)
                        .padding(.vertical, 14)
                }
                .adaptiveGlassButtonStyle()
                .buttonBorderShape(.capsule)
            }

            Button {
                if selectedPage == pages.count - 1 {
                    finishWalkthrough()
                } else {
                    move(to: selectedPage + 1)
                }
            } label: {
                HStack(spacing: 9) {
                    Text(selectedPage == pages.count - 1 ? "Start using BLM" : "Continue")
                    Image(systemName: selectedPage == pages.count - 1 ? "checkmark" : "arrow.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
            }
            .adaptiveProminentGlassButtonStyle()
            .buttonBorderShape(.capsule)
        }
        .frame(maxWidth: 600)
    }

    private func backgroundGlow(size: CGSize) -> some View {
        ZStack {
            Circle()
                .fill(Color.white.opacity(0.055))
                .frame(width: size.width * 0.72)
                .scaleEffect(glowBreathing ? 1.10 : 0.93)
                .blur(radius: 90)
                .position(x: size.width * 0.78, y: size.height * 0.18)
            Circle()
                .fill(Color(red: 0.22, green: 0.38, blue: 0.62).opacity(0.12))
                .frame(width: size.width * 0.65)
                .scaleEffect(glowBreathing ? 0.94 : 1.08)
                .blur(radius: 100)
                .position(x: size.width * 0.18, y: size.height * 0.82)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func move(to page: Int) {
        guard pages.indices.contains(page) else { return }
        if motionDisabled {
            selectedPage = page
        } else {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.88)) {
                selectedPage = page
            }
        }
        Haptics.tap()
    }

    private func finishWalkthrough() {
        onboarding.finishWalkthrough()
        Haptics.success()
    }
}

private struct WalkthroughTip: Identifiable {
    let title: String
    let detail: String
    let symbol: String
    var id: String { title }
}

private struct WalkthroughPage: Identifiable {
    let id: Int
    let eyebrow: String
    let title: String
    let summary: String
    let artworkName: String
    let tips: [WalkthroughTip]

    static let all: [WalkthroughPage] = [
        WalkthroughPage(
            id: 0,
            eyebrow: "Welcome",
            title: "Your AI stays on your device",
            summary: "BLM is a workspace for running supported AI models locally on your iPad. Start with one model, then explore the tools at your own pace.",
            artworkName: "AppMark",
            tips: [
                WalkthroughTip(title: "No account needed", detail: "The app does not require a BLM account to create local chats.", symbol: "person.crop.circle.badge.checkmark"),
                WalkthroughTip(title: "Download once", detail: "After a model is downloaded, supported models can generate replies without a model-cloud service.", symbol: "arrow.down.circle"),
                WalkthroughTip(title: "Start small", detail: "A smaller model is usually easier to load and quicker to try on a memory-limited iPad.", symbol: "sparkles")
            ]
        ),
        WalkthroughPage(
            id: 1,
            eyebrow: "Step 1 · Models",
            title: "Choose a model that fits",
            summary: "Open Models, review the memory and storage estimates, and install a supported model. The estimates are guidance, not a guarantee of runtime performance.",
            artworkName: "WalkthroughModels",
            tips: [
                WalkthroughTip(title: "Check the fit estimate", detail: "Prefer models marked comfortable. Close other demanding apps before loading larger models.", symbol: "memorychip"),
                WalkthroughTip(title: "Leave room for downloads", detail: "Downloading and unpacking a model needs more free storage than the final model size.", symbol: "internaldrive"),
                WalkthroughTip(title: "GGUF models", detail: "BLM can run supported GGUF files locally through llama.cpp. Start with a small quantization that fits this iPad's memory estimate.", symbol: "cpu")
            ]
        ),
        WalkthroughPage(
            id: 2,
            eyebrow: "Step 2 · Chat",
            title: "Start a conversation",
            summary: "Choose an installed runnable model, open AI Chat, and ask a question. You can also attach supported documents for on-device text extraction.",
            artworkName: "WalkthroughChat",
            tips: [
                WalkthroughTip(title: "Pick your active model", detail: "The selected model must be installed and supported by this build before it can generate a reply.", symbol: "checkmark.circle"),
                WalkthroughTip(title: "Add documents", detail: "BLM reads PDFs, DOCX, XLSX, PPTX, CSV, text, code, images, and supported audio. Some binary or legacy formats still need conversion.", symbol: "paperclip"),
                WalkthroughTip(title: "GGUF image input", detail: "A GGUF vision model also needs its matching mmproj projector installed from the same repository. Text-only models cannot inspect the picture itself.", symbol: "photo")
            ]
        ),
        WalkthroughPage(
            id: 3,
            eyebrow: "Step 3 · Voice",
            title: "Talk instead of typing",
            summary: "Voice mode lets you speak a prompt and hear a spoken response. Microphone and speech permissions are requested only when voice features need them.",
            artworkName: "WalkthroughVoice",
            tips: [
                WalkthroughTip(title: "Tap to start listening", detail: "Speak naturally, then pause. The silence auto-pause setting can finish listening after a short quiet period.", symbol: "mic"),
                WalkthroughTip(title: "Check speech permissions", detail: "If voice input does not start, check microphone and speech-recognition access in iPad Settings.", symbol: "waveform"),
                WalkthroughTip(title: "Speech recognition note", detail: "Apple's on-device recognition is used when available; otherwise Apple's speech service may process the audio.", symbol: "lock.shield")
            ]
        ),
        WalkthroughPage(
            id: 4,
            eyebrow: "Step 4 · Agent Mode",
            title: "Build a small AI team",
            summary: "Agent Mode assigns model roles. A Leader plans and reviews; one or more Builders handle delegated tasks. Agent Chat becomes available when the team is valid.",
            artworkName: "WalkthroughAgents",
            tips: [
                WalkthroughTip(title: "Install at least two models", detail: "The team needs one installed Leader model and at least one installed Builder model.", symbol: "square.stack.3d.up"),
                WalkthroughTip(title: "Assign each role", detail: "Open Agent Mode, choose one Leader and one or more Builders, then enable the team.", symbol: "person.3.sequence"),
                WalkthroughTip(title: "Builders run in sequence", detail: "BLM loads one model at a time to reduce memory pressure. Longer tasks can take longer than regular chat.", symbol: "arrow.trianglehead.2.clockwise")
            ]
        ),
        WalkthroughPage(
            id: 5,
            eyebrow: "Privacy & downloads",
            title: "Know what stays local",
            summary: "Chat generation and stored conversations stay in the app on this iPad. Network access is used when you choose to download a model.",
            artworkName: "WalkthroughPrivacy",
            tips: [
                WalkthroughTip(title: "Chats are stored locally", detail: "Conversation history is saved in the app's private storage and is not uploaded by BLM.", symbol: "lock.fill"),
                WalkthroughTip(title: "Downloads use the internet", detail: "Model downloads contact Hugging Face. Keep enough free storage for the download and unpacking process.", symbol: "arrow.down.to.line"),
                WalkthroughTip(title: "Local-only mode", detail: "This setting blocks new model downloads. It does not change local inference for models already installed.", symbol: "wifi.slash")
            ]
        )
    ]
}

private struct WalkthroughTipRow: View {
    let tip: WalkthroughTip

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: tip.symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.88))
                .frame(width: 28, height: 28)
                .liquidGlass(in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(tip.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.93))
                Text(tip.detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.60))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}
