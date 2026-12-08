import SwiftUI

struct LoginView: View {
    var isLoading: Bool
    var errorMessage: String?
    var onLogin: (String, String) -> Void

    @State private var identifier = ""
    @State private var password = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer()
                Image(systemName: "steeringwheel")
                    .font(.system(size: 54, weight: .medium))
                    .foregroundStyle(.tint)
                Text("Driver Karma")
                    .font(.largeTitle.bold())

                VStack(spacing: 12) {
                    TextField("Username or driver's licence number", text: $identifier)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textFieldStyle(.roundedBorder)

                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .textFieldStyle(.roundedBorder)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button {
                        onLogin(identifier, password)
                    } label: {
                        HStack {
                            if isLoading {
                                ProgressView().tint(.white)
                            }
                            Text(isLoading ? "Signing in…" : "Log in")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(isLoading || identifier.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || password.isEmpty)
                }
                .padding(.top, 24)

                Spacer()
            }
            .padding(24)
            .navigationBarHidden(true)
        }
    }
}
