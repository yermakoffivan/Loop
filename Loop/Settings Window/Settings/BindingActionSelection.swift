//
//  BindingActionSelection.swift
//  Loop
//
//  Created by Kai Azim on 2026-11-23.
//

import Luminare
import SwiftUI

/// The action a keybind or cycle step runs: a button that opens the action picker, with its info, link and editors beside it
struct BindingActionSelection: View {
    @Binding var target: BindingTarget
    /// `nil` for a cycle step
    let owner: BindingIdentity?
    let linkResolver: BindingLinkResolver
    let help: LocalizedStringKey

    @State private var isActionPickerPresented = false
    @State private var isConfiguringCustom = false
    @State private var isConfiguringCycle = false

    private var editableAction: Binding<WindowAction> {
        Binding(
            get: { target.editableAction(with: linkResolver) ?? WindowAction(.noAction) },
            set: { target.saveEdited($0) }
        )
    }

    private var pickerSelection: Binding<ActionPickerView.Item> {
        Binding(
            get: { target.pickerItem(with: linkResolver) },
            set: { item in
                guard let direction = target.pick(item) else { return }
                isConfiguringCustom = direction.isCustomizable
                isConfiguringCycle = direction == .cycle
            }
        )
    }

    var body: some View {
        actionIndicator
            .luminarePopover(
                isPresented: $isActionPickerPresented,
                arrowEdge: .top,
                attachmentAnchor: .topLeading,
                shouldHideAnchor: true,
                shouldAnimate: false
            ) {
                ActionPickerView(selection: pickerSelection, owner: owner, isInCycle: owner == nil)
                    .frame(width: 300, height: 300)
            }
            .onChange(of: isActionPickerPresented) { _ in
                if !isActionPickerPresented {
                    PickerListEventMonitorManager.shared.removeAllMonitors()
                }
            }
    }

    private var actionIndicator: some View {
        let action = target.resolvedAction(with: linkResolver)

        return HStack(spacing: 2) {
            Button {
                isActionPickerPresented.toggle()
            } label: {
                BindingActionLabel(action: action, link: target.link)
                    // Keeps a truncated name against the leading edge, rather than centered in the button
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            }
            .luminareContentSize(contentMode: .fit, hasFixedHeight: true, isCompressible: true)
            .luminareRoundingBehavior(top: true, bottom: true)
            .luminareFilledStates([.hovering, .pressed])
            .luminareBorderedStates(.hovering)
            .luminareMinHeight(24)
            .help(help)
            .padding(.leading, -4)

            if let info = action?.direction.infoText {
                LuminareToolTip(systemImage: "info.circle.fill", text: info)
            }

            if let link = target.link {
                BindingLinkBadge(kind: link.kind) { target.unlink(with: linkResolver) }
            }

            Group {
                if let action, action.direction.isCustomizable {
                    Button {
                        isConfiguringCustom = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .buttonStyle(.luminareIcon(isActive: isConfiguringCustom))
                    .luminareModal(isPresented: $isConfiguringCustom) {
                        if action.direction == .custom {
                            CustomActionConfigurationView(action: editableAction, isPresented: $isConfiguringCustom)
                                .frame(width: 400)
                        } else {
                            StashActionConfigurationView(action: editableAction, isPresented: $isConfiguringCustom)
                                .frame(width: 400)
                        }
                    }
                    .luminareModalCornerRadius(24)
                    .help("Customize this action’s custom frame.")
                }

                if action?.direction == .cycle {
                    Button {
                        isConfiguringCycle = true
                    } label: {
                        Image(systemName: "repeat")
                    }
                    .buttonStyle(.luminareIcon(isActive: isConfiguringCycle))
                    .luminareModal(isPresented: $isConfiguringCycle) {
                        CycleActionConfigurationView(action: editableAction, isPresented: $isConfiguringCycle)
                            .frame(width: 400)
                    }
                    .luminareModalCornerRadius(24)
                    .help("Customize what this action cycles through.")
                }
            }
            .font(.title3)
        }
    }
}

/// An action's icon and name, or what a link that leads nowhere lost
struct BindingActionLabel: View {
    let action: WindowAction?
    let link: BindingLink?

    var body: some View {
        HStack(spacing: 8) {
            if let action {
                IconView(action: action)

                Text(action.getName())
                    .fontWeight(.regular)
                    .lineLimit(1)
            } else {
                Image(systemName: "bolt.horizontal.fill")
                    .foregroundStyle(.secondary)

                Text(missingLinkTitle)
                    .fontWeight(.regular)
                    .lineLimit(1)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var missingLinkTitle: String {
        switch link?.kind {
        case .keybind, nil: String(localized: "Linked keybind not found")
        case .gesture: String(localized: "Linked gesture not found", comment: "Shown for an action that links to a gesture that was removed")
        case .radialMenu: String(localized: "Linked radial menu action not found", comment: "Shown for an action that links to a radial menu action that was removed")
        }
    }
}

// MARK: - Editing

/// What the rows of keybinds, gestures, radial menu actions and cycle steps share for editing what they run
@MainActor
extension BindingTarget {
    /// A link saves the edit to the binding it links to
    mutating func saveEdited(_ action: WindowAction) {
        if let link {
            BindingStore.save(action, through: link)
        } else {
            self = .action(action)
        }
    }

    /// A link changes the binding it links to, and is only unlinked with its link button.
    /// Returns the picked direction, so the row can open its editor.
    mutating func pick(_ item: ActionPickerView.Item) -> WindowDirection? {
        switch item {
        case let .binding(identity):
            self = .link(BindingStore.link(to: identity))
            return nil
        case let .direction(direction):
            if let link, BindingStore.save(direction, through: link) {
                return direction
            }

            var action = action ?? WindowAction(.noAction)
            action.pick(direction)
            self = .action(action)
            return direction
        }
    }

    /// Keeps running what the link ran, as an action of its own
    mutating func unlink(with resolver: BindingLinkResolver) {
        guard let link else {
            return
        }

        self = .action((resolver.editableAction(for: link) ?? WindowAction(.noAction)).detached())
    }
}
