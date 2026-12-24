import Foundation

/// Plans a Goodnotes notebook's live recordings (`GoodnotesNotebook.recordings`) as `.m4a` files, in the log's order,
/// named "Recording 1", "Recording 2" as Goodnotes shows them. A recording whose audio attachment is not in the log, or
/// names no safe file, is left out and counted. The elements written during a recording keep their times; the log also
/// times elements erased since, which no page has.
public enum GoodnotesRecordingPlanner {
    public static func plan(_ recordings: [GoodnotesRecording]) -> ImportedRecordingsPlan {
        var planned: [ImportedRecording] = []
        var writingTimes: [ImportedTimedElement: ImportedWritingTime] = [:]
        var missingFileCount = 0, timingsNotKept = 0
        for (recordingIndex, recording) in recordings.enumerated() {
            guard let file = recording.audio?.file else {
                missingFileCount += 1
                timingsNotKept += recording.elementTimings.count
                continue
            }
            for timing in recording.elementTimings {
                guard let time = ImportedWritingTime.reading(recordingIndex: planned.count, secondsFromRecordingStart: timing.secondsFromStart,
                                                             durationSeconds: nil) else {
                    timingsNotKept += 1
                    continue
                }
                writingTimes[.element(timing.elementIdentifier)] = time
            }
            planned.append(ImportedRecording(file: ImportedSourceFile(path: file), name: "Recording \(recordingIndex + 1)",
                                             durationSeconds: recording.durationSeconds))
        }
        return ImportedRecordingsPlan(recordings: planned, writingTimes: writingTimes,
                                      report: ImportedRecordingsPlan.report(missingFileCount: missingFileCount, timedElementCount: timingsNotKept))
    }
}
