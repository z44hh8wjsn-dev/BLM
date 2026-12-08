import SwiftUI
import UIKit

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
        NavigationStack {
            Form {
                Section("Automatic screen analysis") {
                    Label("Always-on local Vision audit", systemImage: "eye")
                    Text("BLM checks its visible screen after navigation. When it recognizes clear error text, it opens this report and fills in the detected evidence.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    Text("The screenshot is analyzed locally and is not uploaded or stored. No report is sent without your review.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Section("Report details") {
                    TextField("Title", text: $title, axis: .vertical).lineLimit(1...3)
                    TextEditor(text: $details).frame(minHeight: 230).font(.system(size: 13))
                }
                Section {
                    Button {
                        UIPasteboard.general.string = "Title: \(title)\n\n\(details)"
                    } label: { Label("Copy report", systemImage: "doc.on.doc") }
                    if let issueURL {
                        Link(destination: issueURL) { Label("Continue to GitHub issue", systemImage: "arrow.up.right.square") }
                    }
                } footer: {
                    Text("Review the report before sharing it. Add a screenshot yourself on GitHub if it helps.")
                }
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Report Bugs")
            .onAppear { loadDraft() }
            .onChange(of: router.autoBugReportDraft) { _, _ in loadDraft() }
        }
    }

    private func loadDraft() {
        guard let draft = router.autoBugReportDraft else { return }
        title = draft.title
        details = draft.details
    }
}
