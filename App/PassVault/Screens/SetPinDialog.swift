import DesignKit
import Engine
import SwiftUI

struct SetPinDialog: View {
    let model: AppModel
    let toasts: ToastCenter
    let onClose: () -> Void

    @State private var pin = ""
    @State private var showsPin = false
    /// The reference ticks this for an account with a master password.
    @State private var asksForMasterPassword = true
    @State private var problem: String?
    @State private var isSaving = false
    @FocusState private var isPinFocused: Bool

    var body: some View {
        BWDialog(title: BWText["unlockWithPin"], symbol: "lock.fill", onClose: close) {
            VStack(alignment: .leading, spacing: 14) {
                Text(BWText["setYourPinCode"])
                    .fixedSize(horizontal: false, vertical: true)
                BWFormField(BWText["pin"], isRequired: true, isFocused: isPinFocused, error: problem, bottomMargin: 0) {
                    BWTextInput(text: $pin, isSecure: !showsPin, isMonospaced: true)
                        .focused($isPinFocused)
                        .onSubmit(submit)
                } suffix: {
                    BWIconButton(showsPin ? .eyeSlash : .eye, label: BWText["toggleVisibility"], size: .small) {
                        showsPin.toggle()
                        isPinFocused = true
                    }
                }
                Toggle(BWText["lockWithMasterPassOnRestart1"], isOn: $asksForMasterPassword)
                    .toggleStyle(.checkbox)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } footer: {
            if isSaving {
                ProgressView().controlSize(.small)
                Text(BWText["loading"])
            }
            BWButton(BWText["cancel"], isBlock: false, action: close)
            BWButton(BWText["ok"], kind: .primary, isBlock: false, action: submit)
        }
        .onAppear { isPinFocused = true }
        .disabled(isSaving)
        .onExitCommand(perform: close)
        .onChange(of: pin) { problem = nil }
    }

    private func submit() {
        guard !isSaving else { return }
        guard !pin.trimmingCharacters(in: .whitespaces).isEmpty else {
            problem = BWText["inputRequired"]
            return
        }
        guard pin.count >= Engine.minimumPinLength else {
            problem = BWText["inputMinLength", String(Engine.minimumPinLength)]
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                try await model.setPin(pin, asksForMasterPasswordAfterRestart: asksForMasterPassword)
                onClose()
            } catch {
                toasts.show(.error, title: BWText["errorOccurred"], message: BWText["unexpectedError"])
            }
        }
    }

    private func close() {
        if !isSaving { onClose() }
    }
}
