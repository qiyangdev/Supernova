import OpenAI
import SwiftUI
import SwiftUIIntrospect

struct ConversationDetailView: View {
    let editor: ConversationEditor
    let connection: OpenAIConnection
    let availableModels: [ConversationModel]
    @Binding var currentModel: ConversationModel?
    @Binding var currentFastModeEnabled: Bool
    @Binding var currentThinkingEffort: ModelSpec.ReasoningEffort
    @Binding var isSettingsPresented: Bool

    @State private var editorSelection = AttributedTextSelection()
    @State private var conversationTextView = ConversationTextView()
    @State private var shouldRestoreInputFocus = false

    @FocusState private var isInputFocused: Bool

    private var supportedEfforts: [ModelSpec.ReasoningEffort] {
        currentModel?.supportedReasoningEfforts ?? []
    }

    private var fastModeHelp: Text {
        currentModel?.supportsFastMode == true
            ? Text("Request faster responses at a higher per-token price.")
            : Text("Fast Mode is unavailable for this model.")
    }

    private var sessionConfigButtonsPlacement: ToolbarItemPlacement {
        #if os(macOS)
            .automatic
        #else
            .bottomBar
        #endif
    }

    var body: some View {
        TextEditor(
            text: Binding(
                get: { editor.document },
                set: { editor.updateText(String($0.characters)) }
            ),
            selection: $editorSelection
        )
        .attributedTextFormattingDefinition(AttributeScopes.ConversationFormatting.self)
        #if os(iOS)
            .contentMargins(
                .all,
                EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 12),
                for: .scrollContent
            )
        #endif
        #if os(iOS) || os(visionOS)
            .introspect(.textEditor, on: .iOS(.v26, .v27), .visionOS(.v27)) {
                textView in
                #if os(iOS)
                    textView.textContainer.lineFragmentPadding = 0
                #endif
                conversationTextView.attach(to: textView) {
                    editor.draftStartUTF16Offset
                }
            }
        #elseif os(macOS)
            .introspect(.textEditor, on: .macOS(.v27)) { textView in
                conversationTextView.attach(to: textView) {
                    editor.draftStartUTF16Offset
                }
            }
        #endif
        .focused($isInputFocused)
        .accessibilityIdentifier("conversationEditor")
        #if os(iOS)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if #unavailable(iOS 27.1) {
                    HStack(spacing: 12) {
                        Spacer(minLength: 0)
                        sessionControls
                            .buttonStyle(.glass)
                            .toggleStyle(.button)
                        sendButton
                    }
                    .labelStyle(.iconOnly)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 4)
                    .background(.bar)
                }
            }
        #endif
        .task {
            guard !editor.isResponding else { return }
            editorSelection = AttributedTextSelection(
                insertionPoint: editor.document.endIndex,
                typingAttributes: AttributeContainer()
            )
            isInputFocused = true
        }
        .onChange(of: editor.isWaitingForReply, initial: true) { _, isWaiting in
            conversationTextView.setWaitingForReply(isWaiting)
        }
        .onChange(of: editor.document) { _, _ in
            if editor.isResponding && !editor.isWaitingForReply && editor.followsReplyAtEnd {
                conversationTextView.followReply()
            }
        }
        .onChange(of: editor.retryRequest) { _, position in
            guard let position else { return }
            guard let currentModel else {
                editor.retryRequest = nil
                isSettingsPresented = true
                return
            }
            editor.retry(
                position: position,
                model: currentModel,
                effort: currentThinkingEffort,
                fastMode: currentFastModeEnabled
            )
        }
        .onChange(of: currentModel, initial: true) { _, model in
            guard let model else { return }
            if !model.supportsFastMode { currentFastModeEnabled = false }
            if !supportedEfforts.contains(currentThinkingEffort) {
                currentThinkingEffort = supportedEfforts.contains(.low) ? .low : supportedEfforts.first ?? .none
            }
        }
        .onChange(of: editor.isResponding, initial: true) { _, isResponding in
            if isResponding {
                shouldRestoreInputFocus = isInputFocused
                isInputFocused = false
            }
            conversationTextView.setResponding(isResponding)
            if !isResponding {
                defer { shouldRestoreInputFocus = false }
                guard editor.followsReplyAtEnd else { return }
                editorSelection = AttributedTextSelection(
                    insertionPoint: editor.document.endIndex,
                    typingAttributes: AttributeContainer()
                )
                if shouldRestoreInputFocus, !isSettingsPresented,
                    editor.failure == nil
                {
                    isInputFocused = true
                }
            }
        }
        .alert(
            "Couldn’t send message",
            isPresented: Binding(
                get: { editor.failure != nil },
                set: { if !$0 { editor.failure = nil } }
            )
        ) {
            Button("Open Config") { isSettingsPresented = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("In Config, add an OpenAI API key or connect to an Ollama server.")
        }
        .toolbar {
            ToolbarItem {
                Button {
                    isSettingsPresented = true
                } label: {
                    Label("Config", systemImage: "gearshape")
                }
                .accessibilityIdentifier("configButton")
            }

            #if os(iOS)
                if #available(iOS 27.1, *) {
                    sessionControlsItem.axisBehavior(.verticalPreferred)
                    sendItem
                        .visibilityPriority(.high)
                        .axisBehavior(.verticalPreferred)
                }
            #elseif os(macOS)
                sessionControlsItem
                sendItem.visibilityPriority(.high)
            #else
                sessionControlsItem
                sendItem
            #endif
        }
    }

    private var sessionControlsItem: ToolbarItemGroup<some View> {
        ToolbarItemGroup(placement: sessionConfigButtonsPlacement) {
            sessionControls
        }
    }

    @ViewBuilder
    private var sessionControls: some View {
        if currentModel?.isOllama != true {
            openAIControls
        }
        modelPicker
    }

    @ViewBuilder
    private var openAIControls: some View {
        ContextWindowUsageRing(usage: editor.lastContextUsage)

        Toggle(isOn: $currentFastModeEnabled) {
            Label("Fast Mode", systemImage: "hare")
        }
        .disabled(currentModel?.supportsFastMode != true)
        .help(fastModeHelp)
        .accessibilityHint(fastModeHelp)
        .accessibilityIdentifier("fastMode")

        Menu {
            Picker(
                "Select Thinking Effort",
                selection: $currentThinkingEffort
            ) {
                ForEach(
                    supportedEfforts,
                    id: \.self
                ) {
                    effort in
                    Text(effort.rawValue)
                        .tag(effort)
                }
            }
        } label: {
            let isThinkingEnabled =
                supportedEfforts.contains(currentThinkingEffort) && currentThinkingEffort != .none
            Toggle(
                "Thinking Effort",
                systemImage: "brain",
                isOn: .constant(isThinkingEnabled)
            )
            .allowsHitTesting(false)
        }
        .disabled(supportedEfforts.isEmpty)
        .accessibilityIdentifier("thinkingEffortMenu")
    }

    @ViewBuilder
    private var modelPicker: some View {
        if !availableModels.isEmpty {
            Menu {
                Picker("Select Model", selection: $currentModel) {
                    let openAIModels = availableModels.filter { !$0.isOllama }
                    let ollamaModels = availableModels.filter(\.isOllama)
                    if !openAIModels.isEmpty {
                        Section("OpenAI") {
                            modelOptions(openAIModels)
                        }
                    }
                    if !ollamaModels.isEmpty {
                        Section("Ollama") {
                            modelOptions(ollamaModels)
                        }
                    }
                }
            } label: {
                Label("Select Model", systemImage: "cpu")
                if let currentModel {
                    Text(currentModel.name)
                }
            }
            .accessibilityValue(currentModel.map { Text($0.name) } ?? Text("No Model Selected"))
            .accessibilityIdentifier("modelPicker")
        } else {
            Button("No Model Available", systemImage: "cpu") {
                isSettingsPresented = true
            }
            .help("Open Config to check your connections and available models.")
            .accessibilityIdentifier("modelPicker")
        }
    }

    private func modelOptions(_ models: [ConversationModel]) -> some View {
        ForEach(models, id: \.self) { model in
            Text(model.name)
                .tag(model)
        }
    }

    private var sendItem: ToolbarItem<(), some View> {
        ToolbarItem(placement: sessionConfigButtonsPlacement) {
            sendButton
        }
    }

    private var sendButton: some View {
        let isResponding = editor.isResponding

        return ZStack {
            Button(role: .confirm) {
                if isResponding {
                    editor.stop()
                } else if let currentModel {
                    editor.send(
                        model: currentModel,
                        effort: currentThinkingEffort,
                        fastMode: currentFastModeEnabled
                    )
                } else if connection.status == .missingKey {
                    editor.failure = .missingAPIKey
                } else {
                    isSettingsPresented = true
                }
            } label: {
                Image(systemName: isResponding ? "stop.fill" : "paperplane")
                    .contentTransition(.symbolEffect(.replace))
                    .animation(.default, value: isResponding)
            }
            #if os(visionOS)
                .buttonStyle(.borderedProminent)
            #else
                .buttonStyle(.glassProminent)
            #endif
            .buttonBorderShape(.circle)
            .controlSize(.large)
            .tint(isResponding ? .red : nil)
            .disabled(!isResponding && !editor.canSend)
            .accessibilityLabel(isResponding ? "Stop" : "Send")
            .accessibilityIdentifier("sendConversationMessage")
        }
    }
}

private struct ContextWindowUsageRing: View {
    let usage: ContextWindowUsage?

    private var usageDescription: Text {
        guard let usage else { return Text("No reported usage") }
        let tokens = usage.totalTokens.formatted()
        guard let limit = usage.model.contextWindowSize,
              let fraction = usage.fraction
        else {
            return Text("\(tokens) tokens, \(usage.model). Context window unavailable.")
        }
        let percent = fraction.formatted(.percent.precision(.fractionLength(0...2)))
        return Text("\(percent), \(tokens) of \(limit.formatted()) tokens, \(usage.model)")
    }

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(.secondary, lineWidth: 1.5)

            Circle()
                .inset(by: 0.75)
                .trim(from: 0, to: min(max(usage?.fraction ?? 0, 0), 1))
                .stroke(
                    .primary,
                    style: StrokeStyle(lineWidth: 1.5, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 20, height: 20)
        .accessibilityElement(children: .ignore)
        .help(Text("Last reported context usage\n\(usageDescription)"))
        .accessibilityLabel("Last reported context usage")
        .accessibilityValue(usageDescription)
        .accessibilityIdentifier("contextWindowUsage")
    }
}
