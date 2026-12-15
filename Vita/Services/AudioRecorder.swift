import AVFoundation
import Foundation
import Observation

/// Records what you ate as a small AAC file to upload. Nothing is transcribed on the iPhone and no text is shown:
/// the server turns the audio into meals. The file is deleted once it's been read.
@MainActor
@Observable
final class AudioRecorder {
    var isRecording = false
    var errorMessage: String?
    /// 0...1, drives the pulsing mic animation.
    var level: Double = 0
    var elapsed: TimeInterval = 0

    /// Long enough for a whole day of meals; the upload stays well under the server's limit.
    static let maxDuration: TimeInterval = 120

    private var recorder: AVAudioRecorder?
    private var meter: Timer?
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("vita-meal.m4a")

    func start() async -> Bool {
        errorMessage = nil
        guard await AVAudioApplication.requestRecordPermission() else {
            errorMessage = "Allow microphone access in Settings to log by voice."
            return false
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .spokenAudio, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            // Speech only: 16 kHz mono AAC at 32 kbps is ~4 KB a second.
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 32_000,
                AVEncoderAudioQualityKey: AVAudioQuality.medium.rawValue,
            ]
            try? FileManager.default.removeItem(at: url)
            let recorder = try AVAudioRecorder(url: url, settings: settings)
            recorder.isMeteringEnabled = true
            guard recorder.record(forDuration: Self.maxDuration) else { throw CocoaError(.fileWriteUnknown) }
            self.recorder = recorder
            isRecording = true
            elapsed = 0
            meter = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
            return true
        } catch {
            errorMessage = "Couldn't start the microphone. Type it instead."
            cleanUp()
            return false
        }
    }

    /// Stops and returns the recording, or nil if it was too short to hold anything.
    func finish() -> Data? {
        guard let recorder else { return nil }
        let duration = max(recorder.currentTime, elapsed)
        recorder.stop()
        cleanUp()
        defer { try? FileManager.default.removeItem(at: url) }
        guard duration >= 0.8, let data = try? Data(contentsOf: url), !data.isEmpty else {
            errorMessage = "That was too short. Hold on and say what you ate."
            return nil
        }
        return data
    }

    /// Stops and throws the recording away.
    func cancel() {
        recorder?.stop()
        cleanUp()
        try? FileManager.default.removeItem(at: url)
    }

    /// Called when the 2-minute limit stops the recording on its own.
    var onLimit: (() -> Void)?

    private func tick() {
        guard let recorder else { return }
        if !recorder.isRecording { onLimit?(); return }
        recorder.updateMeters()
        elapsed = recorder.currentTime
        // -50 dB (quiet room) … 0 dB (loud) → 0…1
        let db = Double(recorder.averagePower(forChannel: 0))
        level = min(max((db + 50) / 50, 0), 1)
    }

    private func cleanUp() {
        meter?.invalidate()
        meter = nil
        recorder = nil
        isRecording = false
        level = 0
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
