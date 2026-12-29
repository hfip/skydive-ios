import AVFoundation
import Foundation

/// Records a short 16 kHz mono PCM clip for a Muse voice turn.
@MainActor
final class MuseVoiceCapture {
    private var engine: AVAudioEngine?
    private var samples: [Int16] = []
    private(set) var recording = false

    func start() throws {
        stop()
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetoothHFP])
        try session.setActive(true)
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        samples.removeAll(keepingCapacity: true)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self else { return }
            self.append(buffer)
        }
        try engine.start()
        self.engine = engine
        recording = true
    }

    func stop() -> [Int16] {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        recording = false
        let captured = samples
        samples.removeAll()
        return captured
    }

    private func append(_ buffer: AVAudioPCMBuffer) {
        guard let channel = buffer.floatChannelData?[0] else { return }
        let ratio = buffer.format.sampleRate / 16_000
        let count = Int(buffer.frameLength)
        var index = 0.0
        while Int(index) < count {
            let sample = channel[Int(index)]
            let clipped = max(-1, min(1, sample))
            samples.append(Int16(clipped * Float(Int16.max)))
            index += ratio
            if samples.count >= 16_000 * 20 { break }
        }
    }
}
