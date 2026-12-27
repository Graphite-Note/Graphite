/**
 * File: FileListAfterFirstFile.swift
 * ----------------------------------
 * Layer: UI
 * Description: A window that comes up with the file it was left on makes its file list once that file shows, as long as
 *              the list is out of sight: under the note on an iPhone, folded away on an iPad held upright.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 27/12/2026
 */

import SwiftUI

/// `fileList`, or an empty page of its name while it is held back (`DocumentsOnTheirWay.isFileListHeldBack`).
///
/// The list, its bars and its search field were made in a launch's first frame, under the note that covers them. The way
/// back from the note is named after the page. The list is made at once when it comes into sight; after the wait SwiftUI makes
/// it when it next draws that column, on an iPad as late as the sidebar opens. Once made it stays.
struct FileListAfterFirstFile<FileList: View>: View {
    let documentsOnTheirWay: DocumentsOnTheirWay
    let isOutOfSight: Bool
    let title: String
    let fileList: FileList

    var body: some View {
        Group {
            if isOutOfSight && documentsOnTheirWay.isFileListHeldBack { Color.clear.navigationTitle(title) } else { fileList }
        }
        .onChange(of: isOutOfSight, initial: true) { if !isOutOfSight { documentsOnTheirWay.showFileList() } }
    }
}
