import AVFoundation
import AppKit
import CoreIslandKit
import Speech

@MainActor
final class CoreVoiceSession: NSObject, NSSpeechSynthesizerDelegate {
    var onTranscript: ((String, Bool) -> Void)?
    var onFailure: ((String) -> Void)?
    var onEndOfUtterance: (() -> Void)?
    var onEndpointDetected: ((TimeInterval) -> Void)?
    var onSpeechStarted: (() -> Void)?
    var onSpeechFinished: (() -> Void)?
    var onSpeechSignal: ((CoreSpeechSignal) -> Void)?

    private let audioEngine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale.current)
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var speechSynthesizer: NSSpeechSynthesizer?
    private var speechQueue = CoreSpeechQueue()
    private let mediaPlaybackDucker = MediaPlaybackDucker()
    private var speechSignalDecayTask: Task<Void, Never>?
    private var phonemeSequence = 0
    private var automaticEndpointing = false
    private var endpointDetector = VoiceEndpointDetector()
    private var transcriptAccumulator = VoiceTranscriptAccumulator()
    private var recognitionGeneration = 0
    private var recognitionSegmentGeneration = 0
    private var recognitionRolloverTask: Task<Void, Never>?
    // NotificationCenter's observer token is Objective-C and not Sendable.
    // `deinit` is nonisolated in Swift 6, so keep only this opaque lifetime
    // token outside actor checking; all voice-state mutation remains MainActor.
    nonisolated(unsafe) private var audioConfigurationObserver: NSObjectProtocol?
    private var captureActive = false
    private var tapInstalled = false
    private var recoveringAudioConfiguration = false
    private(set) var isBargeInMonitoring = false

    /// Stay below the practical lifetime of one Apple recognition task while
    /// preserving a single user turn across task boundaries.
    private static let recognitionSegmentDuration: Duration = .seconds(45)

    var isListening: Bool { audioEngine.isRunning }

    /// Hands-free is a user-facing promise, while `voiceState` is only UI
    /// state. This is the authoritative runtime proof that the microphone tap
    /// and engine are both alive for the current recognition generation.
    var isCapturingAudio: Bool {
        captureActive && audioEngine.isRunning && tapInstalled
    }

    override init() {
        super.init()
        audioConfigurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.recoverAfterAudioConfigurationChange()
            }
        }
    }

    deinit {
        if let audioConfigurationObserver {
            NotificationCenter.default.removeObserver(audioConfigurationObserver)
        }
    }

    func requestAuthorization() async -> Bool {
        let speechAuthorized = await Self.ensureSpeechAuthorization()
        guard speechAuthorized else { return false }
        return await Self.ensureMicrophoneAuthorization()
    }

    private nonisolated static func ensureSpeechAuthorization() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            return true
        case .notDetermined:
            return await requestSpeechAuthorization()
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    private nonisolated static func ensureMicrophoneAuthorization() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    /// Speech invokes its authorization callback on a private TCC queue. Keep
    /// that callback outside this type's MainActor isolation; resuming the
    /// continuation safely hops the awaiting caller back to its executor.
    private nonisolated static func requestSpeechAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    func start(
        automaticEndpointing: Bool = true,
        preservingSpeech: Bool = false,
        voiceProcessing: Bool = false
    ) throws {
        if preservingSpeech {
            stopListening()
        } else {
            stop()
        }
        guard let recognizer, recognizer.isAvailable else {
            throw VoiceSessionError.recognizerUnavailable
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request
        self.automaticEndpointing = automaticEndpointing
        endpointDetector.reset()
        transcriptAccumulator.reset()
        recognitionGeneration &+= 1
        let generation = recognitionGeneration
        recognitionSegmentGeneration &+= 1
        let segmentGeneration = recognitionSegmentGeneration

        let input = audioEngine.inputNode
        if voiceProcessing, !input.isVoiceProcessingEnabled {
            try input.setVoiceProcessingEnabled(true)
        }
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw VoiceSessionError.microphoneUnavailable
        }
        Self.installAudioTap(
            on: input,
            format: format,
            request: request,
            session: self,
            generation: generation
        )
        tapInstalled = true
        recognitionTask = Self.makeRecognitionTask(
            recognizer: recognizer,
            request: request,
            session: self,
            generation: generation,
            segmentGeneration: segmentGeneration
        )

        audioEngine.prepare()
        do {
            try audioEngine.start()
        } catch {
            stopListening()
            throw error
        }
        captureActive = true
        isBargeInMonitoring = preservingSpeech
        scheduleRecognitionRollover(generation: generation)
        NSLog("Core microphone capture started (generation=%d)", generation)
    }

    func startBargeInMonitoring() throws {
        try start(
            automaticEndpointing: true,
            preservingSpeech: true,
            voiceProcessing: true
        )
    }

    func promoteBargeInToUserCapture() {
        isBargeInMonitoring = false
    }

    /// AVAudioEngine invokes taps on its realtime audio queue. Defining the
    /// closure in a nonisolated context prevents Swift 6 from attaching this
    /// class's MainActor executor to that realtime callback.
    private nonisolated static func installAudioTap(
        on input: AVAudioInputNode,
        format: AVAudioFormat,
        request: SFSpeechAudioBufferRecognitionRequest,
        session: CoreVoiceSession,
        generation: Int
    ) {
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { [weak request, weak session] buffer, _ in
            request?.append(buffer)
            let analysis = Self.audioAnalysis(for: buffer)
            Task { @MainActor [weak session] in
                session?.handleAudioAnalysis(analysis, generation: generation)
            }
        }
    }

    private nonisolated struct AudioAnalysis: Sendable {
        let powerDB: Float
        let signal: CoreSpeechSignal
    }

    private nonisolated static func audioAnalysis(for buffer: AVAudioPCMBuffer) -> AudioAnalysis {
        guard let channel = buffer.floatChannelData?.pointee else {
            return AudioAnalysis(powerDB: -80, signal: .resting)
        }
        let count = Int(buffer.frameLength)
        guard count > 0 else {
            return AudioAnalysis(powerDB: -80, signal: .resting)
        }
        var sum: Float = 0
        for index in 0..<count {
            let sample = channel[index]
            sum += sample * sample
        }
        let rms = sqrt(sum / Float(count))
        return AudioAnalysis(
            powerDB: max(-80, 20 * log10(max(rms, 0.0001))),
            signal: .microphone(
                samples: channel,
                count: count,
                sampleRate: buffer.format.sampleRate
            )
        )
    }

    /// Speech also delivers recognition results on a private queue. Extract
    /// values there, then make the actor hop explicit before touching UI state.
    private nonisolated static func makeRecognitionTask(
        recognizer: SFSpeechRecognizer,
        request: SFSpeechAudioBufferRecognitionRequest,
        session: CoreVoiceSession,
        generation: Int,
        segmentGeneration: Int
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { [weak session] result, error in
            let transcript = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failure = error?.localizedDescription
            Task { @MainActor [weak session] in
                session?.handleRecognition(
                    transcript: transcript,
                    isFinal: isFinal,
                    failure: failure,
                    generation: generation,
                    segmentGeneration: segmentGeneration
                )
            }
        }
    }

    private func handleRecognition(
        transcript: String?,
        isFinal: Bool,
        failure: String?,
        generation: Int,
        segmentGeneration: Int
    ) {
        guard generation == recognitionGeneration,
              segmentGeneration == recognitionSegmentGeneration
        else { return }
        if let transcript, !transcript.isEmpty {
            let combinedTranscript = transcriptAccumulator.update(transcript)
            endpointDetector.noteTranscript(combinedTranscript, at: ProcessInfo.processInfo.systemUptime)
            onTranscript?(
                combinedTranscript,
                CoreInputCommit.shouldCommitRecognitionFinal(
                    isFinal: isFinal,
                    captureActive: captureActive
                )
            )
        }
        // Recognition-task finality is an implementation boundary, not a user
        // turn boundary. If Apple closes a task while capture remains active,
        // preserve the accumulated utterance and continue with a fresh segment.
        if isFinal, captureActive {
            rollRecognitionSegment(generation: generation)
            return
        }
        if let failure, !isFinal {
            // The audio engine can remain alive after Apple's recognition
            // task has failed. Leaving capture marked active makes the
            // hands-free watchdog believe the microphone is healthy even
            // though no future transcript can arrive. Tear down the dead
            // recognition generation so the single hands-free path can
            // establish a fresh session.
            NSLog(
                "Core speech recognition failed (generation=%d): %@",
                generation,
                failure
            )
            stopListening()
            onFailure?(failure)
        }
    }

    private func handleAudioAnalysis(_ analysis: AudioAnalysis, generation: Int) {
        guard generation == recognitionGeneration else { return }
        guard audioEngine.isRunning else { return }
        if !isBargeInMonitoring {
            onSpeechSignal?(analysis.signal)
        }
        // Core's speaker output and room noise must never close the duplex
        // monitor. Once a real interruption is accepted, normal endpointing
        // resumes through `promoteBargeInToUserCapture()`.
        guard automaticEndpointing, audioEngine.isRunning, !isBargeInMonitoring else { return }
        guard endpointDetector.observe(
            powerDB: analysis.powerDB,
            at: ProcessInfo.processInfo.systemUptime
        ) else { return }
        if let silenceDuration = endpointDetector.lastEndpointSilenceDuration {
            onEndpointDetected?(silenceDuration)
        }
        finish()
        onEndOfUtterance?()
    }

    func finish() {
        guard captureActive else { return }
        captureActive = false
        isBargeInMonitoring = false
        onSpeechSignal?(.resting)
        recognitionRolloverTask?.cancel()
        recognitionRolloverTask = nil
        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        NSLog("Core microphone capture finished")
    }

    func stop() {
        stopListening()
        stopSpeaking()
    }

    func interruptSpeech() {
        stopSpeaking()
    }

    private func stopSpeaking() {
        speechSignalDecayTask?.cancel()
        speechSignalDecayTask = nil
        onSpeechSignal?(.resting)
        speechSynthesizer?.delegate = nil
        speechSynthesizer?.stopSpeaking()
        speechSynthesizer = nil
        speechQueue.interrupt()
        mediaPlaybackDucker.restore()
    }

    /// Collapse and focus changes should end microphone capture without
    /// interrupting Core's spoken response.
    func stopListening() {
        // Recognition callbacks can arrive after cancel/endAudio. Invalidate
        // the exact capture generation before touching the engine so an old
        // final or partial result can never repopulate a freshly-cleared turn.
        recognitionGeneration &+= 1
        recognitionSegmentGeneration &+= 1
        recognitionRolloverTask?.cancel()
        recognitionRolloverTask = nil
        captureActive = false
        isBargeInMonitoring = false
        onSpeechSignal?(.resting)
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        recognitionTask?.cancel()
        recognitionTask = nil
        request = nil
        automaticEndpointing = false
        transcriptAccumulator.reset()
        NSLog("Core microphone capture stopped")
    }

    private func scheduleRecognitionRollover(generation: Int) {
        recognitionRolloverTask?.cancel()
        recognitionRolloverTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.recognitionSegmentDuration)
            guard !Task.isCancelled,
                  let self,
                  self.recognitionGeneration == generation,
                  self.audioEngine.isRunning
            else { return }
            self.rollRecognitionSegment(generation: generation)
        }
    }

    private func rollRecognitionSegment(generation: Int) {
        guard recognitionGeneration == generation, captureActive, audioEngine.isRunning else { return }

        _ = transcriptAccumulator.rollover()
        recognitionSegmentGeneration &+= 1
        let segmentGeneration = recognitionSegmentGeneration

        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        recognitionTask?.cancel()

        guard let recognizer, recognizer.isAvailable else {
            stopListening()
            onFailure?(VoiceSessionError.recognizerUnavailable.localizedDescription)
            return
        }

        let nextRequest = SFSpeechAudioBufferRecognitionRequest()
        nextRequest.shouldReportPartialResults = true
        nextRequest.addsPunctuation = true
        nextRequest.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request = nextRequest

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            stopListening()
            onFailure?(VoiceSessionError.microphoneUnavailable.localizedDescription)
            return
        }

        Self.installAudioTap(
            on: input,
            format: format,
            request: nextRequest,
            session: self,
            generation: generation
        )
        tapInstalled = true
        recognitionTask = Self.makeRecognitionTask(
            recognizer: recognizer,
            request: nextRequest,
            session: self,
            generation: generation,
            segmentGeneration: segmentGeneration
        )
        scheduleRecognitionRollover(generation: generation)
    }

    /// AirPods and default-device changes can invalidate the input node while
    /// a turn is open. Rebuild the recognizer segment in place, preserving the
    /// accumulated utterance and the original turn boundary.
    private func recoverAfterAudioConfigurationChange() {
        guard captureActive, !recoveringAudioConfiguration else { return }
        recoveringAudioConfiguration = true
        defer { recoveringAudioConfiguration = false }

        let generation = recognitionGeneration
        _ = transcriptAccumulator.rollover()
        recognitionSegmentGeneration &+= 1
        let segmentGeneration = recognitionSegmentGeneration
        recognitionRolloverTask?.cancel()
        recognitionRolloverTask = nil

        if audioEngine.isRunning { audioEngine.stop() }
        if tapInstalled {
            audioEngine.inputNode.removeTap(onBus: 0)
            tapInstalled = false
        }
        request?.endAudio()
        recognitionTask?.cancel()
        audioEngine.reset()

        guard let recognizer, recognizer.isAvailable else {
            stopListening()
            onFailure?(VoiceSessionError.recognizerUnavailable.localizedDescription)
            return
        }

        let nextRequest = SFSpeechAudioBufferRecognitionRequest()
        nextRequest.shouldReportPartialResults = true
        nextRequest.addsPunctuation = true
        nextRequest.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request = nextRequest

        let input = audioEngine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            stopListening()
            onFailure?(VoiceSessionError.microphoneUnavailable.localizedDescription)
            return
        }

        Self.installAudioTap(
            on: input,
            format: format,
            request: nextRequest,
            session: self,
            generation: generation
        )
        tapInstalled = true
        recognitionTask = Self.makeRecognitionTask(
            recognizer: recognizer,
            request: nextRequest,
            session: self,
            generation: generation,
            segmentGeneration: segmentGeneration
        )

        audioEngine.prepare()
        do {
            try audioEngine.start()
            scheduleRecognitionRollover(generation: generation)
        } catch {
            stopListening()
            onFailure?("Audio input changed and could not be resumed: \(error.localizedDescription)")
        }
    }

    func speak(_ text: String) {
        beginSpeechStream()
        enqueueSpeech(text)
        finishSpeechStream()
    }

    func beginSpeechStream() {
        stopSpeaking()
        speechQueue.begin()
    }

    func enqueueSpeech(_ text: String) {
        let output = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !output.isEmpty else { return }
        perform(speechQueue.enqueue(output))
    }

    func finishSpeechStream() {
        perform(speechQueue.finishInput())
    }

    private func startSpeechChunk(_ text: String) {
        guard speechSynthesizer == nil else { return }
        guard let synthesizer = NSSpeechSynthesizer(voice: nil) else {
            speechQueue.interrupt()
            mediaPlaybackDucker.restore()
            onFailure?("The macOS system voice is unavailable.")
            return
        }

        // `say` uses the macOS Speech Synthesis Manager. Its direct AppKit
        // wrapper is NSSpeechSynthesizer—not AVSpeechSynthesizer. Passing nil
        // selects the same system-default voice as an unqualified `say` call.
        synthesizer.rate = CoreSystemVoice.wordsPerMinute
        synthesizer.volume = 1.0
        synthesizer.delegate = self
        speechSynthesizer = synthesizer
        phonemeSequence = 0
        onSpeechSignal?(.starting)
        mediaPlaybackDucker.begin()
        guard synthesizer.startSpeaking(text) else {
            speechSynthesizer = nil
            speechQueue.interrupt()
            mediaPlaybackDucker.restore()
            onFailure?("The macOS system voice could not start speaking.")
            return
        }
        onSpeechStarted?()
    }

    private func perform(_ action: CoreSpeechQueue.Action) {
        switch action {
        case .none: break
        case .speak(let text): startSpeechChunk(text)
        case .finished:
            mediaPlaybackDucker.restore()
            onSpeechFinished?()
        }
    }

    func speechSynthesizer(
        _ sender: NSSpeechSynthesizer,
        didFinishSpeaking finishedSpeaking: Bool
    ) {
        guard sender === speechSynthesizer else { return }
        speechSignalDecayTask?.cancel()
        onSpeechSignal?(.resting)
        sender.delegate = nil
        speechSynthesizer = nil
        guard finishedSpeaking else {
            speechQueue.interrupt()
            mediaPlaybackDucker.restore()
            onFailure?("The macOS system voice stopped before the response finished.")
            return
        }
        perform(speechQueue.speechDidFinish())
    }

    func speechSynthesizer(
        _ sender: NSSpeechSynthesizer,
        willSpeakPhoneme phonemeOpcode: Int16
    ) {
        guard sender === speechSynthesizer else { return }
        phonemeSequence += 1
        onSpeechSignal?(.phoneme(opcode: phonemeOpcode, sequence: phonemeSequence))
        speechSignalDecayTask?.cancel()
        speechSignalDecayTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(105))
            guard !Task.isCancelled else { return }
            self?.onSpeechSignal?(.resting)
        }
    }

    func speechSynthesizer(
        _ sender: NSSpeechSynthesizer,
        willSpeakWord characterRange: NSRange,
        of string: String
    ) {
        guard sender === speechSynthesizer,
              let range = Range(characterRange, in: string)
        else { return }
        phonemeSequence += 1
        onSpeechSignal?(.word(String(string[range]), sequence: phonemeSequence))
        speechSignalDecayTask?.cancel()
        speechSignalDecayTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(190))
            guard !Task.isCancelled else { return }
            self?.onSpeechSignal?(.resting)
        }
    }
}

enum VoiceSessionError: LocalizedError {
    case recognizerUnavailable
    case microphoneUnavailable

    var errorDescription: String? {
        switch self {
        case .recognizerUnavailable: "Speech recognition is unavailable right now."
        case .microphoneUnavailable: "No usable microphone input was found."
        }
    }
}
