//
//  FeatureLabScreen.swift
//  minus
//

import SwiftUI

/// Switches for behaviour that isn't settled yet.
///
/// Only flags that change something real live here. A lab full of toggles that
/// do nothing is worse than no lab: it teaches the user that nothing here
/// works.
struct FeatureLabScreen: View {
    @AppStorage("invertHistoryOrder") private var invertHistoryOrder = false
    @State private var didResetTips = false

    var body: some View {
        Form {
            Section {
                Toggle("Oldest first in history", isOn: $invertHistoryOrder)
            } footer: {
                Text("Lists the history from the oldest day down, instead of starting with today.")
            }

            Section {
                Button("Show tips again") {
                    for key in HintTipKey.all {
                        UserDefaults.standard.removeObject(forKey: key)
                    }
                    withAnimation { didResetTips = true }
                }

                if didResetTips {
                    Label("Tips will show again next time you open each screen.", systemImage: "checkmark.circle")
                        .font(.footnote)
                        .foregroundStyle(Color.minus.primaryAction)
                }
            } header: {
                Text("Tips")
            } footer: {
                Text("Brings back the one-time hints you've dismissed around the app.")
            }
        }
        .navigationTitle("Feature lab")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview {
    NavigationStack { FeatureLabScreen() }
}
