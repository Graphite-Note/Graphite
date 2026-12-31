/**
 * File: ProcessorInstructions.swift
 * ---------------------------------
 * Layer: Tests
 * Description: The processor instructions a piece of work takes, which other programs on the Mac hardly change, unlike its time.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 31/12/2026
 */

#if os(macOS)
import Darwin

public enum ProcessorInstructions {
    /// The instructions this process has run on all its threads, in millions; 0 where the system does not count them.
    public static func ofThisProcess() -> Double {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rebound in proc_pid_rusage(getpid(), RUSAGE_INFO_V4, rebound) }
        }
        return result == 0 ? Double(usage.ri_instructions) / 1_000_000 : 0
    }
}
#endif
