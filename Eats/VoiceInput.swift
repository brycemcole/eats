import AVFoundation
import Foundation
import Speech

@Observable
final class VoiceInput {
    private(set) var isRecording = false
    private(set) var isStarting = false
    var errorMessage: String?

    private var audioEngine: AVAudioEngine?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var prefixText = ""
    private var onUpdate: ((String) -> Void)?
    private var sessionID = UUID()

    func toggle(text: String, onUpdate: @escaping (String) -> Void) async {
        if isRecording || isStarting {
            stop()
            return
        }
        await start(existingText: text, onUpdate: onUpdate)
    }

    func start(existingText: String, onUpdate: @escaping (String) -> Void) async {
        guard !isRecording, !isStarting else { return }
        isStarting = true
        errorMessage = nil
        let currentSession = UUID()
        sessionID = currentSession

        defer {
            if sessionID == currentSession {
                isStarting = false
            }
        }

        let speechAllowed = await requestSpeechAuthorization()
        guard sessionID == currentSession else { return }
        guard speechAllowed else {
            errorMessage = "Allow Speech Recognition in Settings to dictate meals."
            return
        }

        let micAllowed = await AVAudioApplication.requestRecordPermission()
        guard sessionID == currentSession else { return }
        guard micAllowed else {
            errorMessage = "Allow Microphone access in Settings to dictate meals."
            return
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US")),
              recognizer.isAvailable
        else {
            errorMessage = "Speech recognition isn't available right now."
            return
        }

        stop(clearError: false)
        sessionID = currentSession

        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.record, mode: .measurement, options: .duckOthers)
            try audioSession.setActive(true, options: .notifyOthersOnDeactivation)

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let format = inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                try? audioSession.setActive(false, options: .notifyOthersOnDeactivation)
                errorMessage = "Microphone isn't available right now."
                return
            }

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.taskHint = .dictation
            if recognizer.supportsOnDeviceRecognition {
                request.requiresOnDeviceRecognition = true
            }

            Self.installTap(on: inputNode, format: format, request: request)
            engine.prepare()
            try engine.start()

            let trimmedPrefix = existingText.trimmingCharacters(in: .whitespacesAndNewlines)
            prefixText = trimmedPrefix
            self.onUpdate = onUpdate
            audioEngine = engine
            recognitionRequest = request
            isRecording = true

            recognitionTask = Self.startTask(
                recognizer: recognizer,
                request: request
            ) { [weak self] transcript, isFinal, error in
                Task { @MainActor [weak self] in
                    guard let self, self.sessionID == currentSession else { return }
                    if let transcript {
                        let cleaned = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
                        if self.prefixText.isEmpty {
                            self.onUpdate?(cleaned)
                        } else if !cleaned.isEmpty {
                            self.onUpdate?("\(self.prefixText) \(cleaned)")
                        }
                    }
                    if let error {
                        if self.isRecording {
                            self.stop(clearError: false)
                            let nsError = error as NSError
                            // Ignore user cancellation / no-speech stop noise
                            if nsError.code != 216 && nsError.code != 1110 {
                                self.errorMessage = "Couldn't finish transcribing. Try again."
                            }
                        }
                    } else if isFinal {
                        self.stop(clearError: false)
                    }
                }
            }
        } catch {
            stop(clearError: false)
            errorMessage = "Couldn't start voice input. Try again."
        }
    }

    func stop(clearError: Bool = true) {
        sessionID = UUID()
        isStarting = false
        if clearError { errorMessage = nil }

        if let engine = audioEngine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            audioEngine = nil
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        onUpdate = nil

        if isRecording {
            isRecording = false
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    private func requestSpeechAuthorization() async -> Bool {
        let current = SFSpeechRecognizer.authorizationStatus()
        switch current {
        case .authorized:
            return true
        case .denied, .restricted:
            return false
        case .notDetermined:
            return await Self.promptSpeechAuthorization()
        @unknown default:
            return false
        }
    }

    nonisolated private static func promptSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    nonisolated private static func installTap(
        on inputNode: AVAudioNode,
        format: AVAudioFormat,
        request: SFSpeechAudioBufferRecognitionRequest
    ) {
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            request.append(buffer)
        }
    }

    nonisolated private static func startTask(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        handler: @escaping @Sendable (String?, Bool, (any Error)?) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            handler(result?.bestTranscription.formattedString, result?.isFinal ?? false, error)
        }
    }
}
