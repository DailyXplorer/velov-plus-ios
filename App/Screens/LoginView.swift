import SwiftUI
import VelovCore

struct LoginView: View {
    let notice: String?
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var email = ""
    @State private var code = ""
    @State private var pending = false
    @State private var error: String?
    @State private var height: CGFloat = 0
    @FocusState private var focus: Field?

    enum Field { case email, code }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                (Text("Vélo’v").foregroundStyle(Palette.ink) + Text("+").foregroundStyle(Palette.red)).typo(.title(.display))
                    .accessibilityAddTraits(.isHeader)
                Text("Connectez-vous avec vos identifiants Vélo’v.").typo(.body(.lead)).foregroundStyle(Palette.inkSoft)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Space.label)
                if let notice {
                    Text(notice).typo(.body(.base)).foregroundStyle(Palette.ink).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card(.mist, compact: true)
                        .announced(notice)
                        .padding(.top, Space.actions)
                }
                VStack(alignment: .leading, spacing: Space.field) {
                    field("Adresse e-mail") {
                        TextField("", text: $email)
                            .textContentType(.username).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .submitLabel(.next).focused($focus, equals: .email).onSubmit { focus = .code }
                            .accessibilityLabel("Adresse e-mail")
                    }
                    field("Code secret") {
                        SecureField("", text: $code)
                            .textContentType(.password).keyboardType(.numberPad).focused($focus, equals: .code)
                            .onChange(of: code) { _, value in
                                let digits = String(value.filter(\.isNumber).prefix(6))
                                if digits != value { code = digits }
                            }
                            .accessibilityLabel("Code secret")
                    }
                    if let error { FormError(error) }
                    PillButton("Se connecter", pending: pending, fullWidth: true) { submit() }
                        .disabled(email.trimmingCharacters(in: .whitespaces).isEmpty || code.isEmpty)
                }
                .padding(.top, Space.actions)
                TextLink(title: "Code oublié\u{a0}?", hint: "Ouvre le site Vélo’v") {
                    if let url = URL(string: "https://velov.grandlyon.com/") { openURL(url) }
                }
                .padding(.top, Space.label)
                PillButton(variant: .ghost, fullWidth: true, action: { Task { await model.continueAsGuest() } }) {
                    ButtonIcon(.mapPin)
                    Text("Continuer sans compte")
                }
                .disabled(pending)
            }
            .frame(maxWidth: 340)
            .padding(.horizontal, Layout.margin).padding(.vertical, Space.actions)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
        .background(Palette.white)
        .task {
            if model.snapshot == .loginError { error = Messages.credentials }
        }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Space.label) {
            Text(label).typo(.caps(.label)).foregroundStyle(Palette.inkSoft).accessibilityHidden(true)
            content()
                .typo(.body(.input))
                .foregroundStyle(Palette.ink)
                .disabled(pending)
                .fieldPill()
        }
    }

    private func submit() {
        guard !pending else { return }
        guard code.count == 6 else { return error = "Votre code secret n’est pas complet." }
        error = nil
        pending = true
        focus = nil
        Task {
            defer { pending = false }
            do {
                try await model.signIn(email: email.trimmingCharacters(in: .whitespaces), code: code)
                code = ""
            } catch let failure {
                Haptics.refused()
                error = LoadFailure(failure, Messages.loginOffline).message
            }
        }
    }
}
