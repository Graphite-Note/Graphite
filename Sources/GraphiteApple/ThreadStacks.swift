/**
 * File: ThreadStacks.swift
 * ------------------------
 * Layer: Apple
 * Description: Reads a thread's return addresses while it is suspended, what the thread is doing, and the
 *              names and images of the addresses, for the freeze records.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 15/12/2026
 */

import Foundation
#if canImport(Darwin)
import Darwin
import MachO
#endif

/// Reads a thread's program counter, link register and the return addresses of its frame
/// records while the thread is suspended. Owned by one queue: the frames go into a buffer
/// allocated beforehand, as nothing may be allocated, nor any lock taken that the suspended
/// thread could hold, until it runs again. Memory is read through the kernel
/// (`vm_read_overwrite`), which fails instead of crashing on a stack that went away.
final class ThreadStackReader {
    let capacity: Int
    private let buffer: UnsafeMutablePointer<UInt>

    init(capacity: Int) {
        self.capacity = capacity
        buffer = UnsafeMutablePointer<UInt>.allocate(capacity: capacity)
    }

    deinit { buffer.deallocate() }

    #if canImport(Darwin)
    /// The return addresses of a thread, newest first, at most `maximumFrameCount` (and the
    /// buffer's capacity). Empty when the thread could not be suspended (it ended) or where
    /// this cannot be done. A frame pointer outside the stack's bounds ends the walk.
    func returnAddresses(of thread: thread_act_t, stack: ThreadStackBounds?, maximumFrameCount: Int = .max) -> [UInt] {
        #if arch(arm64)
        let limit = min(maximumFrameCount, capacity)
        guard limit >= 2, thread_suspend(thread) == KERN_SUCCESS else { return [] }
        let count = fillBuffer(from: thread, stack: stack, limit: limit)
        thread_resume(thread)
        return Array(UnsafeBufferPointer(start: buffer, count: count))
        #else
        return []
        #endif
    }

    #if arch(arm64)
    /// Runs while the thread is suspended: no allocation, no lock.
    private func fillBuffer(from thread: thread_act_t, stack: ThreadStackBounds?, limit: Int) -> Int {
        var threadState = arm_thread_state64_t()
        var stateCount = mach_msg_type_number_t(MemoryLayout<arm_thread_state64_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &threadState) { statePointer in
            statePointer.withMemoryRebound(to: natural_t.self, capacity: Int(stateCount)) { rawState in
                thread_get_state(thread, ARM_THREAD_STATE64, rawState, &stateCount)
            }
        }
        guard result == KERN_SUCCESS else { return 0 }
        var count = 0
        buffer[count] = ThreadFrameNames.strippedCodeAddress(UInt(threadState.__pc)); count += 1
        buffer[count] = ThreadFrameNames.strippedCodeAddress(UInt(threadState.__lr)); count += 1
        var framePointer = UInt(threadState.__fp)
        var record: (callerFramePointer: UInt, returnAddress: UInt) = (0, 0)
        while count < limit, framePointer % 8 == 0, framePointer != 0 {
            if let stack, framePointer < stack.lowestAddress || framePointer + 16 > stack.highestAddress { break }
            var readSize: vm_size_t = 0
            let readResult = withUnsafeMutableBytes(of: &record) { recordBytes in
                vm_read_overwrite(mach_task_self_, vm_address_t(framePointer), 16,
                                  vm_address_t(UInt(bitPattern: recordBytes.baseAddress)), &readSize)
            }
            guard readResult == KERN_SUCCESS, readSize == 16 else { break }
            let returnAddress = ThreadFrameNames.strippedCodeAddress(record.returnAddress)
            guard returnAddress != 0 else { break }
            buffer[count] = returnAddress; count += 1
            // Frames go up the stack: a caller's record is above its callee's.
            guard record.callerFramePointer > framePointer else { break }
            framePointer = record.callerFramePointer
        }
        return count
    }
    #endif
    #endif
}

/// Where a thread's stack lies, to stop a walk that leaves it.
struct ThreadStackBounds {
    let lowestAddress: UInt
    let highestAddress: UInt

    #if canImport(Darwin)
    /// The bounds of a POSIX thread's stack. Takes the threads' list lock: call it before
    /// suspending anything.
    init?(of thread: thread_act_t) {
        guard let posixThread = pthread_from_mach_thread_np(thread) else { return nil }
        self.init(posixThread: posixThread)
    }

    init(posixThread: pthread_t) {
        highestAddress = UInt(bitPattern: pthread_get_stackaddr_np(posixThread))
        lowestAddress = highestAddress - UInt(pthread_get_stacksize_np(posixThread))
    }
    #endif
}

/// What a thread was doing when asked: running, or waiting (and in what way), its name and
/// the processor time it has used.
struct ThreadActivity: Equatable {
    enum RunState: String {
        case running, waiting
        /// Waiting in a way that cannot be interrupted, mostly for the disk.
        case waitingUninterruptibly
        case stopped, halted, unknown
    }

    let runState: RunState
    let processorMicroseconds: UInt64
    let name: String

    #if canImport(Darwin)
    /// Asks the kernel, without taking any lock in this process.
    init?(of thread: thread_act_t) {
        var information = thread_extended_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<thread_extended_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &information) { informationPointer in
            informationPointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rawInformation in
                thread_info(thread, thread_flavor_t(THREAD_EXTENDED_INFO), rawInformation, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        runState = Self.runState(information.pth_run_state)
        processorMicroseconds = (information.pth_user_time + information.pth_system_time) / 1_000
        name = withUnsafeBytes(of: information.pth_name) { nameBytes in
            String(decoding: nameBytes.prefix { byte in byte != 0 }, as: UTF8.self)
        }
    }

    private static func runState(_ state: Int32) -> RunState {
        switch state {
        case TH_STATE_RUNNING: .running
        case TH_STATE_WAITING: .waiting
        case TH_STATE_UNINTERRUPTIBLE: .waitingUninterruptibly
        case TH_STATE_STOPPED: .stopped
        case TH_STATE_HALTED: .halted
        default: .unknown
        }
    }
    #endif
}

/// Names return addresses for the records: `image + offset (nearest exported symbol)`, and
/// the images they are in with the load address and UUID that `atos` needs.
enum ThreadFrameNames {
    /// Return addresses saved by system code can carry a pointer authentication code above
    /// the address bits; code in this process sits well below 2^39.
    static func strippedCodeAddress(_ address: UInt) -> UInt {
        address & 0x0000_007F_FFFF_FFFF
    }

    static func hexadecimal(_ address: UInt) -> String {
        String(format: "0x%lx", address)
    }

    #if canImport(Darwin)
    /// `image + offset (symbol)` for an address, with the nearest exported symbol, which for
    /// Graphite's own code is often far off: symbolicate with `atos` and the `images` list.
    static func describe(_ address: UInt) -> String {
        var information = Dl_info()
        guard dladdr(UnsafeRawPointer(bitPattern: address), &information) != 0, let imagePath = information.dli_fname else {
            return hexadecimal(address)
        }
        let imageName = (String(cString: imagePath) as NSString).lastPathComponent
        let offset = address - UInt(bitPattern: information.dli_fbase)
        let symbol = information.dli_sname.map { String(cString: $0) } ?? "?"
        return String(format: "0x%lx %@ + 0x%lx (%@)", address, imageName, offset, symbol)
    }

    /// The images the addresses are in: their name, path, load address and UUID, for `atos -l`.
    static func imagesDescription(of addresses: [UInt]) -> [[String: String]] {
        var seenBases = Set<UInt>()
        var images: [[String: String]] = []
        for address in addresses {
            var information = Dl_info()
            guard dladdr(UnsafeRawPointer(bitPattern: address), &information) != 0, let base = information.dli_fbase,
                  let imagePath = information.dli_fname, seenBases.insert(UInt(bitPattern: base)).inserted else { continue }
            let path = String(cString: imagePath)
            images.append(["name": (path as NSString).lastPathComponent,
                           "path": path,
                           "loadAddress": hexadecimal(UInt(bitPattern: base)),
                           "uuid": imageUUID(at: base) ?? "?"])
        }
        return images
    }

    private static func imageUUID(at base: UnsafeMutableRawPointer) -> String? {
        let header = base.assumingMemoryBound(to: mach_header_64.self)
        guard header.pointee.magic == MH_MAGIC_64 else { return nil }
        var command = UnsafeRawPointer(base).advanced(by: MemoryLayout<mach_header_64>.size)
        for _ in 0..<header.pointee.ncmds {
            let loadCommand = command.assumingMemoryBound(to: load_command.self).pointee
            if loadCommand.cmd == LC_UUID {
                let uuid = command.assumingMemoryBound(to: uuid_command.self).pointee.uuid
                return UUID(uuid: uuid).uuidString
            }
            command = command.advanced(by: Int(loadCommand.cmdsize))
        }
        return nil
    }
    #endif
}
