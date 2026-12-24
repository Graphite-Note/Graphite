/**
 * File: main.swift
 * ----------------
 * Layer: Command Line
 * Description: The graphite command: runs CommandLineTool on the process's arguments, prints its result and exits with
 *              its code.
 *
 * Authors: Bahey Shalash
 * Version: 0.2
 * Date: 24/12/2026
 */

import Foundation

// What the system logs stays out of the command's own messages: every move, though done, logs that a sandbox extension
// "failed" with "Operation not permitted", which reads as a refusal. The messages still reach the system's log.
setenv("CFLOG_FORCE_DISABLE_STDERR", "1", 1)
CloudDownloads.refuse()
let result = await CommandLineTool(currentDirectory: URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory),
                                   cache: .standard())
    .run(Array(CommandLine.arguments.dropFirst()))
FileHandle.standardOutput.write(Data(result.output.utf8))
FileHandle.standardError.write(Data(result.errorOutput.utf8))
exit(result.exitCode.rawValue)
