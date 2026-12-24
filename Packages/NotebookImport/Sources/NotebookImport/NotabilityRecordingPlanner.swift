import Foundation

/// Plans a Notability note's recordings (`Recordings/library.plist`) as `.m4a` files, in the library's order, each named
/// by its name in the library ("Recording 1"). A recording whose library entry names no safe file is left out and
/// counted. The curves written during a recording keep their times.
public enum NotabilityRecordingPlanner {
    public static func plan(_ note: NotabilityNote) -> ImportedRecordingsPlan {
        var planned: [ImportedRecording] = []
        var plannedIndexByIdentifier: [Int: Int] = [:]
        var missingFileCount = 0
        for (recordingIndex, recording) in note.recordings.enumerated() {
            guard let file = recording.file else {
                missingFileCount += 1
                continue
            }
            let name = ImportedRecording.fileName(from: recording.name, fallback: "Recording \(recordingIndex + 1)")
            if let identifier = recording.identifier { plannedIndexByIdentifier[identifier] = planned.count }
            planned.append(ImportedRecording(file: ImportedSourceFile(path: file), name: name, durationSeconds: recording.durationSeconds,
                                             startDate: recording.creationDate))
        }
        var writingTimes: [ImportedTimedElement: ImportedWritingTime] = [:]
        var eventsNotKept = 0
        for event in note.playbackEvents {
            // The curve was erased since: nothing of the note is left to time.
            guard let curveIndex = event.curveIndex else { continue }
            guard let recordingIndex = plannedIndexByIdentifier[event.recordingIdentifier],
                  let time = ImportedWritingTime.reading(recordingIndex: recordingIndex, secondsFromRecordingStart: event.secondsFromRecordingStart,
                                                         durationSeconds: event.durationSeconds) else {
                eventsNotKept += 1
                continue
            }
            writingTimes[.curve(curveIndex)] = time
        }
        return ImportedRecordingsPlan(recordings: planned, writingTimes: writingTimes,
                                      report: ImportedRecordingsPlan.report(missingFileCount: missingFileCount, timedElementCount: eventsNotKept))
    }
}
