import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var store: ConversationStore
    @EnvironmentObject private var router: AppRouter
    @State private var query = ""
    @State private var renaming: Conversation?
    @State private var renameText = ""
    @State private var pendingDelete: Conversation?

    private var results: [Conversation] { store.search(query) }

    var body: some View {
        NavigationStack {
            Group {
                if store.conversations.isEmpty {
                    emptyState
                        .softAppear(delay: 0.08, distance: 12, scale: 0.97)
                        .transition(BLMTransitions.glass)
                } else if results.isEmpty {
                    ContentUnavailableView.search(text: query)
                        .transition(BLMTransitions.glass)
                } else {
                    List {
                        ForEach(results) { conversation in
                            Button { router.openConversation(conversation.id) } label: {
                                row(conversation)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.white.opacity(0.05))
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) { pendingDelete = conversation } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .swipeActions(edge: .leading) {
                                Button {
                                    renameText = conversation.title
                                    renaming = conversation
                                } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                .tint(Palette.silver)
                            }
                            .contextMenu {
                                Button { renameText = conversation.title; renaming = conversation } label: {
                                    Label("Rename", systemImage: "pencil")
                                }
                                Button(role: .destructive) { pendingDelete = conversation } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .animation(.spring(response: 0.42, dampingFraction: 0.9), value: results.map(\.id))
                    .transition(.opacity)
                }
            }
            .navigationTitle("Library")
            .searchable(text: $query, prompt: "Search titles and messages")
            .alert("Rename conversation", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Title", text: $renameText)
                Button("Save") {
                    if let renaming { store.rename(renaming.id, to: renameText) }
                    renaming = nil
                }
                Button("Cancel", role: .cancel) { renaming = nil }
            }
            .confirmationDialog("Delete this conversation?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let pendingDelete { store.delete(pendingDelete.id) }
                    pendingDelete = nil
                }
            } message: {
                Text("The conversation and its messages are removed from this iPad.")
            }
        }
    }

    private func row(_ conversation: Conversation) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(conversation.title).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Spacer()
                Text(conversation.updatedAt, style: .relative)
                    .font(.system(size: 10)).foregroundStyle(.white.opacity(0.4))
            }
            Text(conversation.preview)
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5)).lineLimit(2)
            Text("\(conversation.messages.count) messages")
                .font(.system(size: 10)).foregroundStyle(.white.opacity(0.35))
        }
        .padding(.vertical, 6)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            AssistantOrb(mode: .idle, size: 90)
            Text("No conversations yet").font(.system(size: 17, weight: .semibold))
            Text("Start a chat and it will be saved here, even after you close the app.")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.45))
                .multilineTextAlignment(.center).frame(maxWidth: 360)
            Button { router.startNewConversation() } label: {
                Label("New conversation", systemImage: "square.and.pencil")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background(.white.opacity(0.1), in: Capsule())
            }
            .buttonStyle(PressableButtonStyle())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
