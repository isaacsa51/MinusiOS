//
//  View+TapFeedback.swift
//  minus
//

import SwiftUI

extension View {
    /// A light tap of haptic feedback every time `trigger` changes — the
    /// feedback the numpad keys, the budget pill and the controls beside it all
    /// share.
    ///
    /// `.sensoryFeedback` fires only when the value it watches *changes*, so a
    /// tap handler can't just set a flag: tapping the same key twice would
    /// leave it unchanged and stay silent. The caller keeps a counter and bumps
    /// it inside the handler instead — an `Int` that only ever goes up always
    /// changes, so repeated taps on one control each get their own tap.
    ///
    /// It honours the system's haptics setting on its own; nothing here needs
    /// to check it.
    func minusTapFeedback(trigger: some Equatable) -> some View {
        sensoryFeedback(.impact(weight: .light), trigger: trigger)
    }
}
