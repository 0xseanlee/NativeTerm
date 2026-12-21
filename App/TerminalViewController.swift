// SPDX-License-Identifier: GPL-3.0-only
import SwiftTerm
import UniformTypeIdentifiers
import UIKit

// iSH original controls, connected to the existing ARM64 terminal.
private final class TerminalKeys: UIInputView {
    private weak var terminal: TerminalView?
    private let keys = UIStackView()
    private let control = BarButton(frame: .zero)
    private let arrow = ArrowBarButton(frame: .zero)
    private var widths: [NSLayoutConstraint] = []
    private var edges: [NSLayoutConstraint] = []
    var extensionActions: (() -> [UIMenuElement])?
    var settingsActions: (() -> [UIMenuElement])?
    private var phone: Bool { UIDevice.current.userInterfaceIdiom == .phone }
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: phone ? 48 : 59)
    }
    init(terminal: TerminalView, symbols: [String]) {
        self.terminal = terminal
        super.init(frame: CGRect(x: 0, y: 0, width: 320, height: 48), inputViewStyle: .keyboard)
        allowsSelfSizing = true
        autoresizingMask = [.flexibleWidth]
        backgroundColor = .clear
        accessibilityIdentifier = "terminal.keys"
        keys.axis = .horizontal
        keys.spacing = 6
        keys.alignment = .fill
        keys.translatesAutoresizingMaskIntoConstraints = false
        addSubview(keys)
        edges = [
            keys.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 6),
            keys.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -6),
            keys.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            keys.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6)
        ]
        NSLayoutConstraint.activate(edges)
        let tab = BarButton(frame: .zero)
        let escape = BarButton(frame: .zero)
        setup(tab, glyph: "⇥", size: 20, label: "Tab", id: "tab")
        control.toggleable = true
        setup(control, glyph: "⌃", size: 20, label: "Control", id: "control")
        setup(escape, glyph: "⎋", size: 24, label: "Escape", id: "escape")
        arrow.keyAppearance = .dark
        arrow.accessibilityIdentifier = "terminal.key.arrows"
        tab.addAction(UIAction { [weak self] _ in self?.terminal?.insertText("\t") }, for: .touchUpInside)
        control.addAction(UIAction { [weak self] _ in
            guard let self, let terminal = self.terminal else { return }
            terminal.controlModifier.toggle()
            self.refreshModifiers()
        }, for: .touchUpInside)
        escape.addAction(UIAction { [weak self] _ in self?.terminal?.insertText("\u{1b}") }, for: .touchUpInside)
        arrow.addTarget(self, action: #selector(arrowChanged), for: .valueChanged)
        for key in [tab, control, escape, arrow] as [UIView] { addFixed(key) }
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        keys.addArrangedSubview(spacer)
        let session = UIButton(type: .system)
        session.setImage(UIImage(systemName: "ellipsis"), for: .normal)
        session.accessibilityLabel = "More functions"
        session.accessibilityIdentifier = "terminal.more"
        session.showsMenuAsPrimaryAction = true
        session.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.extensionActions?() ?? [])
        }])
        addFixed(session)
        let settings = UIButton(type: .infoLight)
        settings.accessibilityLabel = "Settings"
        settings.accessibilityIdentifier = "terminal.settings"
        settings.showsMenuAsPrimaryAction = true
        settings.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.settingsActions?() ?? [])
        }])
        addFixed(settings)
        let paste = UIButton(type: .system)
        paste.setImage(UIImage(named: "Paste")?.withRenderingMode(.alwaysTemplate), for: .normal)
        paste.accessibilityLabel = "Paste"
        paste.addAction(UIAction { [weak self] _ in
            guard let terminal = self?.terminal else { return }
            terminal.paste(self)
        }, for: .touchUpInside)
        addFixed(paste)
        let hide = UIButton(type: .system)
        if phone {
            hide.setImage(UIImage(systemName: "keyboard.chevron.compact.down") ?? UIImage(named: "Hide Keyboard"), for: .normal)
            hide.accessibilityLabel = "Hide Keyboard"
            hide.accessibilityIdentifier = "terminal.keyboard"
            hide.addAction(UIAction { [weak self] _ in self?.terminal?.resignFirstResponder() }, for: .touchUpInside)
            addFixed(hide)
        }
        for button in [session, settings, paste, hide] { button.tintColor = .white }
        for notification in [Notification.Name.terminalViewControlModifierReset, .terminalViewMetaModifierReset] {
            NotificationCenter.default.addObserver(self, selector: #selector(refreshModifiers),
                                                   name: notification, object: terminal)
        }
        refreshModifiers()
    }
    required init?(coder: NSCoder) { fatalError("Use init(terminal:symbols:)") }
    private func setup(_ button: BarButton, glyph: String, size: CGFloat, label: String, id: String) {
        button.setTitle(glyph, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: size)
        button.accessibilityLabel = label
        button.accessibilityIdentifier = "terminal.key.\(id)"
        button.awakeFromNib()
        button.keyAppearance = .dark
    }
    private func addFixed(_ view: UIView) {
        keys.addArrangedSubview(view)
        let width = view.widthAnchor.constraint(equalToConstant: 32)
        width.priority = .defaultHigh
        width.isActive = true
        widths.append(width)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let wide = bounds.width >= 450
        let horizontal: CGFloat = phone ? 6 : wide ? 15 : 10
        let vertical: CGFloat = phone ? 6 : 8
        let width: CGFloat = phone ? 32 : wide ? 43 : 36
        edges[0].constant = horizontal
        edges[1].constant = -horizontal
        edges[2].constant = vertical
        edges[3].constant = -vertical
        for constraint in widths { constraint.constant = width }
    }
    func configure(symbols: [String]) {}
    @objc private func arrowChanged() {
        guard let terminal else { return }
        let suffix: String
        switch arrow.direction.rawValue {
        case 1: suffix = "A"
        case 2: suffix = "B"
        case 3: suffix = "D"
        case 4: suffix = "C"
        default: return
        }
        let modifier = 1 + (terminal.metaModifier ? 2 : 0) + (terminal.controlModifier ? 4 : 0)
        let prefix = modifier > 1 ? "[1;\(modifier)" : (terminal.getTerminal().applicationCursor ? "O" : "[")
        terminal.send([0x1b] + Array((prefix + suffix).utf8))
        terminal.controlModifier = false
        terminal.metaModifier = false
        refreshModifiers()
    }
    @objc private func refreshModifiers() {
        control.isSelected = terminal?.controlModifier == true
    }
}

private final class GuestTerminalView: TerminalView, UIGestureRecognizerDelegate {
    var onFontChange: ((CGFloat) -> Void)?
    var onPasteReview: ((String) -> Void)?

    // Preserve real terminal stdin semantics. Review a risky paste before any
    // bytes reach a program that might be waiting for an answer.
    override func paste(_ sender: Any?) {
        guard let text = UIPasteboard.general.string else { return }
        if text.unicodeScalars.contains(where: { $0.value == 0xfffc }) ||
            (!getTerminal().bracketedPasteMode &&
                (text.contains("\n") || text.contains("\r"))) {
            onPasteReview?(text)
            return
        }
        sendReviewedPaste(text)
    }

    func sendReviewedPaste(_ text: String) {
        // One delegate send keeps wrappers and payload in the same input queue.
        if getTerminal().bracketedPasteMode {
            send(txt: "\u{1b}[200~" + text + "\u{1b}[201~")
        } else {
            send(txt: text)
        }
    }

    func installZoom() {
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(zoomEnded))
        pinch.delegate = self
        addGestureRecognizer(pinch)
    }

    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer is UIPinchGestureRecognizer {
            return !getTerminal().isCurrentBufferAlternate && getTerminal().mouseMode == .off
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }

    @objc private func zoomEnded(_ gesture: UIPinchGestureRecognizer) {
        guard gesture.state == .ended else { return }
        onFontChange?(font.pointSize * gesture.scale)
    }

    var onSelectionChanged: (() -> Void)?

    override func selectionChanged(source: Terminal) {
        super.selectionChanged(source: source)
        onSelectionChanged?()
    }

    override var accessibilityValue: String? {
        get {
            let terminal = getTerminal()
            let rowHeight = caretFrame.height
            guard terminal.cols > 0, terminal.rows > 0, rowHeight > 0 else { return nil }
            let lastOffset = max(0, contentSize.height - CGFloat(terminal.rows) * rowHeight)
            let firstRow = Int(min(max(contentOffset.y, 0), lastOffset) / rowHeight)
            let lastRow = firstRow + terminal.rows - 1
            // SwiftTerm's text ranges skip wide-character continuation cells.
            return terminal.getText(start: Position(col: 0, row: firstRow),
                                    end: Position(col: terminal.cols, row: lastRow))
        }
        set { super.accessibilityValue = newValue }
    }

    func revealSearchResult() {
        // SwiftTerm sets the matching buffer row before UIKit's scroller snaps to the end.
        let y = CGFloat(getTerminal().getTopVisibleRow()) * caretFrame.height
        setContentOffset(CGPoint(x: 0, y: y), animated: false)
    }
}

@objc(NativeTerminalViewController)
final class NativeTerminalViewController: UIViewController, TerminalViewDelegate, UITextFieldDelegate, UIDocumentPickerDelegate {
    private final class Tab {
        let view: GuestTerminalView
        let number: Int
        var session: NTTerminalSession?
        var logURL: URL?
        var status = "Starting Alpine…"
        var closing = false

        init(view: GuestTerminalView, number: Int) {
            self.view = view
            self.number = number
        }

        var title: String { "Terminal \(number)" }
    }

    private let terminalBackground = UIColor.black
    private let chromeBackground = UIColor(red: 0.078, green: 0.094, blue: 0.115, alpha: 1)
    private let accent = UIColor.white
    private lazy var engine: NTTerminalEngine = {
        let files = FileManager.default
        let documents = files.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let storage = files.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("NativeTerm", isDirectory: true)
        #if targetEnvironment(simulator)
        let environment = ProcessInfo.processInfo.environment
        if let value = environment["NATIVETERM_UI_EVIDENCE_ID"],
           let id = UUID(uuidString: value) {
            let evidence = documents.appendingPathComponent("UITestEvidence", isDirectory: true)
                .appendingPathComponent(id.uuidString, isDirectory: true)
            let rootID = environment["NATIVETERM_UI_ROOT_ID"].flatMap(UUID.init(uuidString:)) ?? id
            let root = storage.appendingPathComponent("UITests", isDirectory: true)
                .appendingPathComponent(rootID.uuidString, isDirectory: true)
                .appendingPathComponent("Alpine", isDirectory: true)
            if environment["ISH_SYSTRACE"] == "1" {
                captureGuestTrace(in: evidence)
            }
            return NTTerminalEngine(directory: evidence, rootDirectory: root)
        }
        #endif
        return NTTerminalEngine(directory: documents.appendingPathComponent("Terminals", isDirectory: true),
                                rootDirectory: storage.appendingPathComponent("Alpine", isDirectory: true))
    }()

    #if targetEnvironment(simulator)
    private func captureGuestTrace(in evidence: URL) {
        do {
            try FileManager.default.createDirectory(at: evidence, withIntermediateDirectories: true)
            let trace = evidence.appendingPathComponent("guest-syscalls.log")
            let descriptor = open(trace.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
            guard descriptor >= 0 else { return }
            _ = dup2(descriptor, STDERR_FILENO)
            close(descriptor)
        } catch {
            NSLog("Could not create simulator syscall evidence: %@", error.localizedDescription)
        }
    }
    #endif
    private lazy var scriptEditor = LocalScriptViewController(engine: engine)
    private lazy var mountEditor = LocalScriptViewController(engine: engine)
    private let viewport = UIView()
    private let header = UIStackView()
    private let footer = UIStackView()
    private let terminalControls = UIStackView()
    private let searchBar = UIStackView()
    private let searchField = UITextField()
    private let noMatches = UILabel()
    private let sessionMenu = UIButton(type: .system)
    private let statusLabel = UILabel()
    private let keyboardButton = UIButton(type: .system)
    private let interruptButton = UIButton(type: .system)
    private let copyButton = UIButton(type: .system)
    private let moreButton = UIButton(type: .system)
    private let footerActions = UIStackView()
    private static let symbols = ["|", "/", "\\", "~", "-", "_", ":", ";", "&", ">", "<", "$"]
    private var selectedSymbols: [String] = UserDefaults.standard.stringArray(forKey: "TerminalSymbols") ?? ["|", "/", "~", "-", "$"]
    private var controlsCollapsed = false
    private static let defaultFontSize: CGFloat = 12
    private var fontSize: CGFloat = {
        let saved = UserDefaults.standard.object(forKey: "TerminalFontSize") as? Double ?? Double(NativeTerminalViewController.defaultFontSize)
        return CGFloat(min(24, max(10, saved)))
    }()
    private let searchButton = UIButton(type: .system)
    private var footerHeight: NSLayoutConstraint!
    private var headerHeight: NSLayoutConstraint!
    private var compactToolbar = false
    private var tabs: [Tab] = []
    private var selected: Tab?
    private var nextNumber = 1
    private var openedInitialSession = false
    private var importingFiles = false

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = terminalBackground
        view.tintColor = accent
        viewport.backgroundColor = terminalBackground
        viewport.clipsToBounds = true

        var menu = UIButton.Configuration.plain()
        menu.title = "Sessions"
        menu.image = UIImage(systemName: "chevron.down")
        menu.imagePlacement = .trailing
        menu.imagePadding = 5
        menu.contentInsets = .init(top: 5, leading: 7, bottom: 5, trailing: 7)
        menu.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var compact = attributes
            compact.font = .systemFont(ofSize: 15, weight: .semibold)
            return compact
        }
        menu.baseForegroundColor = .white
        sessionMenu.configuration = menu
        sessionMenu.contentHorizontalAlignment = .leading
        sessionMenu.accessibilityIdentifier = "terminal.sessions"
        sessionMenu.showsMenuAsPrimaryAction = true
        sessionMenu.setContentHuggingPriority(.defaultLow, for: .horizontal)

        configure(searchButton, image: "magnifyingglass", title: "Search terminal", id: "terminal.search",
                  action: #selector(openSearch))
        configure(copyButton, image: "document.on.document", title: "Copy selection", id: "terminal.copySelection",
                  action: #selector(copySelection))
        let add = UIButton(type: .system)
        configure(add, image: "plus", title: "New session", id: "terminal.new", action: #selector(openTerminal))
        configure(moreButton, image: "ellipsis", title: "More", id: "terminal.more", action: nil)
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.menu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(self?.moreActions() ?? [])
        }])
        [sessionMenu, add, moreButton].forEach(header.addArrangedSubview)
        [searchButton, copyButton].forEach(footerActions.addArrangedSubview)
        header.alignment = .center
        header.spacing = 3
        header.backgroundColor = chromeBackground
        header.isLayoutMarginsRelativeArrangement = true
        header.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 5, bottom: 0, trailing: 8)

        statusLabel.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        statusLabel.textColor = UIColor(white: 0.71, alpha: 1)
        statusLabel.accessibilityIdentifier = "terminal.status"
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        statusLabel.text = "No session"

        configure(interruptButton, image: "control", title: "Interrupt", id: "terminal.interrupt",
                  action: #selector(interrupt))
        interruptButton.configuration?.title = "C"
        configure(keyboardButton, image: "keyboard", title: "Keyboard", id: "terminal.keyboard",
                  action: #selector(toggleKeyboard))
        terminalControls.alignment = .center
        terminalControls.addArrangedSubview(interruptButton)
        terminalControls.addArrangedSubview(keyboardButton)
        footer.addArrangedSubview(statusLabel)
        footer.addArrangedSubview(footerActions)
        footer.addArrangedSubview(terminalControls)
        footer.alignment = .center
        footer.spacing = 4
        footer.backgroundColor = chromeBackground
        footer.isLayoutMarginsRelativeArrangement = true
        footer.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 8)

        let safe = view.safeAreaLayoutGuide
        for area in [header, viewport, footer] {
            area.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(area)
            NSLayoutConstraint.activate([
                area.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
                area.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            ])
        }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: safe.topAnchor),
            viewport.topAnchor.constraint(equalTo: header.bottomAnchor),
            viewport.bottomAnchor.constraint(equalTo: footer.topAnchor),
            footer.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
        headerHeight = header.heightAnchor.constraint(equalToConstant: 0)
        headerHeight.isActive = true
        footerHeight = footer.heightAnchor.constraint(equalToConstant: 0)
        footerHeight.isActive = true
        header.isHidden = true
        footer.isHidden = true
        configureSearchBar()
        refreshSessionMenu()
        refreshStatus()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let compact = traitCollection.verticalSizeClass == .compact
        guard compact != compactToolbar else { return }
        compactToolbar = compact
        updateFooter()
        refreshStatus()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !openedInitialSession else { return }
        openedInitialSession = true
        #if targetEnvironment(simulator)
        if let text = ProcessInfo.processInfo.environment["NATIVETERM_DIRECT_CLIPBOARD_FIXTURE"] {
            UIPasteboard.general.string = text
        }
        if let value = ProcessInfo.processInfo.environment["NATIVETERM_PASTE_FIXTURE_ID"],
           let id = UUID(uuidString: value),
           let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
           let text = try? String(contentsOf: documents.appendingPathComponent("InitialWorkflowFixtures")
                                  .appendingPathComponent(id.uuidString + ".sh"), encoding: .utf8) {
            UIPasteboard.general.string = text
        }
        #endif
        openTerminal()
    }

    private func configure(_ button: UIButton, image: String, title: String, id: String, action: Selector?) {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: image, withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .regular))
        configuration.baseForegroundColor = UIColor(red: 0.75, green: 0.83, blue: 0.90, alpha: 1)
        configuration.contentInsets = .init(top: 5, leading: 7, bottom: 5, trailing: 7)
        button.configuration = configuration
        button.accessibilityLabel = title
        button.accessibilityIdentifier = id
        let width = button.widthAnchor.constraint(greaterThanOrEqualToConstant: 40)
        width.priority = .defaultHigh
        width.isActive = true
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 38).isActive = true
        button.setContentHuggingPriority(.required, for: .horizontal)
        if let action { button.addTarget(self, action: action, for: .touchUpInside) }
    }

    private func configureSearchBar() {
        searchField.placeholder = "Find in terminal"
        searchField.accessibilityIdentifier = "terminal.search.query"
        searchField.borderStyle = .roundedRect
        searchField.autocapitalizationType = .none
        searchField.autocorrectionType = .no
        searchField.smartQuotesType = .no
        searchField.smartDashesType = .no
        searchField.returnKeyType = .search
        searchField.delegate = self
        searchField.addTarget(self, action: #selector(searchQueryEdited), for: .editingChanged)

        noMatches.text = "No matches"
        noMatches.font = .systemFont(ofSize: 12)
        noMatches.textColor = .secondaryLabel
        noMatches.setContentHuggingPriority(.required, for: .horizontal)
        noMatches.isHidden = true

        let previous = UIButton(type: .system)
        configure(previous, image: "chevron.up", title: "Previous match", id: "terminal.search.previous",
                  action: #selector(previousSearchResult))
        let next = UIButton(type: .system)
        configure(next, image: "chevron.down", title: "Next match", id: "terminal.search.next",
                  action: #selector(nextSearchResult))
        let close = UIButton(type: .system)
        configure(close, image: "xmark", title: "Close search", id: "terminal.search.close",
                  action: #selector(closeSearch))
        [searchField, noMatches, previous, next, close].forEach(searchBar.addArrangedSubview)
        searchBar.alignment = .center
        searchBar.backgroundColor = chromeBackground
        searchBar.isLayoutMarginsRelativeArrangement = true
        searchBar.directionalLayoutMargins = .init(top: 0, leading: 8, bottom: 0, trailing: 8)
        searchBar.isHidden = true
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(searchBar)
        NSLayoutConstraint.activate([
            searchBar.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            searchBar.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            searchBar.topAnchor.constraint(equalTo: header.topAnchor),
            searchBar.bottomAnchor.constraint(equalTo: header.bottomAnchor),
        ])
    }

    private func updateFooter() {
        header.isHidden = true
        headerHeight.constant = searchBar.isHidden ? 0 : 40
        footer.isHidden = true
        footerHeight.constant = 0
    }

    private func shellActions() -> [UIMenuElement] {
        var actions: [UIMenuElement] = [
            UIAction(title: "New shell", image: UIImage(systemName: "plus")) { [weak self] _ in self?.openTerminal() }
        ]
        actions += tabs.map { tab in
            UIAction(title: tab.title, state: tab === selected ? .on : .off) { [weak self, weak tab] _ in
                if let tab { self?.select(tab) }
            }
        }
        actions.append(UIAction(title: "Close shell", attributes: selected?.closing == false ? .destructive : [.destructive, .disabled]) { [weak self] _ in self?.closeTerminal() })
        return actions
    }

    // The info button retains appearance controls. All NativeTerm-specific
    // tools live in the one extra ellipsis button.
    private func appearanceActions() -> [UIMenuElement] {
        [
            UIMenu(title: "Text size", image: UIImage(systemName: "textformat.size"), children: [
                UIAction(title: "Larger text") { [weak self] _ in
                    guard let self else { return }
                    setFontSize(fontSize + 1)
                },
                UIAction(title: "Smaller text") { [weak self] _ in
                    guard let self else { return }
                    setFontSize(fontSize - 1)
                },
                UIAction(title: "Reset text size") { [weak self] _ in
                    self?.setFontSize(Self.defaultFontSize)
                }
            ]),
            UIAction(title: "About NativeTerm", image: UIImage(systemName: "info.circle")) { [weak self] _ in
                let alert = UIAlertController(title: "NativeTerm", message: "ARM64 Alpine Linux • iSH keyboard controls\nNativeTerm and iSH source code are available under GPLv3.", preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "OK", style: .default))
                self?.present(alert, animated: true)
            }
        ]
    }

    private func moreActions() -> [UIMenuElement] {
        let active = selected?.session != nil && selected?.closing == false
        let readers = NTLocationReaderCount()
        let directReads = UserDefaults.standard.bool(forKey: "NTDirectClipboardReads")
        let clipboard = UIMenu(title: "Clipboard", image: UIImage(systemName: "clipboard"), children: [
            UIAction(title: "Allow direct clipboard reads", state: directReads ? .on : .off) { [weak self] _ in
                if directReads {
                    UserDefaults.standard.set(false, forKey: "NTDirectClipboardReads")
                    NTImportClipboardText(nil)
                } else {
                    let alert = UIAlertController(title: "Allow direct clipboard reads?",
                        message: "Foreground Linux programs can read the current iOS clipboard using /dev/clipboard. Only enable this for trusted scripts. iOS paste permission still applies. You can turn this off at any time.",
                        preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                    alert.addAction(UIAlertAction(title: "Allow", style: .default) { _ in
                        UserDefaults.standard.set(true, forKey: "NTDirectClipboardReads")
                    })
                    self?.present(alert, animated: true)
                }
            },
            UIAction(title: "Read clipboard into guest") { [weak self] _ in
                self?.readClipboardIntoGuest()
            },
            UIAction(title: "Copy selection", attributes: selected?.view.selectionActive == true ? [] : .disabled) {
                [weak self] _ in self?.copySelection()
            }
        ])
        return [
            UIMenu(title: "Terminal sessions", image: UIImage(systemName: "terminal"), children: shellActions()),
            UIAction(title: "Local Script", image: UIImage(systemName: "doc.text")) { [weak self] _ in
                guard let self else { return }
                present(UINavigationController(rootViewController: scriptEditor), animated: true)
            },
            UIAction(title: "Import files", subtitle: "/root/imports", image: UIImage(systemName: "square.and.arrow.down"),
                     attributes: active && !importingFiles ? [] : .disabled) { [weak self] _ in
                self?.openFileImport()
            },
            UIMenu(title: "Files mounts", image: UIImage(systemName: "folder"), children: mountActions()),
            UIAction(title: "Background location", subtitle: readers > 0 ? "\(readers) open reader(s)" : "No open reader", image: UIImage(systemName: "location")) { [weak self] _ in
                self?.showLocationStatus()
            },
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Search terminal", image: UIImage(systemName: "magnifyingglass"),
                         attributes: selected == nil ? .disabled : []) { [weak self] _ in self?.openSearch() },
                clipboard,
                UIAction(title: "Export terminal log", image: UIImage(systemName: "doc"),
                         attributes: selected?.logURL == nil ? .disabled : []) { [weak self] _ in self?.exportTerminalLog() },
                UIAction(title: "Follow output", image: UIImage(systemName: "arrow.down.to.line"),
                         attributes: selected == nil ? .disabled : []) { [weak self] _ in self?.selected?.view.scroll(toPosition: 1) }
            ]),
            UIMenu(title: "Advanced", image: UIImage(systemName: "gearshape"), children: [
                UIAction(title: "Enable BLE for local shells (resume on return)") { _ in NTBluetooth.shared.enable() },
                UIAction(title: "Disable BLE and clear results") { _ in NTBluetooth.shared.disable() },
                UIAction(title: "Interrupt (Ctrl+C)", attributes: active ? [] : .disabled) { [weak self] _ in self?.interrupt() },
                UIAction(title: "Script logs (stdout / stderr)") { [weak self] _ in
                    guard let self else { return }
                    present(UINavigationController(rootViewController: scriptEditor), animated: true)
                }
            ])
        ]
    }

    private func readClipboardIntoGuest() {
        let imported = NTImportClipboardText(UIPasteboard.general.string)
        let alert = UIAlertController(title: imported ? "Clipboard ready" : "Clipboard unavailable",
            message: imported
                ? "A foreground text snapshot is available at /dev/clipboard. With direct reads enabled, iOS must also permit paste access. Content is not displayed."
                : "No permitted UTF-8 clipboard text (up to 8 MiB). Check iOS Paste from Other Apps permission, copy the text again and retry.",
            preferredStyle: .alert)
        if !imported {
            alert.addAction(UIAlertAction(title: "iOS Settings", style: .default) { _ in
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
            })
        }
        alert.addAction(UIAlertAction(title: "OK", style: .cancel))
        present(alert, animated: true)
    }

    private func reviewTerminalPaste(_ text: String, terminal: GuestTerminalView) {
        let attachment = text.unicodeScalars.contains(where: { $0.value == 0xfffc })
        let multiline = text.contains("\n") || text.contains("\r")
        var message = "\(text.utf8.count) UTF-8 bytes. "
        if multiline {
            message += "Multiline input can be consumed by read or another foreground program. Use Local Script for noninteractive shell commands. "
        }
        if attachment {
            message += "Contains U+FFFC attachment markers. Remove them only if they are unwanted."
        }
        let alert = UIAlertController(title: "Review paste", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Paste as-is", style: .default) { [weak self, weak terminal] _ in
            guard let terminal, self?.selected?.view === terminal else { return }
            terminal.sendReviewedPaste(text)
        })
        if attachment {
            alert.addAction(UIAlertAction(title: "Remove attachment markers and paste", style: .default) { [weak self, weak terminal] _ in
                guard let terminal, self?.selected?.view === terminal else { return }
                terminal.sendReviewedPaste(text.replacingOccurrences(of: "\u{fffc}", with: ""))
            })
        }
        alert.addAction(UIAlertAction(title: "Review in Local Script", style: .default) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.scriptEditor.prepareImportedText(text)
                self.present(UINavigationController(rootViewController: self.scriptEditor), animated: true)
            }
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func mountActions() -> [UIMenuElement] {
        var actions: [UIMenuElement] = [
            UIAction(title: "List mounted filesystems", image: UIImage(systemName: "list.bullet")) { [weak self] _ in
                self?.openMountScript("mount\n")
            },
            UIAction(title: "Mount folder at /mnt/ios", image: UIImage(systemName: "folder.badge.plus")) { [weak self] _ in
                self?.prepareMount("/mnt/ios")
            },
            UIAction(title: "Mount at another path…") { [weak self] _ in self?.askMountPath() }
        ]
        // These keys describe persisted bookmarks, not verified live mounts.
        // The list command above is the authoritative current mount table.
        let saved = UserDefaults.standard.dictionary(forKey: "NativeTerm.IOSMounts.v1") ?? [:]
        let paths = Set(saved.keys).union(["/mnt/ios"]).sorted()
        actions.append(UIMenu(title: "Unmount", children: paths.map { path in
            UIAction(title: path) { [weak self] _ in
                guard let self else { return }
                openMountScript("cd / && umount \(shellQuote(path)) && mount\n")
            }
        }))
        return actions
    }

    private func prepareMount(_ path: String) {
        let quoted = shellQuote(path)
        openMountScript("mkdir -p \(quoted) && mount -t ios . \(quoted) && mount\n")
    }

    private func askMountPath() {
        let alert = UIAlertController(title: "Mount folder", message: "Choose a guest directory under /mnt. Review the command and tap Run to select a folder from Files.", preferredStyle: .alert)
        alert.addTextField { field in
            field.text = "/mnt/ios"
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Continue", style: .default) { [weak self, weak alert] _ in
            guard let self, let path = alert?.textFields?.first?.text else { return }
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            guard path.hasPrefix("/mnt/"), parts.count >= 3,
                  parts.dropFirst().allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
                  !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
                let invalid = UIAlertController(title: "Invalid mount path", message: "Use an absolute directory under /mnt without empty, dot or dot-dot components.", preferredStyle: .alert)
                invalid.addAction(UIAlertAction(title: "OK", style: .default))
                DispatchQueue.main.async { self.present(invalid, animated: true) }
                return
            }
            DispatchQueue.main.async { self.prepareMount(path) }
        })
        present(alert, animated: true)
    }

    private func openMountScript(_ command: String) {
        // Mount commands use a separate editor and guest job. Never type
        // into the foreground shell, which may be running another program.
        mountEditor.prepareCommand(command)
        present(UINavigationController(rootViewController: mountEditor), animated: true)
    }

    private func showLocationStatus() {
        let readers = NTLocationReaderCount()
        let message = "\(readers) open /dev/location reader(s).\n\nYour shell startup configuration is unchanged. To start a reader manually, run cat /dev/location. iOS permission and background execution are controlled by the system."
        let alert = UIAlertController(title: "Background location", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "iOS Settings", style: .default) { _ in
            if let url = URL(string: UIApplication.openSettingsURLString) {
                UIApplication.shared.open(url)
            }
        })
        alert.addAction(UIAlertAction(title: "Done", style: .cancel))
        present(alert, animated: true)
    }

    private func openFileImport() {
        guard !importingFiles else { return }
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
        picker.allowsMultipleSelection = true
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard !urls.isEmpty, !importingFiles else { return }
        importingFiles = true
        engine.importFiles(urls) { [weak self] paths, errors in
            guard let self else { return }
            self.importingFiles = false
            let message = (paths + errors).joined(separator: "\n")
            let alert = UIAlertController(title: "\(paths.count) file(s) imported",
                                          message: message, preferredStyle: .alert)
            if !paths.isEmpty {
                alert.addAction(UIAlertAction(title: "Copy paths", style: .default) { _ in
                    NTCopyClipboardText(paths.joined(separator: "\n"))
                })
            }
            alert.addAction(UIAlertAction(title: "OK", style: .cancel))
            if self.presentedViewController === controller {
                controller.dismiss(animated: true) { self.present(alert, animated: true) }
            } else {
                var presenter: UIViewController = self
                while let next = presenter.presentedViewController, !next.isBeingDismissed {
                    presenter = next
                }
                presenter.present(alert, animated: true)
            }
        }
    }

    private func exportTerminalLog() {
        guard let url = selected?.logURL, FileManager.default.fileExists(atPath: url.path) else {
            let alert = UIAlertController(title: "No log available", message: "The selected terminal has not created a log yet.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }
        present(UIDocumentPickerViewController(forExporting: [url], asCopy: true), animated: true)
    }

    private func toggleSymbol(_ symbol: String) {
        if selectedSymbols.contains(symbol) {
            selectedSymbols.removeAll { $0 == symbol }
        } else {
            selectedSymbols = Self.symbols.filter { $0 == symbol || selectedSymbols.contains($0) }
        }
        UserDefaults.standard.set(selectedSymbols, forKey: "TerminalSymbols")
        for tab in tabs {
            (tab.view.inputAccessoryView as? TerminalKeys)?.configure(symbols: selectedSymbols)
        }
    }

    private func setFontSize(_ size: CGFloat) {
        let size = min(24, max(10, size.rounded()))
        guard let terminal = selected?.view, terminal.font.pointSize != size,
              !terminal.getTerminal().isCurrentBufferAlternate,
              terminal.getTerminal().mouseMode == .off else { return }
        let wasReadingHistory = terminal.canScroll && terminal.scrollPosition < 0.99
        let position = terminal.scrollPosition
        fontSize = size
        UserDefaults.standard.set(Double(size), forKey: "TerminalFontSize")
        terminal.font = .monospacedSystemFont(ofSize: size, weight: .regular)
        if wasReadingHistory { terminal.scroll(toPosition: position) }
    }

    @objc private func openSearch() {
        guard selected != nil else { return }
        header.isHidden = true
        searchBar.isHidden = false
        updateFooter()
        searchField.text = nil
        searchQueryEdited()
        searchField.becomeFirstResponder()
    }

    @objc private func closeSearch() {
        searchField.resignFirstResponder()
        selected?.view.clearSearch()
        searchBar.isHidden = true
        header.isHidden = true
        updateFooter()
        selected?.view.becomeFirstResponder()
        refreshSelection()
    }

    @objc private func searchQueryEdited() {
        noMatches.isHidden = true
        selected?.view.clearSearch()
    }

    @objc private func previousSearchResult() { find(forward: false) }
    @objc private func nextSearchResult() { find(forward: true) }

    private func find(forward: Bool) {
        guard let query = searchField.text, !query.isEmpty, let terminal = selected?.view else { return }
        let found = forward ? terminal.findNext(query) : terminal.findPrevious(query)
        noMatches.isHidden = found
        if found { terminal.revealSearchResult() }
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        nextSearchResult()
        return false
    }

    @objc private func copySelection() {
        guard let terminal = selected?.view, terminal.selectionActive else { return }
        terminal.copy(self)
    }

    private func refreshSelection() {
        copyButton.isHidden = selected?.view.selectionActive != true
    }

    @objc private func openTerminal() {
        let terminal = GuestTerminalView(frame: viewport.bounds, font: .monospacedSystemFont(ofSize: fontSize, weight: .regular))
        terminal.autocapitalizationType = .none
        terminal.autocorrectionType = .no
        terminal.spellCheckingType = .no
        terminal.smartQuotesType = .no
        terminal.smartDashesType = .no
        terminal.smartInsertDeleteType = .no
        terminal.keyboardAppearance = .dark
        let accessory = TerminalKeys(terminal: terminal, symbols: selectedSymbols)
        accessory.extensionActions = { [weak self] in self?.moreActions() ?? [] }
        accessory.settingsActions = { [weak self] in self?.appearanceActions() ?? [] }
        terminal.inputAccessoryView = accessory
        terminal.onFontChange = { [weak self] in self?.setFontSize($0) }
        terminal.onPasteReview = { [weak self, weak terminal] text in
            guard let terminal else { return }
            self?.reviewTerminalPaste(text, terminal: terminal)
        }
        terminal.installZoom()
        terminal.nativeForegroundColor = .white
        terminal.nativeBackgroundColor = terminalBackground
        terminal.caretColor = accent
        terminal.selectedTextBackgroundColor = UIColor(red: 0.17, green: 0.38, blue: 0.38, alpha: 1)
        terminal.selectionHandleColor = accent
        terminal.getTerminal().setCursorStyle(.steadyBlock)
        terminal.terminalDelegate = self
        terminal.accessibilityLabel = "Terminal output"
        terminal.accessibilityIdentifier = "terminal.viewport"
        terminal.isAccessibilityElement = true
        terminal.onSelectionChanged = { [weak self] in self?.refreshSelection() }
        let tab = Tab(view: terminal, number: nextNumber)
        nextNumber += 1
        tabs.append(tab)
        select(tab)
        terminal.becomeFirstResponder()
        view.layoutIfNeeded()
        let geometry = terminal.getTerminal()
        tab.session = engine.open(rows: UInt(max(1, geometry.rows)), columns: UInt(max(1, geometry.cols))) {
            [weak self, weak tab] bytes, skipped in
            guard let self, let tab else { return }
            let previousStatus = tab.status
            if !bytes.isEmpty {
                tab.view.feed(byteArray: Array(bytes)[...])
                if tab.status == "Starting Alpine…" { tab.status = "Local Linux" }
            }
            if skipped > 0 { tab.status = "Preview limited · log saved" }
            if selected === tab, tab.status != previousStatus { refreshStatus() }
        } completion: { [weak self, weak tab] status, error in
            guard let self, let tab else { return }
            tab.session = nil
            if tab.closing && error == nil {
                remove(tab)
            } else {
                tab.closing = false
                tab.status = error ?? "Exited \(status)"
                refreshStatus()
            }
        }
        tab.logURL = tab.session?.logURL
        refreshStatus()
    }

    private func select(_ tab: Tab?) {
        guard selected !== tab else { return }
        let previous = selected?.view
        selected = tab
        if let terminal = tab?.view {
            terminal.translatesAutoresizingMaskIntoConstraints = false
            viewport.addSubview(terminal)
            NSLayoutConstraint.activate([
                terminal.topAnchor.constraint(equalTo: viewport.topAnchor),
                terminal.bottomAnchor.constraint(equalTo: viewport.bottomAnchor),
                terminal.leadingAnchor.constraint(equalTo: viewport.leadingAnchor),
                terminal.trailingAnchor.constraint(equalTo: viewport.trailingAnchor),
            ])
            if previous?.isFirstResponder == true {
                _ = previous?.resignFirstResponder()
                _ = terminal.becomeFirstResponder()
            }
        }
        if previous?.isFirstResponder == true { _ = previous?.resignFirstResponder() }
        previous?.removeFromSuperview()
        refreshSessionMenu()
        refreshStatus()
    }

    private func refreshSessionMenu() {
        sessionMenu.configuration?.title = selected?.title ?? "Sessions"
        sessionMenu.menu = UIMenu(children: tabs.map { tab in
            UIAction(title: tab.title, state: tab === selected ? .on : .off) { [weak self, weak tab] _ in
                if let tab { self?.select(tab) }
            }
        })
        sessionMenu.isEnabled = !tabs.isEmpty
    }

    private func refreshStatus() {
        statusLabel.text = selected?.status ?? "No session"
        let interactive = selected?.session != nil && selected?.closing == false
        interruptButton.isEnabled = interactive
        keyboardButton.isEnabled = interactive
        sessionMenu.accessibilityHint = footer.isHidden ? selected?.status : nil
        searchButton.isEnabled = selected != nil
        refreshSelection()
    }

    private func remove(_ tab: Tab) {
        tab.view.updateUiClosed()
        tabs.removeAll { $0 === tab }
        if selected === tab {
            select(tabs.last)
            if tabs.isEmpty { openTerminal() }
            else { selected?.view.becomeFirstResponder() }
        } else {
            refreshSessionMenu()
        }
    }

    @objc private func closeTerminal() {
        guard let tab = selected else { return }
        if let session = tab.session {
            tab.closing = true
            tab.status = "Closing…"
            tab.view.resignFirstResponder()
            session.close()
            refreshStatus()
        } else {
            remove(tab)
        }
    }

    @objc private func toggleKeyboard() {
        guard let terminal = selected?.view else { return }
        if terminal.isFirstResponder {
            terminal.resignFirstResponder()
        } else {
            terminal.becomeFirstResponder()
        }
    }

    @objc private func interrupt() {
        selected?.session?.sendInput(Data([0x03]))
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        guard newRows > 0, newCols > 0 else { return }
        tabs.first { $0.view === source }?.session?.resize(rows: UInt(newRows), columns: UInt(newCols))
    }

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        tabs.first { $0.view === source }?.session?.sendInput(Data(data))
    }

    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func requestOpenLink(source: TerminalView, link: String, params: [String: String]) {}
    func bell(source: TerminalView) {}
    func clipboardCopy(source: TerminalView, content: Data) {}
    func iTermContent(source: TerminalView, content: ArraySlice<UInt8>) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}


private final class LocalScriptViewController: UIViewController, UIDocumentPickerDelegate {
    private let engine: NTTerminalEngine
    private let editor = UITextView(usingTextLayoutManager: true)
    private let output = UITextView()
    private let status = UILabel()
    private let streams = UISegmentedControl(items: ["stdout", "stderr"])
    private var run: NTScriptRun?
    private var running = false
    private var timer: Timer?
    private var scriptURL: URL?
    private var importing = false
    private var previousPreview: Data?
    private static let maximumClipboardBytes = 8 * 1024 * 1024

    init(engine: NTTerminalEngine) {
        self.engine = engine
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Use init(engine:)") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Local script"
        view.backgroundColor = .systemBackground
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done, target: self, action: #selector(dismissEditor))
        pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self)
        let configuration = UIPasteControl.Configuration()
        configuration.displayMode = .labelOnly
        let paste = UIPasteControl(configuration: configuration)
        paste.target = self
        paste.accessibilityIdentifier = "script.paste"
        let files = row([
            button("Import", #selector(importScript)), button("Export", #selector(exportScript)), paste,
        ])
        let actions = row([
            button("Run", #selector(runScript)), button("Cancel", #selector(cancelRun)),
            button("Copy", #selector(copyOutput)), button("Save log", #selector(exportOutput)),
        ])
        editor.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        editor.accessibilityIdentifier = "script.editor"
        editor.accessibilityLabel = "Script editor"
        editor.autocapitalizationType = .none
        editor.autocorrectionType = .no
        editor.smartQuotesType = .no
        editor.smartDashesType = .no
        editor.smartInsertDeleteType = .no
        editor.spellCheckingType = .no
        editor.backgroundColor = .secondarySystemBackground

        output.font = editor.font
        output.accessibilityIdentifier = "script.output"
        output.isEditable = false
        output.backgroundColor = .secondarySystemBackground
        streams.selectedSegmentIndex = 0
        streams.addTarget(self, action: #selector(changeStream), for: .valueChanged)
        status.font = .systemFont(ofSize: 13)
        status.accessibilityIdentifier = "script.status"
        status.numberOfLines = 3
        status.text = "Paste or import a UTF-8 shell script. Run sends it to the local shell."

        let pane = UIStackView(arrangedSubviews: [files, editor, actions, status, streams, output])
        pane.axis = .vertical
        pane.spacing = 7
        pane.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pane)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            pane.topAnchor.constraint(equalTo: guide.topAnchor, constant: 6),
            pane.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 10),
            pane.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -10),
            pane.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor, constant: -6),
            editor.heightAnchor.constraint(equalTo: output.heightAnchor, multiplier: 1.4),
        ])
    }

    func prepareImportedText(_ text: String) {
        loadViewIfNeeded()
        guard !running else {
            status.text = "A script is already running. Finish or cancel it before importing."
            return
        }
        editor.text = text
        status.text = "Review the text. Run executes a noninteractive script; stdin is /dev/null."
    }

    func prepareCommand(_ command: String) {
        loadViewIfNeeded()
        guard !running else {
            status.text = "A mount operation is still running. Cancel or finish it first."
            return
        }
        editor.text = command
        status.text = "Review the mount command, then tap Run. No command has been executed."
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshOutput()
        if running { startPreviewTimer() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        timer?.invalidate()
    }

    private func row(_ items: [UIView]) -> UIStackView {
        let row = UIStackView(arrangedSubviews: items)
        row.distribution = .fillEqually
        return row
    }

    private func button(_ title: String, _ action: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.titleLabel?.font = .systemFont(ofSize: 13, weight: .regular)
        button.addTarget(self, action: action, for: .touchUpInside)
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return button
    }

    @objc private func dismissEditor() { dismiss(animated: true) }

    override func paste(itemProviders: [NSItemProvider]) {
        guard let provider = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else {
            status.text = "The clipboard has no text."
            return
        }
        provider.loadObject(ofClass: NSString.self) { [weak self] object, _ in
            DispatchQueue.main.async {
                if let text = object as? String {
                    self?.insertPastedScript(text)
                } else {
                    self?.status.text = "Could not load clipboard text."
                }
            }
        }
    }

    private func insertPastedScript(_ text: String) {
        guard text.utf8.count <= Self.maximumClipboardBytes else {
            status.text = "Clipboard text exceeds 8 MiB. Import a UTF-8 file instead."
            return
        }
        let content = editor.text as NSString
        let selection = editor.isFirstResponder ? editor.selectedRange : NSRange(location: 0, length: content.length)
        editor.text = content.replacingCharacters(in: selection, with: text)
        NTImportClipboardText(text)
        status.text = "\(text.utf8.count) bytes pasted. Tap Run to execute."
    }

    @objc private func runScript() {
        guard !running, let script = editor.text.data(using: .utf8), !script.isEmpty else { return }
        editor.resignFirstResponder()
        previousPreview = nil
        output.text = nil
        running = true
        status.text = "Running \(script.count) bytes locally…"
        let launched = ProcessInfo.processInfo.systemUptime
        run = engine.run(script: script) { [weak self] exit, error in
            guard let self else { return }
            running = false
            timer?.invalidate()
            refreshOutput()
            let seconds = ProcessInfo.processInfo.systemUptime - launched
            status.text = error ?? String(format: "Exit %d · %.2f s · %d bytes", exit, seconds, script.count)
        }
        startPreviewTimer()
    }

    private func startPreviewTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.refreshOutput()
        }
    }

    @objc private func cancelRun() {
        if running {
            run?.cancel()
            status.text = "Stopping script…"
        }
    }

    private var selectedLog: URL? {
        streams.selectedSegmentIndex == 0 ? run?.stdoutURL : run?.stderrURL
    }

    @objc private func changeStream() {
        previousPreview = nil
        output.text = nil
        refreshOutput()
    }

    private func refreshOutput() {
        guard let file = selectedLog, let handle = try? FileHandle(forReadingFrom: file) else { return }
        defer { try? handle.close() }
        let limit: UInt64 = 32 * 1024
        guard let size = try? handle.seekToEnd() else { return }
        do {
            try handle.seek(toOffset: size > limit ? size - limit : 0)
            let data = try handle.read(upToCount: Int(limit)) ?? Data()
            guard data != previousPreview else { return }
            previousPreview = data
            output.text = String(decoding: data, as: UTF8.self)
        } catch {
            return
        }
    }

    @objc private func copyOutput() {
        guard let log = selectedLog,
              let handle = try? FileHandle(forReadingFrom: log) else { return }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: Self.maximumClipboardBytes + 1),
              data.count <= Self.maximumClipboardBytes,
              let text = String(data: data, encoding: .utf8) else {
            status.text = "Use Save log to export these bytes."
            return
        }
        NTCopyClipboardText(text)
        status.text = "\(data.count) bytes copied."
    }

    @objc private func importScript() {
        importing = true
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.plainText, .shellScript], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    @objc private func exportScript() {
        let id = UUID().uuidString
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        let file = directory.appendingPathComponent("NativeTerm-script-\(id.prefix(8)).sh")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data(editor.text.utf8).write(to: file, options: .atomic)
            scriptURL = file
            export(file)
        } catch {
            status.text = "Could not prepare the script for export."
        }
    }

    @objc private func exportOutput() {
        guard let log = selectedLog, FileManager.default.fileExists(atPath: log.path) else { return }
        export(log)
    }

    private func export(_ file: URL) {
        importing = false
        let picker = UIDocumentPickerViewController(forExporting: [file], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if !importing {
            if let file = urls.first { status.text = "Exported \(file.lastPathComponent)" }
            finishExport()
            return
        }
        guard let file = urls.first else { return }
        status.text = "Importing script…"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let scoped = file.startAccessingSecurityScopedResource()
            defer { if scoped { file.stopAccessingSecurityScopedResource() } }
            var coordinationError: NSError?
            var imported: (text: String, count: Int)?
            NSFileCoordinator().coordinate(readingItemAt: file, options: [], error: &coordinationError) { url in
                if let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) {
                    imported = (text, data.count)
                }
            }
            let result = coordinationError == nil ? imported : nil
            DispatchQueue.main.async {
                guard let self else { return }
                guard let result else {
                    self.status.text = "Could not import a UTF-8 script."
                    return
                }
                self.editor.text = result.text
                self.status.text = "\(result.count) bytes imported. Tap Run to execute."
            }
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        finishExport()
    }

    private func finishExport() {
        if let scriptURL {
            try? FileManager.default.removeItem(at: scriptURL.deletingLastPathComponent())
            self.scriptURL = nil
        }
    }
}

import CoreBluetooth

// Main queue only. No restoration, background mode, or peripheral writes.
private final class NTBluetooth: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    static let shared = NTBluetooth()
    var manager: CBCentralManager?
    var found = [UUID: CBPeripheral]()
    var rows = [UUID: String]()
    var peer: CBPeripheral?
    var values = [CBCharacteristic]()
    var pending = 0
    var status = "disabled" {
        didSet {
            ntBLELock.lock()
            ntBLEOutput = snapshot()
            ntBLELock.unlock()
        }
    }
    var epoch = 0
    var details = [UUID:String]()
    var strength = [UUID:Int]()
    var xiaomiOnly = false
    var verbose = false
    var sorted = false
    var focus: UUID?
    var resume = false
    var tracking: UUID?
    func requestEnable() {
        if manager != nil { return }
        guard var vc = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?.keyWindow?.rootViewController else { return }
        while let next = vc.presentedViewController { vc = next }
        guard !(vc is UIAlertController) else { return }
        let alert = UIAlertController(title: "啟用 BLE？", message: "所有本機終端都能在前景掃描、連線和讀取藍牙裝置。切回前景時會恢復權限，直到停用或結束 NT。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "啟用", style: .default) { _ in self.enable() })
        vc.present(alert, animated: true)
    }
    func enable() {
        guard manager == nil else { return }
        status = "waiting for Bluetooth"
        manager = CBCentralManager(delegate: self, queue: .main)
        NotificationCenter.default.addObserver(self, selector: #selector(suspendBLE),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
    }
        // Foreground access lasts only for this process.
    @objc func suspendBLE() {
        disable()
        resume = true
        NotificationCenter.default.addObserver(self, selector: #selector(resumeBLE),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }
    @objc func resumeBLE() {
        guard resume else { return }
        NotificationCenter.default.removeObserver(self)
        resume = false
        enable()
    }
    @objc func disable() {
        resume = false
        NotificationCenter.default.removeObserver(self)
        reset()
        manager?.delegate = nil
        manager = nil
        status = "disabled"
    }
    func reset() {
        epoch += 1
        if manager?.state == .poweredOn {
            manager?.stopScan()
            if let p = peer { manager?.cancelPeripheralConnection(p) }
        }
        peer?.delegate = nil
        peer = nil
        values.removeAll()
        pending = 0
        found.removeAll()
        rows.removeAll()
        focus = nil
        tracking = nil
        strength.removeAll()
        details.removeAll()
        xiaomiOnly = false
        verbose = false
        sorted = false
    }
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === manager else { return }
        reset()
        status = central.state == .poweredOn ? "ready" : "Bluetooth unavailable (\(central.state.rawValue))"
    }
    func run(_ input: String) {
        let command = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if command == "enable" { requestEnable(); return }
        if command == "disable" { disable(); return }
        guard let m = manager, m.state == .poweredOn else { return }
        let args = input.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        switch args.first {
        case "connected":
            let ids = args.count > 1 ? Array(args.dropFirst()) : ["1800","1801","180A","180D","180F","FE95","FEE0","FEE1","FDAB","FE86"]
            guard ids.allSatisfy({ UUID(uuidString: $0) != nil || $0.range(of: "^(?:[a-fA-F0-9]{4}|[a-fA-F0-9]{8})$", options: .regularExpression) != nil }) else { status = "invalid service UUID"; return }
            guard peer == nil else { status = "disconnect first"; return }
            reset()
            var services = [UUID:[String]]()
            for id in ids {
                for p in m.retrieveConnectedPeripherals(withServices: [CBUUID(string: id)]) {
                    found[p.identifier] = p
                    services[p.identifier, default: []].append(id)
                    let name = (p.name ?? "-").components(separatedBy: .controlCharacters).joined()
                    rows[p.identifier] = "\(p.identifier) \(name) services=\(services[p.identifier]!.joined(separator: ","))"
                    details[p.identifier] = "system connected"
                }
            }
            status = rows.isEmpty ? "NO result" : "system connected (service matches)"
        case "info":
            guard args.count == 2, let id = UUID(uuidString: args[1]), rows[id] != nil else { status = "unknown UUID"; return }
            focus = id
            status = (rows[id] ?? "") + " " + (details[id] ?? "")
        case "rssi":
            guard args.count == 2, let id = UUID(uuidString: args[1]), let p = found[id] else { status = "unknown UUID"; return }
            if p === peer && p.state == .connected { p.readRSSI(); return }
            guard peer == nil else { status = "disconnect first"; return }
            reset()
            tracking = id
            status = "tracking"
            m.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey:true])
            let token = epoch
            DispatchQueue.main.asyncAfter(deadline: .now()+10) {
                guard self.epoch == token else { return }
                m.stopScan()
                self.tracking = nil
                self.status = self.rows.isEmpty ? "NO result" : "finished"
            }
        case "scan":
            reset()
            verbose = args.contains("-v")
            sorted = args.contains("--sort")
            xiaomiOnly = args.contains("--xiaomi")
            status = "scanning"
            m.scanForPeripherals(withServices: nil)
            let token = epoch
            DispatchQueue.main.asyncAfter(deadline: .now()+8) {
                guard token == self.epoch else { return }
                m.stopScan()
                self.status = self.rows.isEmpty ? "NO result" : "scan complete"
            }
        case "connect":
            guard peer == nil, args.count == 2, let id = UUID(uuidString: args[1]),
                  let p = found[id] else { status = "scan first or disconnect current device"; return }
            epoch += 1
            m.stopScan()
            peer = p
            p.delegate = self
            status = "connecting \(id)"
            m.connect(p)
            let token = epoch
            DispatchQueue.main.asyncAfter(deadline: .now()+15) {
                if token == self.epoch && p.state == .connecting {
                    self.reset()
                    self.status = "connection timeout"
                }
            }
        case "disconnect":
            reset()
            status = "disconnected"
        case "read":
            guard args.count == 2, let p = peer, p.state == .connected else { status = "connect first"; return }
            let matches = values.filter { $0.uuid.uuidString == args[1].uppercased() }
            guard matches.count == 1, let c = matches.first, c.properties.contains(.read)
            else { status = "UUID absent, ambiguous or unreadable"; return }
            status = "reading"
            p.readValue(for: c)
        default: status = "invalid command"
        }
    }
    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard central === manager, central.isScanning, found.count < 150 else { return }
        if let id = tracking, id != p.identifier { return }
        let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? p.name ?? "-"
        let safe = name.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let ad = advertisementData
        let manufacturer = ad[CBAdvertisementDataManufacturerDataKey] as? Data ?? Data()
        let serviceData = ad[CBAdvertisementDataServiceDataKey] as? [CBUUID:Data] ?? [:]
        let services = Set((ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []).map { $0.uuidString } + serviceData.keys.map { $0.uuidString }).sorted()
        let mi = manufacturer.starts(with: [0x8f,0x03]) || services.contains("FE95") || name.lowercased().contains("xiaomi") || name.lowercased().contains("mi band")
        guard !xiaomiOnly || mi else { return }
        func hex(_ d: Data) -> String { d.map { String(format:"%02X", $0) }.joined() }
        let can = (ad[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue
        var fields = ["connectable=" + (can.map { $0 ? "yes" : "no" } ?? "?")]
        if !manufacturer.isEmpty { fields.append("manufacturer=" + hex(manufacturer)) }
        if !services.isEmpty { fields.append("services=" + services.joined(separator:",")) }
        for (k,v) in serviceData { fields.append(k.uuidString + "=" + hex(v)) }
        found[p.identifier] = p
        strength[p.identifier] = RSSI.intValue
        details[p.identifier] = fields.joined(separator:" ")
        rows[p.identifier] = "\(p.identifier) \(RSSI) dBm \(String(safe))" + (mi ? " [Xiaomi?]" : "")
        if tracking != nil { status = "tracking" }
    }
    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        guard p === peer else { return }
        status = "discovering"
        p.discoverServices(nil)
    }
    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard p === peer else { return }
        reset()
        status = "connection failed"
    }
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard p === peer else { return }
        reset()
        status = "disconnected"
    }
    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard p === peer else { return }
        guard error == nil, let services = p.services else { status = "service discovery failed"; return }
        pending = services.count
        status = pending == 0 ? "NO result" : "discovering characteristics"
        for s in services { p.discoverCharacteristics(nil, for: s) }
    }
    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard p === peer else { return }
        values += service.characteristics ?? []
        pending -= 1
        if error != nil { status = "partial discovery" }
        if pending == 0 && status != "partial discovery" { status = "connected \(p.identifier)" }
    }
    func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
        guard p === peer else { return }
        guard error == nil, let data = c.value else { status = "read failed"; return }
        let hex = data.map { String(format: "%02X", $0) }.joined()
        let ascii = String(data.map { (32...126).contains($0) ? Character(UnicodeScalar($0)) : "." })
        status = "\(c.uuid.uuidString) \(hex) \(ascii)"
    }
    func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
        guard peripheral === peer else { return }
        status = error == nil ? "\(RSSI) dBm" : "RSSI unavailable"
    }
    func snapshot() -> String {
        var result = [status]
        if let p = peer {
            for s in p.services ?? [] {
                result.append("service " + s.uuid.uuidString)
                for c in s.characteristics ?? [] {
                    result.append("  \(c.uuid.uuidString) flags=\(c.properties.rawValue)" + (c.properties.contains(.read) ? " read" : ""))
                }
            }
         } else {
            let keys = rows.keys.sorted { a,b in
                if sorted && strength[a] != strength[b] { return (strength[a] ?? -200) > (strength[b] ?? -200) }
                return a.uuidString < b.uuidString
            }
            for id in keys where focus == nil {
                result.append((rows[id] ?? "") + ((verbose || focus != nil) ? " " + (details[id] ?? "") : ""))
            }
        }
        return result.joined(separator: "\n") + "\n"
    }
}

private let ntBLELock = NSLock()
private var ntBLEOutput = "disabled\n"
@_cdecl("NTBLECopy")
func ntBLECopy() -> UnsafeMutablePointer<CChar>? {
    ntBLELock.lock()
    defer { ntBLELock.unlock() }
    return strdup(ntBLEOutput)
}
@_cdecl("NTBLECommand")
func ntBLECommand(_ bytes: UnsafePointer<CChar>) {
    let cmd = String(cString: bytes)
    DispatchQueue.main.async {
        guard UIApplication.shared.applicationState == .active else { return }
        NTBluetooth.shared.run(cmd)
    }
}
