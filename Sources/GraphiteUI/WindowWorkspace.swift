/**
 * File: WindowWorkspace.swift
 * ---------------------------
 * Layer: UI
 * Description: Makes a window's workspace once, the first time the window is drawn.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 21/12/2026
 */

/// Holds a window's workspace for its scene. The scene keeps this in state and asks for the workspace as it is first
/// drawn, so the window's first frame shows Graphite: made when an empty first view appeared, the workspace left one blank
/// frame. Making it in the scene view's initializer would build one each time SwiftUI makes the view's value again.
@MainActor
final class WindowWorkspace {
    private var workspace: WorkspaceModel?

    /// `nonisolated`, as SwiftUI makes a state's first value where it makes the view.
    nonisolated init() {}

    func workspace(orMake makeWorkspace: () -> WorkspaceModel) -> WorkspaceModel {
        if let workspace { return workspace }
        let newWorkspace = makeWorkspace()
        workspace = newWorkspace
        return newWorkspace
    }
}
