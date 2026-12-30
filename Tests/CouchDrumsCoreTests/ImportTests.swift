import AVFoundation
import XCTest

@testable import CouchDrumsCore

final class ImportTests: XCTestCase {
    func testImportedWAVSurvivesJSONAndDecode() throws {
        let original = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: original) }
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1))
        let data = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 128))
        data.frameLength = 128
        for i in 0..<128 { data.floatChannelData![0][i] = i == 0 ? 0.8 : 0 }
        do {
            let file = try AVAudioFile(forWriting: original, settings: format.settings)
            try file.write(from: data)
        }
        var setup = Setup.desk
        var mix = Mix(.ride)
        mix.sample = "sample"
        setup.samples["sample"] = try Data(contentsOf: original)
        setup.sounds[0].channels["snare"] = mix
        let audio = DrumAudio()
        let restored = try Setup.read(setup.json())
        try audio.load(restored)
        audio.configure(restored)
        XCTAssertFalse(audio.running)
        setup.samples["invalid"] = Data([7, 9, 1])
        XCTAssertThrowsError(try audio.load(setup))
    }
}
