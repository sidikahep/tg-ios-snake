import SwiftUI
import PuzzleBoxCore

struct LockScreenView: View {
    @Environment(AppRouter.self) private var router
    @State private var password = ""
    @State private var error: String?
    @State private var busy = false
    @State private var shake = false
    @State private var showReset = false

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "lock.fill")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("Введите пароль")
                .font(.title2.bold())
            SecureField("Пароль", text: $password)
                .textFieldStyle(.roundedBorder)
                .frame(width: 260)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.password)
                .onSubmit(submit)
            if let error {
                Text(error)
                    .font(.callout)
                    .foregroundStyle(.red)
            }
            HStack(spacing: 12) {
                Button("Отмена") { router.cancelLock() }
                    .disabled(busy)
                Button("Открыть", action: submit)
                    .disabled(busy)
                    .keyboardShortcut(.defaultAction)
            }
            if busy {
                ProgressView().controlSize(.small)
            }
            Button("Сбросить данные", role: .destructive) { showReset = true }
                .font(.footnote)
                .disabled(busy)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .offset(x: shake ? -8 : 0)
        .confirmationDialog(
            "Удалить локальные данные? Сессия Telegram на этом сайте будет сброшена.",
            isPresented: $showReset,
            titleVisibility: .visible
        ) {
            Button("Сбросить", role: .destructive) {
                password = ""
                error = nil
                busy = true
                Task {
                    await router.resetVault()
                    busy = false
                }
            }
        }
    }

    private func submit() {
        guard !busy else { return }
        error = nil
        busy = true
        let vault = router.vault
        let pw = password
        Task {
            do {
                let session = try await Task.detached {
                    try vault.unlock(password: pw)
                }.value
                busy = false
                password = ""
                guard router.screen == .lock else { return }
                router.didUnlock(session: session)
            } catch {
                busy = false
                guard router.screen == .lock else { return }
                self.error = error.localizedDescription
                withAnimation(.default) { shake = true }
                try? await Task.sleep(for: .seconds(1), clock: .continuous)
                withAnimation(.default) { shake = false }
            }
        }
    }
}
