//
//  RadialMenuActionItemView.swift
//  Loop
//
//  Created by Kai Azim on 2025-12-08.
//

import Defaults
import Luminare
import SwiftUI

struct RadialMenuActionItemView: View {
    // Redraws when what it links to changes
    @Default(.keybinds) private var keybinds
    @Default(.gestures) private var gestures
    @Default(.radialMenuActions) private var radialMenuActions
    @Default(.enableRadialMenuCustomization) private var enableRadialMenuCustomization

    @State private var action: RadialMenuBinding
    @Binding private var externalAction: RadialMenuBinding
    private let moveUp: () -> ()
    private let moveDown: () -> ()

    @State private var isActionPickerPresented = false
    @State private var isConfiguringCustom = false
    @State private var isConfiguringCycle = false

    init(
        _ action: Binding<RadialMenuBinding>,
        moveUp: @escaping () -> (),
        moveDown: @escaping () -> ()
    ) {
        self.action = action.wrappedValue
        self._externalAction = action
        self.moveUp = moveUp
        self.moveDown = moveDown
    }

    private var linkResolver: BindingLinkResolver {
        .current
    }

    private var resolvedAction: WindowAction? {
        action.target.resolvedAction(with: linkResolver)
    }

    private var actionBinding: Binding<WindowAction> {
        Binding(
            get: { action.target.editableAction(with: linkResolver) ?? WindowAction(.noAction) },
            set: { action.target.saveEdited($0) }
        )
    }

    private var pickerSelection: Binding<ActionPickerView.Item> {
        Binding(
            get: { action.target.pickerItem(with: linkResolver) },
            set: { item in
                guard let direction = action.target.pick(item) else { return }
                isConfiguringCustom = direction.isCustomizable
                isConfiguringCycle = direction == .cycle
            }
        )
    }

    var body: some View {
        BindingRow {
            actionSelection
        } trailing: {
            HStack(spacing: 8) {
                Button(action: moveUp) {
                    Image(systemName: "arrow.up")
                        .frame(width: 27, height: 27)
                        .font(.callout)
                        .contentShape(.rect)
                }
                .luminareContentSize(aspectRatio: 1.0, contentMode: .fit, hasFixedHeight: true)
                .luminareRoundingBehavior(top: true, bottom: true)

                Button(action: moveDown) {
                    Image(systemName: "arrow.down")
                        .frame(width: 27, height: 27)
                        .font(.callout)
                        .contentShape(.rect)
                }
                .luminareContentSize(aspectRatio: 1.0, contentMode: .fit, hasFixedHeight: true)
                .luminareRoundingBehavior(top: true, bottom: true)
            }
        }
        .padding(.horizontal, 12)
        .onChange(of: action) { externalAction = $0 }
        // An edit made through a link from another row changes this one's binding directly
        .onChange(of: externalAction) { if $0 != action { action = $0 } }
    }

    private var actionSelection: some View {
        actionIndicator
            .luminarePopover(
                isPresented: $isActionPickerPresented,
                arrowEdge: .top,
                attachmentAnchor: .topLeading,
                shouldHideAnchor: true,
                shouldAnimate: false
            ) {
                ActionPickerView(selection: pickerSelection, owner: action.identity)
                    .frame(width: 300, height: 300)
            }
            .onChange(of: isActionPickerPresented) { _ in
                if !isActionPickerPresented {
                    PickerListEventMonitorManager.shared.removeAllMonitors()
                }
            }
    }

    private var actionIndicator: some View {
        HStack(spacing: 2) {
            Button {
                isActionPickerPresented.toggle()
            } label: {
                BindingActionLabel(action: resolvedAction, link: action.target.link)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
            .luminareContentSize(contentMode: .fit, hasFixedHeight: true, isCompressible: true)
            .luminareRoundingBehavior(top: true, bottom: true)
            .luminareFilledStates([.hovering, .pressed])
            .luminareBorderedStates(.hovering)
            .luminareMinHeight(24)
            .help("Customize this radial menu action.")
            .padding(.leading, -4)

            if let info = resolvedAction?.direction.infoText {
                LuminareToolTip(systemImage: "info.circle.fill", text: info)
            }

            if let link = action.target.link {
                BindingLinkBadge(kind: link.kind) { action.target.unlink(with: linkResolver) }
            }

            Group {
                if let resolvedAction {
                    if resolvedAction.direction.isCustomizable {
                        Button {
                            isConfiguringCustom = true
                        } label: {
                            Image(systemName: "slider.horizontal.3")
                        }
                        .buttonStyle(LuminareIconButtonStyle(isActive: isConfiguringCustom))
                        .luminareModal(isPresented: $isConfiguringCustom) {
                            if resolvedAction.direction == .custom {
                                CustomActionConfigurationView(
                                    action: actionBinding,
                                    isPresented: $isConfiguringCustom
                                )
                                .frame(width: 400)
                            } else {
                                StashActionConfigurationView(
                                    action: actionBinding,
                                    isPresented: $isConfiguringCustom
                                )
                                .frame(width: 400)
                            }
                        }
                        .luminareModalCornerRadius(24)
                        .help("Customize this action’s custom frame.")
                    }

                    if resolvedAction.direction == .cycle {
                        Button {
                            isConfiguringCycle = true
                        } label: {
                            Image(systemName: "repeat")
                        }
                        .buttonStyle(LuminareIconButtonStyle(isActive: isConfiguringCycle))
                        .luminareModal(isPresented: $isConfiguringCycle) {
                            CycleActionConfigurationView(
                                action: actionBinding,
                                isPresented: $isConfiguringCycle
                            )
                            .frame(width: 400)
                        }
                        .luminareModalCornerRadius(24)
                        .help("Customize what this action cycles through.")
                    }
                }
            }
            .font(.title3)
        }
    }
}
