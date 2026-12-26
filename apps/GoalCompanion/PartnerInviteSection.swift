import GoalKit
import SwiftUI

/// Create a code for your partner, or enter theirs.
struct PartnerInviteSection: View {
    @Environment(AppModel.self) private var model
    @State private var invite: Invite?
    @State private var code = ""
    @State private var accepted = false

    var body: some View {
        Section {
            if let invite {
                VStack(alignment: .leading, spacing: 4) {
                    Text(invite.code).font(.largeTitle.monospaced().bold()).textSelection(.enabled)
                    Text("Send this to your partner. It lets them see your data (read-only) and expires \(invite.expiresAt.formatted(date: .abbreviated, time: .omitted)).")
                        .font(.caption).foregroundStyle(.secondary)
                    ShareLink(item: "My Golazo invite code: \(invite.code)")
                }
            } else {
                Button("Create an invite code") {
                    Task { invite = await model.createInvite() }
                }
            }
            HStack {
                TextField("Partner's code", text: $code)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.body.monospaced())
                Button("Add") {
                    Task {
                        accepted = await model.acceptInvite(code: code)
                        if accepted { code = "" }
                    }
                }
                .disabled(code.count < 6)
            }
            if accepted {
                Label("Added. You can now see their goals.", systemImage: "checkmark.circle").foregroundStyle(.green)
            }
        } header: {
            Text("Share")
        } footer: {
            Text("Sharing is one-way per code. For two-way sharing, each of you creates a code and enters the other's. Adding a new partner's code replaces your current partner.")
        }
    }
}
