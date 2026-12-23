/**
 * File: CommunityPluginHostChosenActionTests.swift
 * ------------------------------------------------
 * Layer: Tests
 * Description: What the person is told when something they chose in a community plugin fails.
 *
 * Authors: Bahey Shalash
 * Version: 0.1
 * Date: 22/12/2026
 */

import XCTest
import GraphiteCore
@testable import GraphiteUI
import GraphiteTestSupport

/// A plugin that fails at what the person chose: a command said so, a ribbon button did nothing at all.
@MainActor
final class CommunityPluginHostChosenActionTests: XCTestCase {
    private let testBed = CommunityPluginHostTestBed()
    private static let failingPluginSource = """
        'use strict';
        const { Plugin } = require('obsidian');
        module.exports = class FailingPlugin extends Plugin {
            async onload() {
                this.addCommand({ id: 'break', name: 'Break', callback: () => { throw new Error('no calendar'); } });
                this.addRibbonIcon('calendar', 'Open calendar', () => { throw new Error('no calendar'); });
            }
        };
        """

    override func tearDown() async throws {
        await testBed.tearDown()
    }

    func testAFailingRibbonButtonIsToldLikeAFailingCommand() async throws {
        let workspace = try await testBed.workspaceWithRunningPlugins([("failing", Self.failingPluginSource)])
        let host = workspace.communityPlugins
        try await testBed.runCommand("break", of: "failing", in: workspace)
        try await waitUntil("the ribbon button is listed") { !host.ribbonActions.isEmpty }

        await host.run(try XCTUnwrap(host.ribbonActions.first))

        let messages = host.notices.map(\.message)
        XCTAssertTrue(messages.contains { message in message.hasSuffix("failed: no calendar") && message.contains("Break") }, "\(messages)")
        XCTAssertTrue(messages.contains("“Open calendar” failed: no calendar"), "\(messages)")
    }
}
