import Accelerate
import Foundation

/// Takes the call out of the microphone when it comes back from the speakers.
///
/// The system track is a reference of what the speakers played, so the repeat
/// can be subtracted instead of muting the microphone while the other side
/// talks: `AudioGate` alone lost nine tenths of what the owner said over them.
/// The path from the speakers to the microphone is fitted per stretch, so
/// putting headphones on or taking them off mid-call needs no decision of its
/// own: in headphones the system track explains nothing of the microphone, and
/// those samples stay as they were recorded.
enum EchoCanceller {
    private static let rate = 16000
    /// About a second: the delay and the room's reverberation must fit in half
    /// of it. Half that length already missed an echo 150 ms late.
    private static let log2Length = vDSP_Length(14)
    private static let length = 1 << 14
    private static let hop = length / 2
    /// Cleaned at once, and how much audio around it the fit also sees.
    private static let core = 20 * rate
    private static let context = 10 * rate
    /// A frame has echo when subtracting takes this much of it away, and a
    /// stretch when it has this many such frames. Chance does not get there:
    /// a frame is never part of its own fit.
    private static let echoReduction: Float = 2 // 3 dB
    private static let minEchoFrames = 3

    /// Which track holds the other's copy, without it: the microphone after a
    /// call through the speakers, the system track when the microphone is a
    /// virtual device whose app the system capture hears as well. Muting the
    /// microphone there would leave the owner's words to the other side (#10).
    static func clean(
        mic: [Float], from micStart: TimeInterval = 0, system: [Float], from systemStart: TimeInterval = 0
    ) -> (mic: [Float]?, system: [Float]?) {
        let reference = aligned(mic, by: Int(((micStart - systemStart) * Double(rate)).rounded()), count: system.count)
        if isCopy(system, of: reference) {
            Log.info("Echo: the system track carries a copy of the microphone, taking it out of the system track")
            return (nil, suppress(mic: system, system: reference, gatingTheRest: false))
        }
        return (suppress(mic: mic, from: micStart, system: system, from: systemStart), nil)
    }

    /// Sound from the speakers reaches the microphone later than the system
    /// track (26–53 ms in real recordings) and smeared by the room. A digital
    /// copy of the microphone comes to the system track after the microphone,
    /// as one sharp tap of about the same loudness. The loudness matters: a
    /// headset leaking the call into its microphone 50 dB down is as sharp.
    private static func isCopy(_ system: [Float], of mic: [Float]) -> Bool {
        let paths = stride(from: 0, to: system.count, by: core).compactMap { start in
            autoreleasepool {
                let stretch = start ..< min(start + core, system.count)
                return stretch.count < length ? nil : echoEstimate(mic: system[stretch], system: mic[stretch])?.path
            }
        }
        let copies = paths.count { $0.lag > -0.005 && $0.sharpness > 0.6 && (0.1 ... 10).contains($0.gain) }
        return copies * 2 > paths.count
    }

    /// The microphone without the other side's repeat, or nil when there is
    /// none and the track is to be used as recorded. `micStart` and
    /// `systemStart` are the moments the two tracks begin at.
    static func suppress(
        mic: [Float], from micStart: TimeInterval = 0, system: [Float], from systemStart: TimeInterval = 0,
        gatingTheRest: Bool = true
    ) -> [Float]? {
        let system = aligned(system, by: Int(((systemStart - micStart) * Double(rate)).rounded()), count: mic.count)
        var result = mic
        var untouched: [Range<Int>] = []
        for start in stride(from: 0, to: mic.count, by: core) {
            let stretch = start ..< min(start + core, mic.count)
            let around = max(0, start - context) ..< min(mic.count, stretch.upperBound + context)
            autoreleasepool {
                if let cleaned = subtract(system: system[around], from: mic[around]) {
                    let offset = start - around.lowerBound
                    result.replaceSubrange(stretch, with: cleaned[offset ..< offset + stretch.count])
                } else {
                    untouched.append(stretch)
                }
            }
        }

        // An echo that does not subtract (clocks drifting apart, a wireless
        // speaker far behind) still shows in the loudness: gate it as before,
        // in the stretches where it is. Most windows must show it: what is left
        // can be a minute long, and there two by chance are a third.
        let left = EchoDetector.detectSpeakerBleed(
            micSamples: untouched.flatMap { mic[$0] }, systemSamples: untouched.flatMap { system[$0] },
            config: .init(highCorrFraction: 0.5)
        )
        let gates = gatingTheRest && left.isSpeakerMode
        if gates {
            let gated = AudioGate.apply(micSamples: mic, systemSamples: system, sampleRate: Double(rate))
            for stretch in untouched { result.replaceSubrange(stretch, with: gated[stretch]) }
        } else if untouched.reduce(0, { $0 + $1.count }) == mic.count {
            return nil
        }
        let seconds = (mic.count - untouched.reduce(0) { $0 + $1.count }) / rate
        Log.info("Echo: subtracted in \(seconds) s of \(mic.count / rate) s, \(gates ? "the rest gated" : "none in the rest")")
        return result
    }

    /// One stretch without the repeat; nil when the system track explains
    /// nothing of the microphone. The slices are as long as each other.
    static func subtract(system: ArraySlice<Float>, from mic: ArraySlice<Float>) -> [Float]? {
        guard mic.count >= length, system.contains(where: { $0 != 0 }),
              let echo = echoEstimate(mic: mic, system: system)?.samples else { return nil }
        let rest = vDSP.subtract(Array(mic), echo)
        return muteWhereOnlyEcho(rest, echo: echo)
    }

    /// `samples` shifted to start `offset` samples later, cut or padded with
    /// silence to `count`.
    private static func aligned(_ samples: [Float], by offset: Int, count: Int) -> [Float] {
        if offset == 0, samples.count == count { return samples }
        var out = [Float](repeating: 0, count: count)
        let from = max(0, offset), to = min(count, samples.count + offset)
        if from < to { out.replaceSubrange(from ..< to, with: samples[(from - offset) ..< (to - offset)]) }
        return out
    }

    // MARK: - Fit

    /// Spectra of overlapping frames, one after another.
    private struct Frames {
        var re: [Float]
        var im: [Float]
        init(_ count: Int) {
            re = [Float](repeating: 0, count: count * hop)
            im = re
        }
    }

    /// The way from the reference to the track that repeats it.
    private struct Path {
        /// Seconds the repeat comes after the reference.
        let lag: Double
        /// Share of the response within a millisecond of its peak.
        let sharpness: Float
        let gain: Float
    }

    /// What of `mic` is `system` through a fixed filter (least squares per
    /// frequency over the stretch). Every frame is fitted without itself and
    /// its neighbours, and the second pass only on frames where the first one
    /// found echo: the owner's voice and the part in headphones do not blur it.
    private static func echoEstimate(mic: ArraySlice<Float>, system: ArraySlice<Float>) -> (samples: [Float], path: Path)? {
        guard let setup = vDSP_create_fftsetup(log2Length, FFTRadix(kFFTRadix2)) else { return nil }
        defer { vDSP_destroy_fftsetup(setup) }
        let window = (0 ..< length).map { Float(sin(Double.pi * Double($0) / Double(length))) }
        let count = (mic.count + hop - 1) / hop + 1
        let x = spectra(system, count: count, window: window, setup: setup)
        let y = spectra(mic, count: count, window: window, setup: setup)
        let bins = vDSP_Length(hop)

        // Cross-spectrum of the pair and power of the reference, per frame.
        var cross = Frames(count)
        var power = [Float](repeating: 0, count: count * hop)
        for index in 0 ..< count * hop {
            cross.re[index] = x.re[index] * y.re[index] + x.im[index] * y.im[index]
            cross.im[index] = x.re[index] * y.im[index] - x.im[index] * y.re[index]
            power[index] = x.re[index] * x.re[index] + x.im[index] * x.im[index]
        }

        // 200 Hz to 7 kHz: speech, without mains hum and the converter's edge.
        let band = 200 * length / rate ..< 7000 * length / rate
        var echo = Frames(count)
        var hot = [Bool](repeating: true, count: count)
        var reduction = [Float](repeating: 1, count: count)
        var filter = Frames(1)
        for _ in 0 ..< 2 {
            /// Sums over the frames in use, without those around `skipped`.
            func sum(_ values: [Float], total: [Float]?, skipping skipped: Int?) -> [Float] {
                var out = total ?? [Float](repeating: 0, count: hop)
                let frames = skipped.map { max(0, $0 - 1) ... min(count - 1, $0 + 1) } ?? 0 ... count - 1
                values.withUnsafeBufferPointer { values in
                    out.withUnsafeMutableBufferPointer { out in
                        let to = out.baseAddress!
                        for frame in frames where hot[frame] {
                            let from = values.baseAddress! + frame * hop
                            if skipped == nil {
                                vDSP_vadd(to, 1, from, 1, to, 1, bins)
                            } else {
                                vDSP_vsub(from, 1, to, 1, to, 1, bins)
                            }
                        }
                    }
                }
                return out
            }
            let totals = (
                re: sum(cross.re, total: nil, skipping: nil), im: sum(cross.im, total: nil, skipping: nil),
                power: sum(power, total: nil, skipping: nil)
            )
            for bin in band {
                let scale = 1 / (totals.power[bin] + 1e-2)
                filter.re[bin] = totals.re[bin] * scale
                filter.im[bin] = totals.im[bin] * scale
            }
            for frame in 0 ..< count {
                let re = sum(cross.re, total: totals.re, skipping: frame)
                let im = sum(cross.im, total: totals.im, skipping: frame)
                let reference = sum(power, total: totals.power, skipping: frame)
                var before: Float = 1e-9, after: Float = 1e-9
                for bin in 0 ..< hop {
                    let at = frame * hop + bin
                    // Rounding can leave the difference a hair below zero.
                    let scale = 1 / (max(reference[bin], 0) + 1e-2)
                    let gainRe = re[bin] * scale, gainIm = im[bin] * scale
                    echo.re[at] = x.re[at] * gainRe - x.im[at] * gainIm
                    echo.im[at] = x.re[at] * gainIm + x.im[at] * gainRe
                    guard band.contains(bin) else { continue }
                    before += y.re[at] * y.re[at] + y.im[at] * y.im[at]
                    let restRe = y.re[at] - echo.re[at], restIm = y.im[at] - echo.im[at]
                    after += restRe * restRe + restIm * restIm
                }
                reduction[frame] = before / after
            }
            hot = reduction.map { $0 > echoReduction }
            guard hot.count(where: { $0 }) >= minEchoFrames else { return nil }
        }
        // Where subtracting would add sound, there is nothing to subtract.
        let samples = signal(echo, keeping: reduction.map { $0 > 1 }, count: mic.count, window: window, setup: setup)
        return (samples, path(of: filter, band: band, setup: setup))
    }

    private static func path(of filter: Frames, band: Range<Int>, setup: FFTSetup) -> Path {
        var total: Float = 0
        for bin in band { total += filter.re[bin] * filter.re[bin] + filter.im[bin] * filter.im[bin] }
        let gain = (total / Float(band.count)).squareRoot()
        var filter = filter
        var response = [Float](repeating: 0, count: length)
        filter.re.withUnsafeMutableBufferPointer { re in
            filter.im.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                vDSP_fft_zrip(setup, &split, 1, log2Length, FFTDirection(kFFTDirection_Inverse))
                response.withUnsafeMutableBytes {
                    vDSP_ztoc(&split, 1, $0.bindMemory(to: DSPComplex.self).baseAddress!, 2, vDSP_Length(hop))
                }
            }
        }
        let power = response.map { $0 * $0 }
        let peak = power.indices.max { power[$0] < power[$1] } ?? 0
        var near: Float = 0
        for offset in -rate / 1000 ... rate / 1000 { near += power[(peak + offset + length) % length] }
        return Path(
            lag: Double(peak < hop ? peak : peak - length) / Double(rate),
            sharpness: near / max(power.reduce(0, +), .leastNormalMagnitude), gain: gain
        )
    }

    private static func spectra(
        _ samples: ArraySlice<Float>, count: Int, window: [Float], setup: FFTSetup
    ) -> Frames {
        let padded = [Float](repeating: 0, count: hop) + samples
            + [Float](repeating: 0, count: (count - 1) * hop + length - hop - samples.count)
        var out = Frames(count)
        var frame = [Float](repeating: 0, count: length)
        out.re.withUnsafeMutableBufferPointer { re in
            out.im.withUnsafeMutableBufferPointer { im in
                for index in 0 ..< count {
                    padded.withUnsafeBufferPointer {
                        vDSP_vmul($0.baseAddress! + index * hop, 1, window, 1, &frame, 1, vDSP_Length(length))
                    }
                    var split = DSPSplitComplex(realp: re.baseAddress! + index * hop, imagp: im.baseAddress! + index * hop)
                    frame.withUnsafeBytes {
                        vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(hop))
                    }
                    vDSP_fft_zrip(setup, &split, 1, log2Length, FFTDirection(kFFTDirection_Forward))
                    // Packed as one number: the constant and the 8 kHz bin. Neither is speech.
                    split.realp[0] = 0
                    split.imagp[0] = 0
                }
            }
        }
        return out
    }

    private static func signal(
        _ frames: Frames, keeping kept: [Bool], count: Int, window: [Float], setup: FFTSetup
    ) -> [Float] {
        var frames = frames
        var out = [Float](repeating: 0, count: (kept.count - 1) * hop + length)
        var frame = [Float](repeating: 0, count: length)
        // zrip: twice the transform on the way there, the length on the way back.
        var scale = 1 / Float(2 * length)
        frames.re.withUnsafeMutableBufferPointer { re in
            frames.im.withUnsafeMutableBufferPointer { im in
                for index in kept.indices where kept[index] {
                    var split = DSPSplitComplex(realp: re.baseAddress! + index * hop, imagp: im.baseAddress! + index * hop)
                    vDSP_fft_zrip(setup, &split, 1, log2Length, FFTDirection(kFFTDirection_Inverse))
                    frame.withUnsafeMutableBytes {
                        vDSP_ztoc(&split, 1, $0.bindMemory(to: DSPComplex.self).baseAddress!, 2, vDSP_Length(hop))
                    }
                    vDSP_vsmul(frame, 1, &scale, &frame, 1, vDSP_Length(length))
                    out.withUnsafeMutableBufferPointer {
                        let to = $0.baseAddress! + index * hop
                        vDSP_vma(frame, 1, window, 1, to, 1, to, 1, vDSP_Length(length))
                    }
                }
            }
        }
        return Array(out[hop ..< hop + count])
    }

    // MARK: - What subtracting leaves

    /// Subtracting leaves the echo 10–17 dB quieter, and the model reads even
    /// that: silence it where the rest is quieter than the echo taken out. The
    /// owner speaking over the other side is louder than that and stays.
    private static func muteWhereOnlyEcho(_ rest: [Float], echo: [Float]) -> [Float] {
        let frame = rate / 100
        func loudness(_ samples: [Float]) -> [Float] {
            let power = AudioGate.rmsEnergy(samples, frameLength: frame).map { $0 * $0 }
            return power.indices.map { power[max(0, $0 - 2) ... min(power.count - 1, $0 + 2)].reduce(0, +) }
        }
        let owner = zip(loudness(rest), loudness(echo)).map { $0 >= $1 }
        // Most of 90 ms, not one crackle; open 100 ms before and 200 ms after,
        // so that the quiet edges of words stay.
        var open = [Bool](repeating: false, count: owner.count)
        for index in owner.indices {
            let near = owner[max(0, index - 4) ... min(owner.count - 1, index + 4)]
            guard near.count(where: { $0 }) * 2 > near.count else { continue }
            for opened in max(0, index - 10) ... min(owner.count - 1, index + 20) { open[opened] = true }
        }
        var out = rest
        for index in open.indices where !open[index] {
            for sample in index * frame ..< (index + 1) * frame { out[sample] = 0 }
        }
        return out
    }
}
