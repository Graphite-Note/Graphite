/**
 * File: RepeatingTaskTicks.swift
 * ------------------------------
 * Layer: UI
 * Description: The edit of a tick with the next occurrence of the repeating task it ticks, the same for every way of ticking:
 *              the checkbox in Live Preview and in Reading, Toggle checkbox status, a block's menu and Reminders.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import Foundation
import GraphiteCore

extension MarkdownTextEdit {
    /// The same edit, with the next occurrence written above each repeating task it ticks (`RepeatingTasks`). The Tasks plugin
    /// makes its own only from its command and its query blocks, which do not come through here, so there is never a second one.
    func addingNextOccurrences(in text: NSString, doneOn completionDay: CalendarDay = CalendarDay(.now, in: .vaultDays)) -> MarkdownTextEdit {
        RepeatingTasks.addingNextOccurrences(to: self, in: text, doneOn: completionDay)
    }
}
