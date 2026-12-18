import AuthenticationServices
import SwiftUI

struct SettingsView: View {
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @AppStorage("chatgptModel") private var model = ChatGPTClient.defaultModel
    @State private var models: [CodexModel] = []
    @State private var showingSignIn = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if account.isSignedIn {
                        LabeledContent("Signed in", value: account.displayName)
                        Picker("Model", selection: Binding(get: { model }, set: { newValue in
                            model = newValue
                            UserDefaults.standard.set(true, forKey: ModelResolver.userChosenKey)
                            UserDefaults.standard.set(newValue, forKey: ModelResolver.validatedKey)
                        })) {
                            if !models.contains(where: { $0.slug == model }) {
                                Text(model).tag(model)
                            }
                            ForEach(models) { Text($0.name).tag($0.slug) }
                        }
                        Button("Sign Out", role: .destructive) { account.signOut() }
                    } else {
                        Button("Sign in with ChatGPT") { showingSignIn = true }
                    }
                } header: {
                    Text("ChatGPT")
                } footer: {
                    Text("What you type, plus your recent food entries, is sent to ChatGPT to look up nutrition.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            .sheet(isPresented: $showingSignIn) { ChatGPTSignInView() }
            .task(id: account.isSignedIn) {
                guard account.isSignedIn else { models = []; return }
                model = await ModelResolver.resolve(account: account, current: model)
                models = (try? await ChatGPTClient(account: account).models()) ?? []
            }
        }
    }
}

struct ChatGPTSignInView: View {
    @Environment(ChatGPTAccount.self) private var account
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @Environment(\.openURL) private var openURL

    @State private var deviceCode: DeviceCode?
    @State private var codeError: String?
    @State private var pollTask: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                Spacer(minLength: 0)
                Image(systemName: "fork.knife")
                    .font(.system(size: 52, weight: .medium))
                    .foregroundStyle(.tint)
                    .frame(width: 104, height: 104)
                    .glassEffect(.regular.tint(.accentColor.opacity(0.15)), in: .circle)
                VStack(spacing: 8) {
                    Text("Connect ChatGPT")
                        .font(.title.bold())
                    Text("Say what you ate and get its nutrition looked up, using your ChatGPT plan.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                if let deviceCode {
                    codeCard(deviceCode)
                }
                if let error = codeError ?? account.lastError {
                    Text(error)
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                }
                Spacer(minLength: 0)
                VStack(spacing: 12) {
                    Button {
                        Task {
                            await account.signInWithBrowser(using: webAuthenticationSession)
                            if account.isSignedIn { dismiss() }
                        }
                    } label: {
                        Group {
                            if account.isSignedIn || (account.isSigningIn && deviceCode == nil) {
                                ProgressView()
                            } else {
                                Text("Continue with ChatGPT")
                            }
                        }
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    .disabled(account.isSigningIn)

                    if deviceCode == nil {
                        Button("Use a Code Instead") { startDeviceCode() }
                            .buttonStyle(.glass)
                            .controlSize(.large)
                            .disabled(account.isSigningIn)
                    }
                }
            }
            .padding(24)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        pollTask?.cancel()
                        dismiss()
                    }
                }
            }
        }
        .onDisappear { pollTask?.cancel() }
        .onChange(of: account.isSignedIn) { _, signedIn in if signedIn { dismiss() } }
    }

    private func codeCard(_ code: DeviceCode) -> some View {
        VStack(spacing: 12) {
            Text("Enter this code at ChatGPT")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(code.userCode)
                .font(.system(.largeTitle, design: .monospaced).weight(.semibold))
                .textSelection(.enabled)
            HStack(spacing: 10) {
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = code.userCode }
                    .buttonStyle(.glass)
                Button("Open ChatGPT", systemImage: "arrow.up.forward.app") {
                    UIPasteboard.general.string = code.userCode
                    openURL(OpenAIAuth.deviceVerificationURL)
                }
                .buttonStyle(.glass)
            }
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Waiting for approval…").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(.background.secondary, in: .rect(cornerRadius: 24, style: .continuous))
    }

    private func startDeviceCode() {
        codeError = nil
        pollTask?.cancel()
        pollTask = Task {
            do {
                let code = try await account.requestDeviceCode()
                withAnimation(.easeOut(duration: 0.25)) { deviceCode = code }
                try await account.completeDeviceCode(code)
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                codeError = error.localizedDescription
                deviceCode = nil
            }
        }
    }
}
