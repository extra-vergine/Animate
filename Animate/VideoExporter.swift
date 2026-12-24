import AnimateKit
import AVFoundation
import VideoToolbox
import RealityKit

/// Renders every frame offline and writes them, with the music, to an HEVC (or H.264) movie.
/// Frames go straight from Metal into the hardware encoder's pixel buffers.
@MainActor
final class VideoExporter {
    private var isCancelled = false

    func cancel() { isCancelled = true }

    func export(model: Entity, settings: ExportSettings, to url: URL,
                progress: (Double) -> Void) async throws {
        let format = settings.format
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: settings.effectiveContainer == .mp4 ? .mp4 : .mov)

        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: Self.codec(for: settings),
            AVVideoWidthKey: format.width,
            AVVideoHeightKey: format.height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: Self.compression(for: settings),
        ])
        video.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: video,
            sourcePixelBufferAttributes: FrameRenderer.pixelBufferAttributes(width: format.width, height: format.height))
        writer.add(video)
        writer.metadata = Self.metadata(for: settings)

        var music: MusicWriter?
        if let musicURL = settings.musicURL {
            let m = try await MusicWriter(url: musicURL, settings: settings)
            writer.add(m.input)
            music = m
        }

        let renderer = try FrameRenderer(model: model, width: format.width, height: format.height, settings: settings)

        guard writer.startWriting() else { throw writer.error ?? ExportError.writer }
        writer.startSession(atSourceTime: .zero)
        // Audio is fed on its own queue while the frames render, so the writer can interleave.
        try music?.start()

        let total = settings.frameCount
        do {
            for index in 0..<total {
                if isCancelled { throw CancellationError() }
                while !video.isReadyForMoreMediaData {
                    if isCancelled { throw CancellationError() }
                    try await Task.sleep(for: .milliseconds(5))
                }
                guard let pool = adaptor.pixelBufferPool else { throw writer.error ?? ExportError.writer }
                var buffer: CVPixelBuffer?
                CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
                guard let buffer else { throw ExportError.writer }
                try await renderer.render(t: settings.pathTime(ofFrame: index), into: buffer)
                let time = CMTime(value: CMTimeValue(index), timescale: CMTimeScale(settings.frameRate))
                guard adaptor.append(buffer, withPresentationTime: time) else { throw writer.error ?? ExportError.writer }
                progress(Double(index + 1) / Double(total))
            }
        } catch {
            music?.cancel()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }

        video.markAsFinished()
        await music?.waitUntilFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ExportError.writer }
    }

    static func codec(for settings: ExportSettings) -> AVVideoCodecType {
        if settings.isTransparent { return .hevcWithAlpha }
        return settings.format.codec == .hevc ? .hevc : .h264
    }

    static func compression(for settings: ExportSettings) -> [String: Any] {
        var properties: [String: Any] = [
            AVVideoAverageBitRateKey: settings.format.bitRate(frameRate: settings.frameRate),
            AVVideoExpectedSourceFrameRateKey: settings.frameRate,
            AVVideoMaxKeyFrameIntervalKey: settings.frameRate * 2,
        ]
        if settings.isTransparent {
            // Quality of the alpha channel, 0...1; edges of PCB parts stay clean at 0.9.
            properties[kVTCompressionPropertyKey_TargetQualityForAlpha as String] = 0.9
        }
        return properties
    }

    /// The movie's file info: the copyright line when it is switched on, and the app that made it.
    static func metadata(for settings: ExportSettings) -> [AVMetadataItem] {
        func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.extendedLanguageTag = "und"
            return item
        }
        var items = [item(.commonIdentifierSoftware, "Animate")]
        if settings.copyrightIsShown {
            items.append(item(.commonIdentifierCopyrights, settings.copyrightText))
        }
        return items
    }

    enum ExportError: LocalizedError {
        case writer
        case noAudio

        var errorDescription: String? {
            switch self {
            case .writer: "The movie could not be written."
            case .noAudio: "The music file has no audio track."
            }
        }
    }
}

/// Reads the music file as PCM, trimmed to the clip and faded out at the end, and feeds it to
/// an AAC input of the movie writer.
final class MusicWriter: @unchecked Sendable {
    let input: AVAssetWriterInput
    private let reader: AVAssetReader
    private let output: AVAssetReaderAudioMixOutput
    private let queue = DispatchQueue(label: "Animate.music")
    private let lock = NSLock()
    private var isFinished = false
    private var waiter: CheckedContinuation<Void, Never>?

    init(url: URL, settings: ExportSettings) async throws {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        guard !tracks.isEmpty else { throw VideoExporter.ExportError.noAudio }
        let length = try await asset.load(.duration)

        let clipSeconds = min(settings.duration, length.seconds)
        reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: clipSeconds, preferredTimescale: 48_000))

        output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        let timing = MusicTiming(clipDuration: clipSeconds, fade: settings.musicFadeOut)
        let mix = AVMutableAudioMix()
        mix.inputParameters = tracks.map { track in
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.setVolumeRamp(fromStartVolume: 1, toEndVolume: 0, timeRange: CMTimeRange(
                start: CMTime(seconds: timing.fadeStart, preferredTimescale: 48_000),
                duration: CMTime(seconds: timing.fadeDuration, preferredTimescale: 48_000)))
            return parameters
        }
        output.audioMix = mix
        reader.add(output)

        input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 256_000,
        ])
        input.expectsMediaDataInRealTime = false
    }

    func start() throws {
        guard reader.startReading() else { throw reader.error ?? VideoExporter.ExportError.noAudio }
        input.requestMediaDataWhenReady(on: queue) { [self] in
            while input.isReadyForMoreMediaData, !finishedAlready {
                if let sample = output.copyNextSampleBuffer() {
                    input.append(sample)
                } else {
                    input.markAsFinished()
                    finish()
                }
            }
        }
    }

    func cancel() {
        reader.cancelReading()
        finish()
    }

    func waitUntilFinished() async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            lock.lock()
            if isFinished {
                lock.unlock()
                done.resume()
            } else {
                waiter = done
                lock.unlock()
            }
        }
    }

    private var finishedAlready: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isFinished
    }

    private func finish() {
        lock.lock()
        guard !isFinished else { lock.unlock(); return }
        isFinished = true
        let w = waiter
        waiter = nil
        lock.unlock()
        w?.resume()
    }
}
