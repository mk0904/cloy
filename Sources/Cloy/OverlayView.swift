import AppKit
import SwiftUI

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

struct WindowDragHandle: NSViewRepresentable {
    func makeNSView(context: Context) -> DraggableHeaderView {
        DraggableHeaderView()
    }

    func updateNSView(_ nsView: DraggableHeaderView, context: Context) {}
}

struct OverlayView: View {
    @ObservedObject var vm: CloyViewModel
    let onHide: () -> Void
    let onQuit: () -> Void
    let onFocusInput: () -> Void

    @FocusState private var isInputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            headerBar

            if let notice = vm.inlineNotice {
                noticeBanner(notice)
            }

            if vm.showSettings {
                settingsView
            } else {
                chatArea
                inputBar
            }
        }
        .background(
            ZStack {
                VisualEffectBackground()
                Color.black.opacity(0.48)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
        .opacity(vm.config.windowOpacity)
        .preferredColorScheme(.dark)
    }

    private var headerBar: some View {
        ZStack {
            WindowDragHandle()

            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 7, height: 7)
                    Text("Cloy")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.92))
                }
                .allowsHitTesting(false)

                Spacer()

                HStack(spacing: 4) {
                    compactAction(
                        icon: "camera.viewfinder",
                        label: "Screen",
                        isActive: false
                    ) {
                        vm.captureScreenAndAsk()
                    }

                    compactAction(
                        icon: vm.isRecordingAudio ? "stop.fill" : "mic.fill",
                        label: vm.isRecordingAudio ? "Stop" : (vm.isTranscribing ? "…" : "Voice"),
                        isActive: vm.isRecordingAudio
                    ) {
                        vm.toggleAudioRecording()
                    }

                    compactAction(
                        icon: "doc.on.clipboard",
                        label: "Clip",
                        isActive: false
                    ) {
                        vm.askClipboard()
                    }
                }

                Divider()
                    .frame(height: 12)
                    .overlay(Color.white.opacity(0.15))
                    .padding(.horizontal, 2)

                HStack(spacing: 10) {
                    if !vm.messages.isEmpty {
                        iconButton("trash") {
                            vm.clearConversation()
                        }
                    }

                    iconButton(vm.showSettings ? "xmark" : "gearshape") {
                        withAnimation(.easeOut(duration: 0.15)) {
                            vm.showSettings.toggle()
                        }
                    }

                    iconButton("eye.slash") {
                        onHide()
                    }

                    iconButton("power") {
                        onQuit()
                    }
                }
            }
            .padding(.horizontal, 14)
        }
        .frame(height: 38)
        .background(Color.white.opacity(0.03))
    }

    private var statusColor: Color {
        if vm.isRecordingAudio { return .red }
        if vm.isStreaming || vm.isTranscribing { return .orange }
        return .green
    }

    private func compactAction(
        icon: String,
        label: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10, weight: .semibold))
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
            }
            .foregroundStyle(isActive ? .red : .white.opacity(0.88))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(isActive ? Color.red.opacity(0.18) : Color.white.opacity(0.08))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func iconButton(_ systemName: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.62))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func noticeBanner(_ text: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.yellow.opacity(0.9))
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.92))
                .lineLimit(2)
            Spacer()
            Button {
                vm.inlineNotice = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white.opacity(0.5))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Color.yellow.opacity(0.12))
    }

    private var chatArea: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if vm.messages.isEmpty {
                    emptyState
                } else {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(vm.messages) { msg in
                            messageRow(msg)
                                .id(msg.id)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            .onChange(of: vm.messages.last?.content) { _, _ in
                if let lastID = vm.messages.last?.id {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer(minLength: 12)

            Text("Ready when you are.")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.92))

            Text("Hidden from screen sharing, Dock, and Menu Bar. Drag the top bar to move.")
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)

            LazyVGrid(
                columns: [GridItem(.flexible()), GridItem(.flexible())],
                alignment: .leading,
                spacing: 8
            ) {
                shortcutChip("⌘ \\", "Toggle")
                shortcutChip("⌘ ⇧ S", "Screen")
                shortcutChip("⌘ ⇧ A", "Voice")
                shortcutChip("⌘ ⇧ C", "Clipboard")
                shortcutChip("⌘ ⇧ X", "Panic Hide")
                shortcutChip("⌘ ⇧ Q", "Quit")
            }
            .padding(.top, 4)

            Spacer(minLength: 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
    }

    private func shortcutChip(_ keys: String, _ desc: String) -> some View {
        HStack(spacing: 6) {
            Text(keys)
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundStyle(.white.opacity(0.88))
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Color.white.opacity(0.09))
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text(desc)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func messageRow(_ msg: ChatMessage) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(msg.role == .user ? "You" : "Groq")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(msg.role == .user ? .cyan.opacity(0.85) : .green.opacity(0.85))

                if msg.hasImage {
                    Image(systemName: "photo")
                        .font(.system(size: 9))
                        .foregroundStyle(.white.opacity(0.45))
                }

                Spacer()

                if msg.role == .assistant && !msg.content.isEmpty {
                    Button {
                        vm.copyMessage(msg)
                    } label: {
                        Image(systemName: vm.copiedMessageID == msg.id ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 10))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .buttonStyle(.plain)
                }
            }

            if msg.role == .assistant {
                MarkdownMessageView(text: msg.content.isEmpty ? "…" : msg.content)
            } else {
                Text(msg.content)
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(.white.opacity(0.94))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(msg.role == .user ? Color.white.opacity(0.07) : Color.white.opacity(0.035))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var inputBar: some View {
        HStack(spacing: 8) {
            TextField("Ask anything…", text: $vm.inputText)
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .foregroundStyle(.white)
                .focused($isInputFocused)
                .onTapGesture {
                    onFocusInput()
                    isInputFocused = true
                }
                .onSubmit {
                    vm.sendCurrentInput()
                }

            if vm.isStreaming {
                Button {
                    vm.stopStreaming()
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.red.opacity(0.9))
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    vm.sendCurrentInput()
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(vm.inputText.isEmpty ? .white.opacity(0.25) : .white.opacity(0.92))
                }
                .buttonStyle(.plain)
                .disabled(vm.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.white.opacity(0.1), lineWidth: 0.75)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 12)
        .padding(.top, 4)
    }

    private var settingsView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Groq API Key")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    SecureField("gsk_...", text: $vm.config.apiKey)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12))
                        .onTapGesture { onFocusInput() }
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Text Model")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                        Picker("", selection: $vm.config.textModel) {
                            ForEach(CloyConfig.availableTextModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Vision Model")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                        Picker("", selection: $vm.config.visionModel) {
                            ForEach(CloyConfig.availableVisionModels, id: \.self) { model in
                                Text(model).tag(model)
                            }
                        }
                        .labelsHidden()
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("System Prompt")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    TextEditor(text: $vm.config.systemPrompt)
                        .font(.system(size: 11))
                        .frame(height: 62)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(Color.white.opacity(0.07))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .onTapGesture { onFocusInput() }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Opacity: \(Int(vm.config.windowOpacity * 100))%")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.7))
                    Slider(value: $vm.config.windowOpacity, in: 0.45...1.0)
                }

                HStack(spacing: 8) {
                    Button("Save") {
                        vm.saveConfig()
                        vm.showSettings = false
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)

                    Button("Screen Access") {
                        ScreenCaptureManager.requestPermissionFromSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Mic Access") {
                        AudioCaptureManager.requestMicPermissionFromSettings()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button("Reset Prompt") {
                        vm.config.systemPrompt = CloyConfig.defaultSystemPrompt
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(14)
        }
    }
}
