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
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.password)
                    SecureField("Новый пароль", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.newPassword)
                    SecureField("Повторите новый пароль", text: $confirm)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.newPassword)
                } else {
                    SecureField("Пароль", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.newPassword)
                    SecureField("Повторите пароль", text: $confirm)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .textContentType(.newPassword)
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
            if !allowsLater {
                Section {
                    Picker("Версия Telegram Web", selection: Binding(
                        get: { router.webClient },
                        set: { router.webClient = $0 }
                    )) {
                        ForEach(TelegramWebClient.allCases, id: \.self) { client in
                            Text(client.title).tag(client)
                        }
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Клиент")
                } footer: {
                    Text("Web A — основной клиент. Web K можно выбрать, если нужна старая сессия или запасная версия.")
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
