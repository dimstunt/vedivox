import Foundation

/// Gives the disk back the blocks of silence just written to a track.
///
/// A track that a full disk stopped owes silence for all that time, 1.4 GB an
/// hour on the call's track, and nothing may go in ahead of it. Written and then
/// punched out (`F_PUNCHHOLE`), it reads as the same zeros and takes no room, so
/// a recording goes on from a minute's worth of free space however long the disk
/// was full. APFS only; elsewhere the silence stays and room is asked for it.
final class SilenceHoles: @unchecked Sendable {
    private let descriptor: Int32
    private let queue = DispatchQueue(label: "com.vedivox.silence-holes", qos: .userInitiated)
    /// The run of silence being written, touched on `queue` only.
    private var run: Range<Int64> = 0 ..< 0
    private var refused = false

    /// nil when the file cannot be opened: its silence then stays on the disk.
    init?(url: URL) {
        descriptor = open(url.path, O_RDWR)
        guard descriptor >= 0 else { return nil }
    }

    deinit { close(descriptor) }

    /// Whether the volume of `url` has holes in files.
    static func supported(at url: URL) -> Bool { pathconf(url.path, _PC_MIN_HOLE_SIZE) > 0 }

    var fileSize: Int64 {
        var info = stat()
        return fstat(descriptor, &info) == 0 ? info.st_size : 0
    }

    /// `bytes` of the file have just been written as silence. `wait` for a
    /// caller off the device's thread; the others must not stand for the disk.
    func release(_ bytes: Range<Int64>, wait: Bool) {
        guard !bytes.isEmpty else { return }
        if wait { queue.sync { punch(bytes) } } else { queue.async { self.punch(bytes) } }
    }

    /// Returns once everything asked for is done.
    func drain() { queue.sync {} }

    private func punch(_ bytes: Range<Int64>) {
        // Only what reads as zeros: a hole can then never cost a sound.
        guard readsAsSilence(bytes) else { return }
        run = bytes.lowerBound == run.upperBound ? run.lowerBound ..< bytes.upperBound : bytes
        // The whole run every time, not the new part alone: parts punched one by
        // one gave back a third of the space on a real disk (macOS 26, APFS),
        // the run from its start all of it, in 0.2 ms.
        let block: Int64 = 4096
        let start = (run.lowerBound + block - 1) / block * block
        let end = run.upperBound / block * block
        guard end > start else { return }
        var hole = fpunchhole_t(fp_flags: 0, reserved: 0, fp_offset: start, fp_length: end - start)
        if fcntl(descriptor, F_PUNCHHOLE, &hole) == -1, !refused {
            refused = true
            Log.warning("Silence in \(run.count >> 20) MB of a track keeps its place on the disk: F_PUNCHHOLE errno \(errno)")
        }
    }

    private func readsAsSilence(_ bytes: Range<Int64>) -> Bool {
        let size = 1 << 20
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        defer { buffer.deallocate() }
        var offset = bytes.lowerBound
        while offset < bytes.upperBound {
            let count = pread(descriptor, buffer, min(size, Int(bytes.upperBound - offset)), offset)
            guard count > 0, buffer.load(as: UInt8.self) == 0,
                  memcmp(buffer, buffer + 1, count - 1) == 0 else { return false }
            offset += Int64(count)
        }
        return true
    }
}
