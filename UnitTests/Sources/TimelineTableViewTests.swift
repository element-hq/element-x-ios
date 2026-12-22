//
// Copyright 2026 Element Creations Ltd.
//
// SPDX-License-Identifier: AGPL-3.0-only OR LicenseRef-Element-Commercial.
// Please see LICENSE files in the repository root for full details.
//

@testable import ElementX
import SwiftUI
import Testing

@MainActor
struct TimelineTableViewTests {
    private let tableView = RecordingTimelineTableView(frame: CGRect(x: 0, y: 0, width: 400, height: 800), style: .plain)
    
    init() {
        tableView.contentInsetAdjustmentBehavior = .never
        tableView.transform = CGAffineTransform(scaleX: 1, y: -1)
        tableView.contentSize = CGSize(width: 400, height: 4000)
    }
    
    @Test("Scrolling up moves towards older items")
    func scrollUp() {
        tableView.contentOffset.y = 1000
        
        #expect(tableView.accessibilityScroll(.up))
        #expect(tableView.animatedOffsets == [1800])
    }
    
    @Test("Scrolling down moves towards newer items")
    func scrollDown() {
        tableView.contentOffset.y = 1000
        
        #expect(tableView.accessibilityScroll(.down))
        #expect(tableView.animatedOffsets == [200])
    }
    
    @Test("Scrolling stops at the newest and oldest items")
    func scrollIsClamped() {
        tableView.contentOffset.y = 300
        #expect(tableView.accessibilityScroll(.down))
        
        tableView.contentOffset.y = 3000
        #expect(tableView.accessibilityScroll(.up))
        
        #expect(tableView.animatedOffsets == [-1, 3200])
    }
    
    @Test("Scrolling past either end is handled so that UIKit doesn't scroll the wrong way")
    func scrollAtEnds() {
        tableView.contentOffset.y = -1
        #expect(tableView.accessibilityScroll(.down))
        
        tableView.contentOffset.y = 3200
        #expect(tableView.accessibilityScroll(.up))
        
        #expect(tableView.animatedOffsets.isEmpty)
    }
    
    @Test("Other directions are left to UIKit")
    func otherDirections() {
        for direction in [UIAccessibilityScrollDirection.left, .right, .next, .previous] {
            #expect(!tableView.accessibilityScroll(direction))
        }
        #expect(tableView.animatedOffsets.isEmpty)
    }
    
    @Test("A layout change during a scroll can leave no visible page")
    func emptyViewport() {
        tableView.bounds.size.height = 0
        #expect(tableView.accessibilityScrollStatus == L10n.a11yPageN(1))
        #expect(!tableView.accessibilityScroll(.up))
        #expect(tableView.animatedOffsets.isEmpty)
    }
    
    @Test("The scroll status counts pages from the newest items", arguments: [(-1, 1), (799, 2), (1599, 3), (3200, 5)])
    func scrollStatus(offset: CGFloat, page: Int) {
        tableView.contentOffset.y = offset
        #expect(tableView.accessibilityScrollStatus == L10n.a11yPageN(page))
    }
}

private class RecordingTimelineTableView: TimelineTableView {
    private(set) var animatedOffsets = [CGFloat]()
    
    override func setContentOffset(_ contentOffset: CGPoint, animated: Bool) {
        guard animated else { return super.setContentOffset(contentOffset, animated: animated) }
        animatedOffsets.append(contentOffset.y)
    }
}
