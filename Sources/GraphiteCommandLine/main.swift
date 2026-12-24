/**
 * File: main.swift
 * ----------------
 * Layer: Command Line
 * Description: The graphite command: runs CommandLineTool on the process's arguments, prints its result and exits with
 *              its code.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 23/12/2026
 */

import Foundation

CloudDownloads.refuse()
let result = await CommandLineTool(currentDirectory: URL(filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory),
                                   cache: .standard())
    .run(Array(CommandLine.arguments.dropFirst()))
FileHandle.standardOutput.write(Data(result.output.utf8))
FileHandle.standardError.write(Data(result.errorOutput.utf8))
exit(result.exitCode.rawValue)
