import SwiftUI
import PuzzleBoxCore

struct AppPasswordSettings: View {
    var allowsLater = false

    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var password = ""
    @State private var confirm = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        List {
            Section {
                if router.passwordIsSet {
                    SecureField("Текущий пароль", text: $current)
                    SecureField("Новый пароль", text: $password)
                    SecureField("Повторите новый пароль", text: $confirm)
                } else {
                    SecureField("Пароль", text: $password)
                    SecureField("Повторите пароль", text: $confirm)
                }
            } header: {
                Text(router.passwordIsSet ? "Сменить пароль" : "Задать пароль")
            } footer: {
                Text("Пароль приложения шифрует локальные данные. Пароль двухэтапной защиты Telegram остаётся отдельным.")
            }
            if let error {
                Section {
                    Text(error).foregroundStyle(.red)
                }
            }
            Section {
                Button(router.passwordIsSet ? "Сменить пароль" : "Сохранить", action: submit)
                    .disabled(busy)
                if allowsLater && !router.passwordIsSet {
                    Button("Позже") {
                        router.suppressPasswordPrompt = true
                        dismiss()
                    }
                    .disabled(busy)
                }
            }
        }
        .navigationTitle("Настройки")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func submit() {
        guard !busy else { return }
        error = nil
        guard password.count >= 6 else {
            error = VaultError.tooShort.localizedDescription
            return
        }
        guard password == confirm else {
            error = VaultError.mismatch.localizedDescription
            return
        }
        busy = true
        let changing = router.passwordIsSet
        let currentPassword = current
        let newPassword = password
        Task {
            do {
                if changing {
                    try await router.changeAppPassword(from: currentPassword, to: newPassword)
                } else {
                    try await router.setAppPassword(newPassword)
                }
                current = ""
                password = ""
                confirm = ""
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}
