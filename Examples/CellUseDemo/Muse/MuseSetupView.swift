import SwiftUI

struct MuseSetupView: View {
    @Bindable var muse: MuseSession
    @State private var token = MuseTokenVault.read() ?? ""
    @State private var problem = ""
    @StateObject private var peripheral = MuseBLEPeripheral()
    @State private var pairing = false
    @State private var confirmUnpair = false

    var body: some View {
        Form {
            Section {
                SecureField("SDK token (mgst_…)", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Save token in Keychain") {
                    do {
                        try MuseTokenVault.write(token)
                        problem = ""
                    } catch {
                        problem = error.localizedDescription
                    }
                }
            } header: {
                Text("Muse SDK token")
            } footer: {
                Text("The token stays in this iPhone’s Keychain. It is never built into the app. Muse SDK use is personal and non-commercial. Skydive is not endorsed by Meta.")
            }

            Section {
                LabeledContent("Link", value: muse.linkStatus)
                if muse.paired {
                    LabeledContent("Node", value: muse.bridge.nodeId)
                    Button("Connect Muse link") { muse.connectLink() }
                    Button("Unpair Muse", role: .destructive) { confirmUnpair = true }
                } else {
                    Button(pairing ? "Waiting for Muse app…" : "Start MG-ios Bluetooth pairing") {
                        startPairing()
                    }
                    .disabled(pairing)
                    if pairing {
                        Button("Stop pairing", role: .cancel) {
                            peripheral.stop()
                            pairing = false
                        }
                    }
                }
            } header: {
                Text("Pairing")
            } footer: {
                Text("On a second phone, open the Muse app, enable community devices, and add MG-ios. Keep this iPhone nearby until pairing finishes.")
            }

            if !problem.isEmpty {
                Section { Text(problem).foregroundStyle(.red) }
            }
        }
        .navigationTitle("Muse")
        .onAppear {
            peripheral.onPaired = { record in
                let error = muse.bridge.importPairingRecord(record)
                pairing = false
                if let error { problem = error }
                else { muse.connectLink() }
                return error
            }
        }
        .onDisappear { peripheral.stop() }
        .confirmationDialog("Unpair Muse from this iPhone?", isPresented: $confirmUnpair, titleVisibility: .visible) {
            Button("Unpair", role: .destructive) {
                muse.bridge.forget()
                try? MuseTokenVault.clear()
                token = ""
            }
        }
    }

    private func startPairing() {
        do {
            try MuseTokenVault.write(token)
            problem = ""
            pairing = true
            peripheral.start(sdkToken: token)
        } catch {
            problem = error.localizedDescription
        }
    }
}
