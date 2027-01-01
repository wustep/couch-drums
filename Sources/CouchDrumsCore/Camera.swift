import AVFoundation
import Accelerate

public final class DrumCamera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    public let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "CouchDrums.video", qos: .userInteractive)
    private let output = AVCaptureVideoDataOutput()
    private let handler: (GrayFrame, Double) -> Void
    private let onRotation: (() -> Void)?
    public init(onRotation: (() -> Void)? = nil, frame: @escaping (GrayFrame, Double) -> Void) {
        self.onRotation = onRotation
        handler = frame
    }

    public static var devices: [AVCaptureDevice] {
        #if os(macOS)
        let types: [AVCaptureDevice.DeviceType] = [
            .continuityCamera, .external, .builtInWideAngleCamera, .deskViewCamera,
        ]
        #else
        let types: [AVCaptureDevice.DeviceType] = [
            .builtInWideAngleCamera, .builtInUltraWideCamera, .builtInTelephotoCamera, .external,
        ]
        #endif
        let devices = AVCaptureDevice.DiscoverySession(
            deviceTypes: types, mediaType: .video, position: .unspecified
        ).devices
        #if os(macOS)
        return devices.sorted { $0.deviceType == .continuityCamera && $1.deviceType != .continuityCamera }
        #else
        return devices.sorted { $0.position == .back && $1.position != .back }
        #endif
    }
    public func start(device id: String?, completed: @escaping (String) -> Void) {
        queue.async {
            let devices = Self.devices
            let preferred = devices.first { $0.uniqueID == id }
            let ordered = (id ?? "").isEmpty ? devices : preferred.map { [$0] } ?? []
            guard !ordered.isEmpty else {
                completed("Camera unavailable. Choose another camera in Settings.")
                return
            }
            var failure = "No camera connected"
            for device in ordered {
                do {
                    let fps = try self.configure(device)
                    self.session.startRunning()
                    if self.session.isRunning {
                        completed("\(device.localizedName) · \(Int(fps.rounded())) fps target")
                        return
                    }
                    failure = "Could not start \(device.localizedName)"
                } catch { failure = error.localizedDescription }
            }
            completed(failure)
        }
    }
    private func configure(_ camera: AVCaptureDevice) throws -> Double {
        let input = try AVCaptureDeviceInput(device: camera)
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.inputs.forEach(session.removeInput)
        session.outputs.forEach(session.removeOutput)
        guard session.canAddInput(input) else { throw CocoaError(.featureUnsupported) }
        session.addInput(input)
        guard session.canAddOutput(output) else { throw CocoaError(.featureUnsupported) }
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)
        let formats = camera.formats.flatMap { f in
            f.videoSupportedFrameRateRanges.map { (f, $0) }
        }
        let candidates = formats.filter {
            CMVideoFormatDescriptionGetDimensions($0.0.formatDescription).width >= 640
        }
        guard
            let (format, range) = (candidates.isEmpty ? formats : candidates).max(by: { a, b in
                if a.1.maxFrameRate != b.1.maxFrameRate { return a.1.maxFrameRate < b.1.maxFrameRate }
                let aw = CMVideoFormatDescriptionGetDimensions(a.0.formatDescription).width
                let bw = CMVideoFormatDescriptionGetDimensions(b.0.formatDescription).width
                return abs(aw - 1280) > abs(bw - 1280)
            })
        else { throw CocoaError(.featureUnsupported) }
        try camera.lockForConfiguration()
        camera.activeFormat = format
        camera.activeVideoMinFrameDuration = range.minFrameDuration
        camera.activeVideoMaxFrameDuration = range.minFrameDuration
        camera.unlockForConfiguration()
        let pixelTypes = output.availableVideoPixelFormatTypes
        let preferred = [
            kCVPixelFormatType_420YpCbCr8BiPlanarFullRange, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
            kCVPixelFormatType_32BGRA,
        ]
        guard let type = preferred.first(where: pixelTypes.contains) else {
            throw CocoaError(.featureUnsupported)
        }
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: type]
        if let connection = output.connection(with: .video) {
            #if os(iOS)
            if connection.isVideoStabilizationSupported { connection.preferredVideoStabilizationMode = .off }
            #endif
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
            #if os(iOS)
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            #endif
        }
        return range.maxFrameRate
    }
    #if os(iOS)
    /// Apply the preview's rotation to the analysis buffers as well. Keep
    /// connection mutations serialized with capture and device switches.
    public func rotate(to angle: CGFloat) {
        queue.async {
            guard let c = self.output.connection(with: .video), c.isVideoRotationAngleSupported(angle),
                c.videoRotationAngle != angle
            else { return }
            c.videoRotationAngle = angle
            self.onRotation?()
        }
    }
    #endif
    public func stop() { queue.async { self.session.stopRunning() } }
    public func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let image = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let arrival = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        CVPixelBufferLockBaseAddress(image, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
        let packed = CVPixelBufferGetPixelFormatType(image) == kCVPixelFormatType_32BGRA
        let w = CVPixelBufferGetWidth(image)
        let h = CVPixelBufferGetHeight(image)
        let stride = packed ? CVPixelBufferGetBytesPerRow(image) : CVPixelBufferGetBytesPerRowOfPlane(image, 0)
        guard w > 0, h > 0,
            let base = packed ? CVPixelBufferGetBaseAddress(image) : CVPixelBufferGetBaseAddressOfPlane(image, 0)
        else { return }
        let scale = 320.0 / Double(max(w, h))
        let width = max(1, Int((Double(w) * scale).rounded()))
        let height = max(1, Int((Double(h) * scale).rounded()))
        var source = vImage_Buffer(
            data: base, height: vImagePixelCount(h), width: vImagePixelCount(w),
            rowBytes: stride)
        var pixels = [UInt8](repeating: 0, count: width * height)
        if packed {
            // Some external webcams expose only packed BGRA. Scale first,
            // then derive luma without expanding the camera's full frame.
            var bgra = [UInt8](repeating: 0, count: width * height * 4)
            let result = bgra.withUnsafeMutableBytes { bytes in
                var dest = vImage_Buffer(
                    data: bytes.baseAddress, height: vImagePixelCount(height),
                    width: vImagePixelCount(width), rowBytes: width * 4)
                return vImageScale_ARGB8888(&source, &dest, nil, vImage_Flags(kvImageNoFlags))
            }
            guard result == kvImageNoError else { return }
            for i in pixels.indices {
                let b = Int(bgra[i * 4])
                let g = Int(bgra[i * 4 + 1])
                let r = Int(bgra[i * 4 + 2])
                pixels[i] = UInt8((29 * b + 150 * g + 77 * r) >> 8)
            }
        } else {
            let result = pixels.withUnsafeMutableBytes { bytes in
                var dest = vImage_Buffer(
                    data: bytes.baseAddress, height: vImagePixelCount(height),
                    width: vImagePixelCount(width), rowBytes: width)
                return vImageScale_Planar8(&source, &dest, nil, vImage_Flags(kvImageNoFlags))
            }
            guard result == kvImageNoError else { return }
        }
        handler(GrayFrame(width: width, height: height, pixels: pixels, timestamp: time, arrival: arrival), arrival)
    }
}

extension GrayFrame {
    init(width: Int, height: Int, pixels: [UInt8], timestamp: Double, arrival: Double) {
        let usable = timestamp.isFinite && abs(arrival - timestamp) < 2
        self.init(width: width, height: height, pixels: pixels, time: usable ? timestamp : arrival,
                  hasCaptureTime: usable && timestamp <= arrival)
    }
}
