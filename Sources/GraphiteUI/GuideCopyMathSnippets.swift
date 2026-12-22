/**
 * File: GuideCopyMathSnippets.swift
 * ---------------------------------
 * Layer: UI
 * Description: The Guide's words on Math Snippets: short triggers that become LaTeX, and the keys that act inside a formula.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

import Foundation

enum GuideMathSnippetsCopy {
    static let mathSnippets = GuideTopicContent(
        systemImage: CorePlugin.mathSnippets.systemImage,
        title: CorePlugin.mathSnippets.title,
        summary: "Type formulas fast: short triggers become LaTeX as you type, as in Obsidian's LaTeX Suite. It is off until you switch it on.",
        steps: [
            GuideStep("Turn on **Math Snippets** in Settings › Core Plugins."),
            GuideStep("Type mk for a formula in the line, or dm for one on lines of its own. The cursor is placed between the dollar signs."),
            GuideStep("Inside a formula, type @a for alpha, sq for a square root, or x/ for a fraction. This is what x/y, then Tab, then +@a gives:",
                      example: "$\\frac{x}{y}+\\alpha$"),
            GuideStep(GuideBasicsCopy.forPlatform(
                touch: "Tab moves to the next place to fill, then out of the formula. While you are in a formula the bar above the keyboard has a "
                    + "**Tab** key; touch and hold it to go back.",
                mac: "Tab moves to the next place to fill, then out of the formula. Shift-Tab goes back.")),
            GuideStep("Type pmat for a matrix. Tab starts the next column, Return the next row, and Shift-Return leaves the matrix."),
            GuideStep("Read or change the triggers in Settings › Core Plugins › **Math Snippets** › **Edit Snippets…**. " +
                      "A vault that has LaTeX Suite uses the plugin's own snippets, and what you change there is there in Obsidian too.")
        ],
        tips: ["Undo right after a trigger expanded gives the trigger back.",
               "A preview of the formula shows beside the line while you type it. Switch it off on the same settings page."])
}
