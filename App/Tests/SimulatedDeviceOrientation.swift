/**
 * File: SimulatedDeviceOrientation.swift
 * --------------------------------------
 * Layer: Tests
 * Description: Turns the simulated device a hosted test runs on, as Simulator's Rotate command does.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

#if os(iOS)
import UIKit
import Darwin

/// Simulator's Rotate command is a message to the simulated system's event port (`PurpleWorkspacePort`). A process of the
/// simulated device can send the same one, so a recording needs neither the Simulator app nor a tool outside. The names
/// looked up are the test bundle's only, never the app's.
enum SimulatedDeviceOrientation {
    private typealias LookUpPort = @convention(c) (mach_port_t, UnsafePointer<CChar>, UnsafeMutablePointer<mach_port_t>) -> kern_return_t

    /// The message's layout, by byte offset: a graphics event with one word of its own, the orientation.
    private enum Message {
        static let size = 112
        static let identifier: mach_msg_id_t = 0x7B
        static let eventTypeOffset = 0x18
        static let detailSizeOffset = 0x48
        static let detailOffset = 0x4C
        /// "The device's orientation changed", from the host.
        static let orientationChanged: UInt32 = 50 | 0x20000
    }

    /// Whether the message was sent; the scene turns a moment later.
    @discardableResult
    static func turn(to orientation: UIDeviceOrientation) -> Bool {
        let handle = UnsafeMutableRawPointer(bitPattern: -2) // RTLD_DEFAULT
        guard let lookUpSymbol = dlsym(handle, "bootstrap_look_up") else { return false }
        var bootstrapPort = mach_port_t(MACH_PORT_NULL)
        guard task_get_special_port(mach_task_self_, TASK_BOOTSTRAP_PORT, &bootstrapPort) == KERN_SUCCESS else { return false }
        var eventPort = mach_port_t(MACH_PORT_NULL)
        let lookUp = unsafeBitCast(lookUpSymbol, to: LookUpPort.self)
        guard lookUp(bootstrapPort, "PurpleWorkspacePort", &eventPort) == KERN_SUCCESS else { return false }

        let message = UnsafeMutableRawPointer.allocate(byteCount: Message.size, alignment: 8)
        defer { message.deallocate() }
        message.initializeMemory(as: UInt8.self, repeating: 0, count: Message.size)
        let header = message.assumingMemoryBound(to: mach_msg_header_t.self)
        header.pointee.msgh_bits = mach_msg_bits_t(MACH_MSG_TYPE_COPY_SEND)
        header.pointee.msgh_size = mach_msg_size_t(Message.size)
        header.pointee.msgh_remote_port = eventPort
        header.pointee.msgh_id = Message.identifier
        message.storeBytes(of: Message.orientationChanged, toByteOffset: Message.eventTypeOffset, as: UInt32.self)
        message.storeBytes(of: 4, toByteOffset: Message.detailSizeOffset, as: UInt32.self)
        message.storeBytes(of: UInt32(orientation.rawValue), toByteOffset: Message.detailOffset, as: UInt32.self)
        return mach_msg(header, MACH_SEND_MSG | MACH_SEND_TIMEOUT, mach_msg_size_t(Message.size), 0, mach_port_name_t(MACH_PORT_NULL), 1_000,
                        mach_port_name_t(MACH_PORT_NULL)) == MACH_MSG_SUCCESS
    }
}
#endif
