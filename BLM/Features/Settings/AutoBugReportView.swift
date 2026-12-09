import SwiftUI
import UIKit

/// Edge-to-edge diagnostics workspace. The responsive iPad layout fills the available
/// canvas in landscape and collapses into a scrollable stack in compact windows.
struct AutoBugReportView: View {
    @EnvironmentObject private var router: AppRouter
    @State private var title = ""
    @State private var details = ""

    private var issueURL: URL? {
        var components = URLComponents(string: "https://github.com/z44hh8wjsn-dev/BLM/issues/new")
        components?.queryItems = [
            URLQueryItem(name: "template", value: "bug_report.md"),
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "body", value: details)
        ]
        return components?.url
    }

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Palette.black.ignoresSafeArea()
                backgroundCanvas(size: geometry.size)

                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 16) {
                                diagnosticsPanel
                                    .frame(width: min(420, geometry.size.width * 0.36))
                                reportPanel
                                    .frame(maxWidth: .infinity)
                            }
                            VStack(spacing: 16) {
                                diagnosticsPanel
                                reportPanel
                            }
                        }
                        .frame(minHeight: max(500, geometry.size.height - 126), alignment: .top)
                    }
                    .frame(maxWidth: 1320)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, min(32, max(14, geometry.size.width * 0.025)))
                    .padding(.top, geometry.size.height < 540 ? 8 : 18)
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear { loadDraft() }
        .onChange(of: router.autoBugReportDraft) { _, _ in loadDraft() }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(.white.opacity(0.12))
                    .frame(width: 52, height: 52)
                    .background(.ultraThinMaterial, in: Circle())
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("DIAGNOSTICS")
                    .font(.system(size: 10, weight: .bold))
                    .tracking(1.8)
                    .foregroundStyle(.white.opacity(0.48))
                Text("Report Bugs")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("BLM checks for visual errors and unexpected exits.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.58))
            }
            Spacer(minLength: 0)
            HStack(spacing: 7) {
                Circle().fill(Color.green.opacity(0.95)).frame(width: 7, height: 7)
                Text("LOCAL MONITORING")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.1)
                    .foregroundStyle(.white.opacity(0.78))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(.white.opacity(0.07), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 0.8))
        }
        .padding(.horizontal, 4)
        .softAppear(delay: 0.03, distance: 10)
    }

    private var diagnosticsPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            panelTitle("Automatic detection", subtitle: "Runs privately on this iPad")
            detectionRow(symbol: "eye", title: "Screen error analysis",
                         detail: "Reads visible error messages and checks for obvious screen-layout anomalies.")
            detectionRow(symbol: "exclamationmark.triangle", title: "Crash recovery",
                         detail: "Detects an unclean previous session and imports MetricKit crash reports when iPadOS supplies them.")
            detectionRow(symbol: "lock.shield", title: "Local by default",
                         detail: "Screen images are examined in memory. BLM does not automatically upload screenshots or submit reports.")

            Divider().overlay(.white.opacity(0.10))

            VStack(alignment: .leading, spacing: 6) {
                Text("DETECTED ISSUE")
                    .font(.system(size: 9, weight: .bold))
                    .tracking(1.4)
                    .foregroundStyle(.white.opacity(0.42))
                Text(title.isEmpty ? "No issue selected" : title)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.94))
                    .fixedSize(horizontal: false, vertical: true)
                Text("Review the report details before sharing anything.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.50))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.white.opacity(0.09), lineWidth: 0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 470, maxHeight: .infinity, alignment: .topLeading)
        .background(panelBackground(cornerRadius: 24))
        .softAppear(delay: 0.08, distance: 12)
    }

    private var reportPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            panelTitle("Report details", subtitle: "Edit the draft before you share it")
            Text("TITLE")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.3)
                .foregroundStyle(.white.opacity(0.46))
            TextField("What went wrong?", text: $title, axis: .vertical)
                .font(.system(size: 15, weight: .semibold))
                .lineLimit(1...3)
                .padding(13)
                .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(.white.opacity(0.10), lineWidth: 0.8)
                }

            Text("EVIDENCE AND NOTES")
                .font(.system(size: 9, weight: .bold))
                .tracking(1.3)
                .foregroundStyle(.white.opacity(0.46))
            TextEditor(text: $details)
                .font(.system(size: 13))
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 250, maxHeight: .infinity)
                .background(.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(.white.opacity(0.09), lineWidth: 0.8)
                }

            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = "Title: \(title)\n\n\(details)"
                    Haptics.success()
                } label: {
                    Label("Copy report", systemImage: "doc.on.doc")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                }
                .adaptiveGlassButtonStyle()
                .buttonBorderShape(.capsule)

                if let issueURL {
                    Link(destination: issueURL) {
                        Label("Continue to GitHub", systemImage: "arrow.up.right")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                    }
                    .adaptiveProminentGlassButtonStyle()
                    .buttonBorderShape(.capsule)
                }
            }
            Text("No report is sent automatically. Add context and review the GitHub issue before submitting.")
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.42))
        }
        .padding(20)
        .frame(maxWidth: .infinity, minHeight: 470, maxHeight: .infinity, alignment: .topLeading)
        .background(panelBackground(cornerRadius: 24))
        .softAppear(delay: 0.14, distance: 12)
    }

    private func panelTitle(_ title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
            Text(subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.48))
        }
    }

    private func detectionRow(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 11) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.82))
                .frame(width: 34, height: 34)
                .background(.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white.opacity(0.90))
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.48))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private func panelBackground(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.white.opacity(0.045))
            }
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(.white.opacity(0.105), lineWidth: 0.9)
            }
    }

    private func backgroundCanvas(size: CGSize) -> some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.20, green: 0.34, blue: 0.52).opacity(0.24))
                .frame(width: size.width * 0.58)
                .blur(radius: 105)
                .offset(x: size.width * 0.30, y: -size.height * 0.26)
            Circle()
                .fill(Color(red: 0.30, green: 0.28, blue: 0.48).opacity(0.20))
                .frame(width: size.width * 0.50)
                .blur(radius: 115)
                .offset(x: -size.width * 0.34, y: size.height * 0.32)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func loadDraft() {
        guard let draft = router.autoBugReportDraft else {
            if title.isEmpty {
                title = "BLM bug report"
                details = "Describe what you were doing and what you expected to happen."
            }
            return
        }
        title = draft.title
        details = draft.details
    }
}
