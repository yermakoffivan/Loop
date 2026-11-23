//
//  CycleStepItemView.swift
//  Loop
//
//  Created by Kai Azim on 2026-11-23.
//

import Defaults
import Luminare
import SwiftUI

struct CycleStepItemView: View {
    // Redraws when what it links to changes
    @Default(.keybinds) private var keybinds
    @Default(.gestures) private var gestures
    @Default(.radialMenuActions) private var radialMenuActions
    @Default(.enableRadialMenuCustomization) private var enableRadialMenuCustomization

    @Binding var step: CycleBinding
    let index: Int

    var body: some View {
        BindingRow(trailingSpacing: 6) {
            BindingActionSelection(
                target: $step.target,
                owner: nil,
                linkResolver: .current,
                help: "Customize this step’s action."
            )
        } trailing: {
            Text("\(index)")
                .frame(width: 27, height: 27)
                .luminareSurface()
                .luminareCornerRadius(8)
        }
        .padding(.horizontal, 12)
    }
}
