import UIKit

@MainActor
final class KeyboardViewController: UIInputViewController {
    private let status = UILabel()
    private let fixButton = UIButton(type: .system)
    private let undoButton = UIButton(type: .system)
    private let askToggle = UIButton(type: .system)
    private let askPanel = UIStackView()
    private let question = UITextView()
    private let result = UITextView()
    private let ask = UIButton(type: .system)
    private let insert = UIButton(type: .system)
    private let copy = UIButton(type: .system)
    private let search = UISwitch()
    private var heightConstraint: NSLayoutConstraint!
    private var operation: Task<Void, Never>?
    private var service: any AnswerService = UnconfiguredService()
    var demoMode = false
    var demoInsert: ((String) -> Void)?
    private var latestAnswer: Answer?
    private var undoPair: (original: String, fixed: String)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .secondarySystemBackground
        heightConstraint = view.heightAnchor.constraint(equalToConstant: 200)
        heightConstraint.priority = UILayoutPriority(999); heightConstraint.isActive = true

        status.font = .preferredFont(forTextStyle: .footnote); status.numberOfLines = 2
        status.textAlignment = .center; status.textColor = .secondaryLabel
        status.text = demoMode ? "Preview" : "Chat ch likh, fer Theek kar daba."
        status.heightAnchor.constraint(greaterThanOrEqualToConstant: 34).isActive = true

        style(fixButton, title: "Theek kar", filled: true)
        fixButton.addAction(UIAction { [weak self] _ in self?.fixText() }, for: .touchUpInside)
        style(undoButton, title: "Wapas", filled: false)
        undoButton.isEnabled = false
        undoButton.addAction(UIAction { [weak self] _ in self?.undoFix() }, for: .touchUpInside)
        let mainRow = UIStackView(arrangedSubviews: [fixButton, undoButton])
        mainRow.spacing = 10; mainRow.distribution = .fillEqually
        mainRow.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let globe = small("Next keyboard") { [weak self] in self?.advanceToNextInputMode() }
        askToggle.setTitle("AI puch", for: .normal); askToggle.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        askToggle.addAction(UIAction { [weak self] _ in self?.toggleAsk() }, for: .touchUpInside)
        let setupButton = small("Setup") { [weak self] in self?.setup() }
        let bottom = UIStackView(arrangedSubviews: [globe, askToggle, setupButton])
        bottom.distribution = .fillEqually; bottom.heightAnchor.constraint(equalToConstant: 34).isActive = true

        question.isEditable = false; question.font = .preferredFont(forTextStyle: .body)
        question.backgroundColor = .systemBackground; question.layer.cornerRadius = 8
        question.heightAnchor.constraint(equalToConstant: 52).isActive = true
        if demoMode { service = DemoService(); question.text = "Write a friendly Punjabi reply: I will call tomorrow." }
        result.isEditable = false; result.font = .preferredFont(forTextStyle: .body)
        result.backgroundColor = .systemBackground; result.layer.cornerRadius = 8
        result.heightAnchor.constraint(equalToConstant: 90).isActive = true
        let loadRow = UIStackView(arrangedSubviews: [
            small("Selected text") { [weak self] in self?.loadSelected() },
            small("Paste") { [weak self] in self?.pasteQuestion() },
            small("Clear") { [weak self] in self?.clearQuestion() }])
        loadRow.distribution = .fillEqually
        let searchLabel = UILabel(); searchLabel.text = "Live search"; searchLabel.font = .preferredFont(forTextStyle: .caption1)
        ask.setTitle("Ask", for: .normal); ask.addAction(UIAction { [weak self] _ in self?.send() }, for: .touchUpInside)
        let askRow = UIStackView(arrangedSubviews: [searchLabel, search, ask, small("Cancel") { [weak self] in self?.cancel() }])
        askRow.spacing = 8; askRow.alignment = .center; askRow.distribution = .equalSpacing
        insert.setTitle("Insert answer", for: .normal); copy.setTitle("Copy", for: .normal)
        insert.addAction(UIAction { [weak self] _ in self?.insertAnswer() }, for: .touchUpInside)
        copy.addAction(UIAction { [weak self] _ in self?.copyAnswer() }, for: .touchUpInside)
        insert.isEnabled = false; copy.isEnabled = false
        let outRow = UIStackView(arrangedSubviews: [insert, copy]); outRow.distribution = .fillEqually
        askPanel.axis = .vertical; askPanel.spacing = 6
        [loadRow, question, askRow, result, outRow].forEach(askPanel.addArrangedSubview)
        askPanel.isHidden = true

        let stack = UIStackView(arrangedSubviews: [status, mainRow, askPanel, bottom])
        stack.axis = .vertical; stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10),
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -4)
        ])
    }
    private func style(_ b: UIButton, title: String, filled: Bool) {
        var c: UIButton.Configuration = filled ? .filled() : .gray()
        c.title = title; c.cornerStyle = .large
        c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { var a = $0; a.font = .boldSystemFont(ofSize: 18); return a }
        b.configuration = c
    }
    private func small(_ title: String, _ action: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system); b.setTitle(title, for: .normal)
        b.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }
    private func toggleAsk() {
        askPanel.isHidden.toggle()
        askToggle.setTitle(askPanel.isHidden ? "AI puch" : "Band kar", for: .normal)
        heightConstraint.constant = askPanel.isHidden ? 200 : 400
    }

    // MARK: Theek kar
    private func fixText() {
        status.text = "Theek kar daba, dekh reha..."
        guard operation == nil else { status.text = "Ik kamm chal reha, ruk ja ya Cancel kar."; return }
        guard hasFullAccess else { status.text = KeyboardFailure.noFullAccess.localizedDescription; return }
        let proxy = textDocumentProxy
        let selected = proxy.selectedText ?? ""
        let before = proxy.documentContextBeforeInput ?? ""
        let after = proxy.documentContextAfterInput ?? ""
        let useSelection = !selected.isEmpty
        let original = useSelection ? selected : before + after
        guard !original.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            status.text = "Keyboard nu text nhi dikhya. Chat ch likh ke ya text select karke fer daba."; return }
        let account = KeyStore.read("account"), token = KeyStore.read("cloudflare")
        guard !token.isEmpty, !account.isEmpty else { status.text = "Keys set nhi. Setup daba: token paste kar, fer 'I verified free plans'."; return }
        let tool = Corrector(accountID: account, token: token, freePlanConfirmed: KeyStore.read("free") == "yes")
        status.text = "Theek kar reha (\(original.count) letters)..."; fixButton.isEnabled = false
        operation = Task { [weak self] in
            guard let self else { return }
            defer { self.operation = nil; self.fixButton.isEnabled = true }
            do {
                let fixed = try await tool.fix(original)
                try Task.checkCancellation()
                let p = self.textDocumentProxy
                let same = useSelection ? (p.selectedText ?? "") == original : ((p.documentContextBeforeInput ?? "") + (p.documentContextAfterInput ?? "")) == original
                guard same else { self.status.text = "Text badal gya, fer daba."; return }
                if fixed == original { self.status.text = "Pehla ton theek aw ✅"; return }
                if !useSelection {
                    if !after.isEmpty { p.adjustTextPosition(byCharacterOffset: after.count) }
                    for _ in 0..<original.count { p.deleteBackward() }
                }
                p.insertText(fixed)
                self.undoPair = (original, fixed); self.undoButton.isEnabled = true
                self.status.text = "Theek ho gya ✅ Galat lage ta Wapas daba."
            } catch is CancellationError { self.status.text = "Cancelled." }
            catch { self.status.text = error.localizedDescription }
        }
    }
    private func undoFix() {
        guard let pair = undoPair else { return }
        let p = textDocumentProxy
        guard (p.documentContextBeforeInput ?? "").hasSuffix(pair.fixed) else { status.text = "Wapas nhi ho sakda, text badal gya."; return }
        for _ in 0..<pair.fixed.count { p.deleteBackward() }
        p.insertText(pair.original)
        undoPair = nil; undoButton.isEnabled = false; status.text = "Pehla wala text wapas."
    }

    // MARK: Ask
    private func loadSelected() {
        guard operation == nil else { return }
        question.text = textDocumentProxy.selectedText ?? ""
        status.text = question.text.isEmpty ? "App ch question select kar, fer Selected text." : "Question dekh ke Ask daba."
    }
    private func pasteQuestion() {
        guard hasFullAccess || demoMode else { status.text = KeyboardFailure.noFullAccess.localizedDescription; return }
        guard operation == nil else { return }
        question.text = String((UIPasteboard.general.string ?? "").prefix(4000))
        status.text = "Pasted text dekh le. Secrets na bhej."
    }
    private func clearQuestion() { cancel(); question.text = ""; result.text = ""; latestAnswer = nil; insert.isEnabled = false; copy.isEnabled = false }
    private func send() {
        guard operation == nil else { return }
        guard hasFullAccess || demoMode else { status.text = KeyboardFailure.noFullAccess.localizedDescription; return }
        let prompt = question.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty else { status.text = "Pehla question pa."; return }
        if !demoMode {
            service = ProviderService(configuration: .init(accountID: KeyStore.read("account"), cloudflareToken: KeyStore.read("cloudflare"), tavilyKey: KeyStore.read("tavily"), freePlanConfirmed: KeyStore.read("free") == "yes"))
        }
        latestAnswer = nil; insert.isEnabled = false; copy.isEnabled = false; ask.isEnabled = false
        status.text = "Asking..."; let live = search.isOn
        operation = Task { [weak self] in
            guard let self else { return }
            defer { self.operation = nil; self.ask.isEnabled = true }
            do {
                let answer = try await self.service.answer(question: prompt, liveSearch: live)
                try Task.checkCancellation()
                self.latestAnswer = answer; self.result.text = answer.text
                self.status.text = answer.searched ? "Live search used. Sources dekh le." : "Model answer, live search nhi. Zaroori gal check kar."
                self.insert.isEnabled = !answer.text.isEmpty; self.copy.isEnabled = !answer.text.isEmpty
            } catch is CancellationError { self.status.text = "Cancelled." }
            catch { self.status.text = error.localizedDescription }
        }
    }
    private func cancel() { operation?.cancel() }
    private func insertAnswer() {
        guard let answer = latestAnswer else { return }
        if demoMode { demoInsert?(answer.text) } else { textDocumentProxy.insertText(answer.text) }
        status.text = "Insert ho gya. Bhejan ton pehla dekh le."
    }
    private func copyAnswer() {
        guard hasFullAccess, let answer = latestAnswer else { return }
        UIPasteboard.general.setItems([[UIPasteboard.typeAutomatic: answer.text]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
        status.text = "Copy ho gya (5 min layi)."
    }
    func runDemoAsk() { if askPanel.isHidden { toggleAsk() }; send() }
    func runDemoInsert() { insertAnswer() }

    // MARK: Setup
    private func setup() {
        guard hasFullAccess || demoMode else { status.text = KeyboardFailure.noFullAccess.localizedDescription; return }
        let have = !KeyStore.read("cloudflare").isEmpty ? "token saved" : "token missing"
        let free = KeyStore.read("free") == "yes" ? "free confirmed" : "free not confirmed"
        let alert = UIAlertController(title: "Private key setup", message: "Status: \(have), \(free). Copy your Workers AI token, then choose Paste. Keys stay in this keyboard's device-only Keychain.", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Paste Workers AI token", style: .default) { [weak self] _ in self?.saveClipboardKey("cloudflare") })
        alert.addAction(UIAlertAction(title: "Paste Tavily key", style: .default) { [weak self] _ in self?.saveClipboardKey("tavily") })
        alert.addAction(UIAlertAction(title: "I verified free plans, no PAYG", style: .default) { [weak self] _ in
            do {
                try KeyStore.save("c202a03f4908a9daa343c1707c43f688", name: "account")
                try KeyStore.save("yes", name: "free")
                self?.status.text = "Free-plan gate confirmed. Token vi paste kar."
            } catch { self?.status.text = "Key storage failed." }
        })
        alert.addAction(UIAlertAction(title: "Clear saved keys", style: .destructive) { [weak self] _ in
            do { for name in ["account", "cloudflare", "tavily", "free"] { try KeyStore.save("", name: name) }; self?.status.text = "Configuration cleared." }
            catch { self?.status.text = "Could not clear every key." }
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }
    private func saveClipboardKey(_ name: String) {
        let value = (UIPasteboard.general.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !value.contains("\n"), value.count < 1024,
              name != "tavily" || value.hasPrefix("tvly-") else { status.text = "Clipboard ch oh key nhi lagdi. Dashboard ton copy kar ke fer try kar."; return }
        do { try KeyStore.save(value, name: name); UIPasteboard.general.string = ""; status.text = "Save ho gya, clipboard clear." }
        catch { status.text = "Key storage failed." }
    }
    override func viewWillDisappear(_ animated: Bool) { super.viewWillDisappear(animated); cancel() }
}
