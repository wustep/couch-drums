import AVFoundation
import Foundation

/// Convenience copy for QuickTime and Files. The raw, timestamped streams
/// remain authoritative and do not depend on the local video encoder.
public enum ReviewMovie {
    public static func export(in folder: URL) async throws {
        let session = try Session.read(folder)
        let frames = try Data(contentsOf: folder.appending(path: "camera.gray"), options: .mappedIfSafe)
        let mic = try Data(contentsOf: folder.appending(path: "mic.f32"), options: .mappedIfSafe)
        let w = session.width
        let h = session.height
        let width = w + w % 2
        let height = h + h % 2
        guard !session.frameTimes.isEmpty, frames.count == w * h * session.frameTimes.count,
            mic.count >= 4, mic.count % 4 == 0, session.rate >= 8000,
            let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: session.rate,
                channels: 1, interleaved: true)
        else { throw CocoaError(.fileReadCorruptFile) }

        let draft = folder.appending(path: ".\(UUID().uuidString).mov")
        defer { try? FileManager.default.removeItem(at: draft) }
        let writer = try AVAssetWriter(outputURL: draft, fileType: .mov)
        let video = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            ])
        video.mediaTimeScale = 60_000
        let pixels = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: video,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            ])
        let audio = AVAssetWriterInput(
            mediaType: .audio, outputSettings: nil,
            sourceFormatHint: format.formatDescription)
        guard writer.canAdd(video), writer.canAdd(audio) else { throw CocoaError(.fileWriteUnknown) }
        writer.add(video)
        writer.add(audio)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        defer { if writer.status == .writing { writer.cancelWriting() } }
        writer.startSession(atSourceTime: .zero)
        var i = 0
        var offset = 0
        // A nonzero first PTS can be normalized away by movie readers.
        // Use black leader until the camera's first actual exposure.
        var leader = session.frameTimes[0] >= 0.001
        var last = CMTime.negativeInfinity
        var progress = ContinuousClock.now
        // Interleave both inputs. Waiting for either track alone can deadlock
        // when the muxer needs the other track to catch up.
        while i < session.frameTimes.count || offset < mic.count {
            try Task.checkCancellation()
            guard writer.status == .writing, progress.duration(to: .now) < .seconds(10) else {
                throw writer.error ?? CocoaError(.fileWriteUnknown)
            }
            let previous = (i, offset)
            if i < session.frameTimes.count && video.isReadyForMoreMediaData {
                let t = leader ? CMTime.zero : CMTime(seconds: session.frameTimes[i], preferredTimescale: 60_000)
                if t > last {
                    guard let pool = pixels.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
                    let buffer = try pixelBuffer(pool, leader ? Data(count: w * h) : frames, i * w * h, w, h)
                    guard pixels.append(buffer, withPresentationTime: t) else {
                        throw writer.error ?? CocoaError(.fileWriteUnknown)
                    }
                    last = t
                }
                if leader { leader = false } else { i += 1 }
                if i == session.frameTimes.count { video.markAsFinished() }
            }
            if offset < mic.count && audio.isReadyForMoreMediaData {
                let n = min(8192 * 4, mic.count - offset)
                let sample = try audioBuffer(mic, offset, n, format)
                guard audio.append(sample) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
                offset += n
                if offset == mic.count { audio.markAsFinished() }
            }
            if previous == (i, offset) {
                try await Task.sleep(for: .milliseconds(2))
            } else {
                progress = .now
            }
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        try FileManager.default.moveItem(at: draft, to: folder.appending(path: "Review.mov"))
    }

    private static func pixelBuffer(
        _ pool: CVPixelBufferPool, _ frames: Data, _ offset: Int,
        _ w: Int, _ h: Int
    ) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess,
            let buffer, CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess
        else { throw CocoaError(.fileWriteUnknown) }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw CocoaError(.fileWriteUnknown) }
        let stride = CVPixelBufferGetBytesPerRow(buffer)
        frames.withUnsafeBytes { bytes in
            let src = bytes.bindMemory(to: UInt8.self)
            for y in 0..<CVPixelBufferGetHeight(buffer) {
                let row = base.advanced(by: stride * y).assumingMemoryBound(to: UInt32.self)
                let start = offset + min(h - 1, y) * w
                for x in 0..<w { row[x] = 0xff00_0000 | (UInt32(src[start + x]) * 0x010101) }
                if w % 2 == 1 { row[w] = row[w - 1] }
            }
        }
        return buffer
    }

    private static func audioBuffer(_ data: Data, _ offset: Int, _ count: Int, _ format: AVAudioFormat)
        throws -> CMSampleBuffer
    {
        var block: CMBlockBuffer?
        let status = CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: count,
            blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: count,
            flags: 0, blockBufferOut: &block)
        guard status == noErr, let block else { throw CocoaError(.fileWriteUnknown) }
        let copied = data.withUnsafeBytes { bytes in
            CMBlockBufferReplaceDataBytes(
                with: bytes.baseAddress!.advanced(by: offset),
                blockBuffer: block, offsetIntoDestination: 0, dataLength: count)
        }
        var sample: CMSampleBuffer?
        let pts = CMTime(value: Int64(offset / 4), timescale: Int32(format.sampleRate.rounded()))
        guard copied == noErr,
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil,
                dataBuffer: block, formatDescription: format.formatDescription, sampleCount: count / 4,
                presentationTimeStamp: pts, packetDescriptions: nil, sampleBufferOut: &sample) == noErr,
            let sample
        else { throw CocoaError(.fileWriteUnknown) }
        return sample
    }
}
