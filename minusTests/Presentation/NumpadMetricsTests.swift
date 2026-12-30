//
//  NumpadMetricsTests.swift
//  minusTests
//

import CoreGraphics
import Testing
@testable import minus

struct NumpadMetricsTests {
    @Test("Keys stay round on an upright iPhone", arguments: [
        CGSize(width: 375, height: 647),
        CGSize(width: 390, height: 763),
        CGSize(width: 402, height: 778),
        CGSize(width: 440, height: 860)
    ])
    func roundOnIPhone(screen: CGSize) {
        let keyWidth = (screen.width - 32 - 36) / 4
        let keyHeight = NumpadMetrics.keyHeight(forHeight: NumpadMetrics.height(in: screen))
        #expect(abs(keyHeight - keyWidth) < 0.01)
    }

    @Test("The numpad leaves room for the amount on every iPad", arguments: [
        CGSize(width: 744, height: 1089), CGSize(width: 1133, height: 700),
        CGSize(width: 1032, height: 1332), CGSize(width: 1376, height: 988)
    ])
    func fitsOnIPad(screen: CGSize) {
        let height = NumpadMetrics.height(in: screen)
        #expect(height <= screen.height * 0.68)
        #expect(NumpadMetrics.keyHeight(forHeight: height) >= NumpadMetrics.minKeyHeight)
    }

    @Test("Beside the amount, the keyboard never squashes the keys")
    func sideBySide() {
        let open = NumpadMetrics.sideHeight(in: CGSize(width: 750, height: 160))
        #expect(NumpadMetrics.keyHeight(forHeight: open) == NumpadMetrics.minKeyHeight)
    }
}
