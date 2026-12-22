// Reads a zip a piece at a time, so one of many GB costs no memory: the list
// of files at its end, then each file by itself, stored or squeezed (deflate),
// with the 64-bit fields a zip over 4 GB uses. A file's name inside the zip is
// only ever read to learn its chapter: the caller chooses where it is written,
// so a name such as "../../x" can reach nothing.

import Compression
import Foundation
import zlib

enum ZipTrouble: Error { case notAZip, damaged, unsupported }

final class ZipReader: @unchecked Sendable {
    struct Entry: Sendable {
        let path: String
        /// Bytes once opened, as the zip says. Never written past.
        let size: UInt64
        let packed: UInt64
        let method: UInt16
        let locked: Bool
        let crc: UInt32
        /// Where its own header starts.
        fileprivate let header: UInt64
    }

    let entries: [Entry]
    private let fd: Int32
    private let length: UInt64

    init(_ url: URL) throws {
        let fd = Darwin.open(url.path, O_RDONLY)
        guard fd >= 0 else { throw CocoaError(.fileReadUnknown) }
        do {
            let end = lseek(fd, 0, SEEK_END)
            guard end >= 22 else { throw ZipTrouble.notAZip }
            length = UInt64(end)
            entries = try Self.list(fd, length)
        } catch {
            Darwin.close(fd)
            throw error
        }
        self.fd = fd
    }

    deinit { Darwin.close(fd) }

    // MARK: The list of files

    private static func list(_ fd: Int32, _ length: UInt64) throws -> [Entry] {
        let tailAt = length > 65557 ? length - 65557 : 0
        let tail = try bytes(fd, tailAt, Int(length - tailAt))
        // The last end record whose comment fits in what is left of the file.
        guard let e = stride(from: tail.count - 22, through: 0, by: -1).first(where: { tail.u32($0) == 0x0605_4b50 && $0 + 22 + Int(tail.u16($0 + 20)) <= tail.count }) else { throw ZipTrouble.notAZip }
        let end = tailAt + UInt64(e)
        var size = UInt64(tail.u32(e + 12)), at = UInt64(tail.u32(e + 16))
        // Over 4 GB, or over 65,535 files, the true numbers are in a second end record.
        if end >= 20 {
            let pointer = try bytes(fd, end - 20, 20)
            if pointer.u32(0) == 0x0706_4b50 {
                let big = try bytes(fd, pointer.u64(8), 56)
                guard big.u32(0) == 0x0606_4b50 else { throw ZipTrouble.damaged }
                size = big.u64(40)
                at = big.u64(48)
            }
        }
        guard size <= end, size <= 64 << 20 else { throw ZipTrouble.damaged }
        if size == 0 { return [] }
        // Older Macs let the numbers of a zip over 4 GB start again from 0. The
        // list still ends where the end record starts, and files are in order.
        var wrapped = false
        if at > length || (try? bytes(fd, at, 4).u32(0)) != 0x0201_4b50 {
            at = end - size
            wrapped = true
        }
        let list = try bytes(fd, at, Int(size))
        var out: [Entry] = []
        var p = 0, last: UInt64 = 0
        while p + 46 <= list.count, list.u32(p) == 0x0201_4b50 {
            let name = Int(list.u16(p + 28)), extra = Int(list.u16(p + 30)), comment = Int(list.u16(p + 32))
            guard p + 46 + name + extra <= list.count else { throw ZipTrouble.damaged }
            var packed = UInt64(list.u32(p + 20)), real = UInt64(list.u32(p + 24)), header = UInt64(list.u32(p + 42))
            var x = p + 46 + name
            let stop = x + extra
            while x + 4 <= stop {
                let n = Int(list.u16(x + 2))
                guard x + 4 + n <= stop else { break }
                if list.u16(x) == 1 {
                    // Only the numbers that did not fit are here, in this order.
                    var q = x + 4
                    func next(_ v: inout UInt64) {
                        guard v == 0xFFFF_FFFF, q + 8 <= x + 4 + n else { return }
                        v = list.u64(q)
                        q += 8
                    }
                    next(&real)
                    next(&packed)
                    next(&header)
                }
                x += 4 + n
            }
            if wrapped {
                while header < last, header < length { header += 1 << 32 }
                last = header
            }
            let path = String(decoding: list[(p + 46)..<(p + 46 + name)], as: UTF8.self)
            out.append(Entry(path: path, size: real, packed: packed, method: list.u16(p + 10), locked: list.u16(p + 8) & 1 != 0, crc: list.u32(p + 16), header: header))
            p += 46 + name + extra + comment
        }
        guard !out.isEmpty else { throw ZipTrouble.damaged }
        return out
    }

    // MARK: One file

    private static let piece = 256 << 10

    /// Write one file of the zip to `url`. Stops at once if the task is
    /// cancelled, or if there is more in it than the zip said there would be.
    func copy(_ e: Entry, to url: URL) throws {
        guard !e.locked, e.method == 0 || e.method == 8 else { throw ZipTrouble.unsupported }
        let head = try Self.bytes(fd, e.header, 30)
        guard head.u32(0) == 0x0403_4b50 else { throw ZipTrouble.damaged }
        let from = e.header + 30 + UInt64(head.u16(26)) + UInt64(head.u16(28))
        guard from <= length, e.packed <= length - from, e.method == 8 || e.packed == e.size else { throw ZipTrouble.damaged }

        let out = Darwin.open(url.path, O_WRONLY | O_CREAT | O_TRUNC, 0o600)
        guard out >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { Darwin.close(out) }

        let input = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.piece)
        defer { input.deallocate() }
        var read: UInt64 = 0, written: UInt64 = 0
        var crc = crc32(0, nil, 0)

        func fill() throws -> Int {
            try Task.checkCancellation()
            let want = Int(min(UInt64(Self.piece), e.packed - read))
            guard want > 0 else { return 0 }
            let got = pread(fd, input, want, off_t(from + read))
            guard got > 0 else { throw got < 0 ? CocoaError(.fileReadUnknown) : ZipTrouble.damaged }
            read += UInt64(got)
            return got
        }
        func put(_ b: UnsafePointer<UInt8>, _ n: Int) throws {
            guard UInt64(n) <= e.size - written else { throw ZipTrouble.damaged }
            crc = crc32(crc, b, uInt(n))
            var done = 0
            while done < n {
                let w = Darwin.write(out, b + done, n - done)
                guard w > 0 else { throw CocoaError(errno == ENOSPC ? .fileWriteOutOfSpace : .fileWriteUnknown) }
                done += w
            }
            written += UInt64(n)
        }

        if e.method == 0 {
            while true {
                let n = try fill()
                if n == 0 { break }
                try put(input, n)
            }
        } else {
            let output = UnsafeMutablePointer<UInt8>.allocate(capacity: Self.piece)
            defer { output.deallocate() }
            var s = compression_stream(dst_ptr: output, dst_size: 0, src_ptr: UnsafePointer(input), src_size: 0, state: nil)
            // Apple's name for it is zlib; what it reads is the bare deflate a zip holds.
            guard compression_stream_init(&s, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else { throw ZipTrouble.unsupported }
            defer { compression_stream_destroy(&s) }
            s.src_size = 0
            var status = COMPRESSION_STATUS_OK
            while status == COMPRESSION_STATUS_OK {
                if s.src_size == 0 {
                    s.src_size = try fill()
                    s.src_ptr = UnsafePointer(input)
                }
                let last = read == e.packed
                let before = s.src_size
                s.dst_ptr = output
                s.dst_size = Self.piece
                status = compression_stream_process(&s, last ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0)
                let made = Self.piece - s.dst_size
                try put(output, made)
                // Nothing more to give it and nothing came out: it was cut short.
                if status == COMPRESSION_STATUS_OK, last, made == 0, s.src_size == before { throw ZipTrouble.damaged }
            }
            guard status == COMPRESSION_STATUS_END else { throw ZipTrouble.damaged }
        }
        guard written == e.size, UInt32(truncatingIfNeeded: crc) == e.crc else { throw ZipTrouble.damaged }
    }

    private static func bytes(_ fd: Int32, _ at: UInt64, _ count: Int) throws -> [UInt8] {
        guard at <= UInt64(Int64.max) else { throw ZipTrouble.damaged }
        var out = [UInt8](repeating: 0, count: count)
        var have = 0
        while have < count {
            let n = out.withUnsafeMutableBytes { pread(fd, $0.baseAddress! + have, count - have, off_t(at) + off_t(have)) }
            guard n > 0 else { throw n < 0 ? CocoaError(.fileReadUnknown) : ZipTrouble.damaged }
            have += n
        }
        return out
    }
}

/// Numbers in a zip are little end first, at any offset.
private extension [UInt8] {
    func u16(_ i: Int) -> UInt16 { UInt16(self[i]) | UInt16(self[i + 1]) << 8 }
    func u32(_ i: Int) -> UInt32 { UInt32(u16(i)) | UInt32(u16(i + 2)) << 16 }
    func u64(_ i: Int) -> UInt64 { UInt64(u32(i)) | UInt64(u32(i + 4)) << 32 }
}
