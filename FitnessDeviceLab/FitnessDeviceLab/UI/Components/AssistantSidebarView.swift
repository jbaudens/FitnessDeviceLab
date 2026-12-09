import SwiftUI

struct AssistantSidebarView: View {
    @Bindable var coordinator: WorkoutAssistantCoordinator
    let settings: SettingsProvider
    
    @State private var inputText: String = ""
    
    private let starterPrompts: [String] = [
        "Build a 45m Zone 2 endurance ride",
        "Create 4×8m Threshold intervals",
        "Add a 10m progressive warmup",
        "Make work intervals 5% harder"
    ]
    
    private var visibleMessages: [AIChatMessage] {
        coordinator.messages.filter { $0.role != .system }
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Label("Cycling Coach", systemImage: "sparkles")
                    .font(.headline)
                Spacer()
                Button {
                    coordinator.clearChat()
                } label: {
                    Image(systemName: "trash")
                        .foregroundColor(.secondary)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Clear Chat")
                .accessibilityLabel("Clear Chat History")
            }
            .padding(.horizontal)
            .padding(.vertical, 6)
            .background(Color.secondary.opacity(0.05))
            
            // Chat Feed
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if visibleMessages.isEmpty && !coordinator.isGenerating {
                            starterPromptsView
                        }
                        
                        ForEach(visibleMessages) { message in
                            if !message.content.isEmpty || message.role == .tool || message.toolCalls != nil {
                                MessageBubble(message: message)
                                    .id(message.id)
                            }
                        }
                        
                        if coordinator.isGenerating {
                            HStack {
                                ProgressView()
                                    .scaleEffect(0.8)
                                Text("Coach is thinking...")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal)
                            .id("loading")
                        }
                        
                        if let error = coordinator.errorMessage {
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                                .padding()
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.1)))
                                .padding(.horizontal)
                                .contextMenu {
                                    Button {
                                        copyToClipboard(error)
                                    } label: {
                                        Label("Copy Error", systemImage: "doc.on.doc")
                                    }
                                }
                        }
                    }
                    .padding(.vertical)
                }
                .onChange(of: coordinator.messages.count) {
                    withAnimation {
                        if let last = coordinator.messages.last {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
                .onChange(of: coordinator.isGenerating) { _, generating in
                    if generating {
                        withAnimation {
                            proxy.scrollTo("loading", anchor: .bottom)
                        }
                    }
                }
            }
            
            // Input Area
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    TextField("Ask the coach...", text: $inputText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { sendMessage() }
                    
                    Button {
                        sendMessage()
                    } label: {
                        Image(systemName: "arrow.up.circle.fill")
                            .font(.title2)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || coordinator.isGenerating)
                    .accessibilityLabel("Send Message")
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .background(Color.secondary.opacity(0.05))
        }
    }
    
    private var starterPromptsView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Try asking your coach:")
                .font(.caption.weight(.bold))
                .foregroundColor(.secondary)
            
            ForEach(starterPrompts, id: \.self) { prompt in
                Button {
                    sendPrompt(prompt)
                } label: {
                    HStack {
                        Image(systemName: "sparkles")
                            .font(.caption)
                            .foregroundColor(.blue)
                        Text(prompt)
                            .font(.subheadline)
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.blue.opacity(0.08))
                    .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
    }
    
    private func sendMessage() {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !coordinator.isGenerating else { return }
        inputText = ""
        sendPrompt(text)
    }
    
    private func sendPrompt(_ text: String) {
        guard !coordinator.isGenerating else { return }
        Task {
            await coordinator.sendUserMessage(text)
        }
    }
}

fileprivate func copyToClipboard(_ text: String) {
    #if os(iOS)
    UIPasteboard.general.string = text
    #elseif os(macOS)
    let pasteboard = NSPasteboard.general
    pasteboard.declareTypes([.string], owner: nil)
    pasteboard.setString(text, forType: .string)
    #endif
}

struct MessageBubble: View {
    let message: AIChatMessage
    
    var body: some View {
        HStack {
            if message.role == .user { Spacer() }
            
            VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 4) {
                if message.role == .tool {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.green)
                        Text(message.content.isEmpty || message.content == "OK" ? "Workout updated" : message.content)
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(Capsule())
                } else if !message.content.isEmpty {
                    Text(message.content)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 16)
                                .fill(message.role == .user ? Color.blue : Color.secondary.opacity(0.1))
                        )
                        .foregroundColor(message.role == .user ? .white : .primary)
                        .contextMenu {
                            Button {
                                copyToClipboard(message.content)
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                            }
                        }
                }
            }
            
            if message.role != .user { Spacer() }
        }
        .padding(.horizontal)
    }
}
