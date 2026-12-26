import UIKit

/// First-launch Apple-style Welcome Setup Wizard (also reopenable anytime from Settings):
/// Lets the user pick Language, Theme, Icon Style (Modern vs Classic iOS 12), Player Style (Modern / iOS 13 / iOS 12),
/// and optionally sign in to YouTube Music.
final class WelcomeSetupViewController: UIViewController {
    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    private let iconImageView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    private let langButton = UIButton(type: .system)
    private let themeSegment = UISegmentedControl()
    private let iconsSegment = UISegmentedControl()
    private let playerSegment = UISegmentedControl()

    private let langHeader = UILabel()
    private let themeHeader = UILabel()
    private let iconsHeader = UILabel()
    private let playerHeader = UILabel()
    private let playerDescLabel = UILabel()

    private let signInButton = UIButton(type: .system)
    private let continueButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        setupUI()
        syncFromStore()
        applyThemeAndLocalization()

        NotificationCenter.default.addObserver(self, selector: #selector(applyThemeAndLocalization), name: .themeDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyThemeAndLocalization), name: .languageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyThemeAndLocalization), name: .authStateDidChange, object: nil)
    }

    private func setupUI() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)

        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.alignment = .fill
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -124),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor, constant: 24),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor, constant: 24),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor, constant: -24),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -24),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor, constant: -48)
        ])

        // App icon hero
        let iconWrap = UIView()
        iconWrap.translatesAutoresizingMaskIntoConstraints = false
        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconImageView.image = UIImage(named: "IconPreviewDefault")
        iconImageView.contentMode = .scaleAspectFill
        iconImageView.layer.cornerRadius = 18
        iconImageView.layer.masksToBounds = true
        iconWrap.addSubview(iconImageView)
        NSLayoutConstraint.activate([
            iconImageView.centerXAnchor.constraint(equalTo: iconWrap.centerXAnchor),
            iconImageView.topAnchor.constraint(equalTo: iconWrap.topAnchor),
            iconImageView.bottomAnchor.constraint(equalTo: iconWrap.bottomAnchor),
            iconImageView.widthAnchor.constraint(equalToConstant: 78),
            iconImageView.heightAnchor.constraint(equalToConstant: 78)
        ])
        contentStack.addArrangedSubview(iconWrap)

        titleLabel.font = UIFont.systemFont(ofSize: 28, weight: .bold)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 2
        contentStack.addArrangedSubview(titleLabel)

        subtitleLabel.font = UIFont.systemFont(ofSize: 15, weight: .regular)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0
        contentStack.addArrangedSubview(subtitleLabel)
        contentStack.setCustomSpacing(24, after: subtitleLabel)

        // Language (supports all 8 languages + System Auto)
        configureHeader(langHeader)
        contentStack.addArrangedSubview(langHeader)
        langButton.contentHorizontalAlignment = .left
        langButton.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        langButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
        langButton.layer.cornerRadius = 10
        langButton.layer.borderWidth = 1
        langButton.addTarget(self, action: #selector(handleLanguageTap), for: .touchUpInside)
        contentStack.addArrangedSubview(langButton)

        // Theme
        configureHeader(themeHeader)
        contentStack.addArrangedSubview(themeHeader)
        themeSegment.insertSegment(withTitle: "Dark", at: 0, animated: false)
        themeSegment.insertSegment(withTitle: "Light", at: 1, animated: false)
        themeSegment.insertSegment(withTitle: "Auto", at: 2, animated: false)
        themeSegment.addTarget(self, action: #selector(handleThemeChanged), for: .valueChanged)
        contentStack.addArrangedSubview(themeSegment)

        // Icon Pack
        configureHeader(iconsHeader)
        contentStack.addArrangedSubview(iconsHeader)
        iconsSegment.insertSegment(withTitle: "Modern", at: 0, animated: false)
        iconsSegment.insertSegment(withTitle: "iOS 12", at: 1, animated: false)
        iconsSegment.addTarget(self, action: #selector(handleIconsChanged), for: .valueChanged)
        contentStack.addArrangedSubview(iconsSegment)

        // Player & Layout Style (works on both iPhone and iPad!)
        configureHeader(playerHeader)
        contentStack.addArrangedSubview(playerHeader)
        playerSegment.insertSegment(withTitle: "iOS 14+", at: 0, animated: false)
        playerSegment.insertSegment(withTitle: "iOS 13", at: 1, animated: false)
        playerSegment.insertSegment(withTitle: "iOS 12", at: 2, animated: false)
        playerSegment.addTarget(self, action: #selector(handlePlayerChanged), for: .valueChanged)
        contentStack.addArrangedSubview(playerSegment)

        playerDescLabel.font = UIFont.systemFont(ofSize: 12, weight: .regular)
        playerDescLabel.numberOfLines = 2
        contentStack.addArrangedSubview(playerDescLabel)

        // Bottom fixed buttons
        signInButton.translatesAutoresizingMaskIntoConstraints = false
        signInButton.titleLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        signInButton.layer.cornerRadius = 12
        signInButton.layer.borderWidth = 1
        signInButton.addTarget(self, action: #selector(handleSignIn), for: .touchUpInside)

        continueButton.translatesAutoresizingMaskIntoConstraints = false
        continueButton.backgroundColor = Theme.accent
        continueButton.setTitleColor(.white, for: .normal)
        continueButton.titleLabel?.font = UIFont.systemFont(ofSize: 17, weight: .bold)
        continueButton.layer.cornerRadius = 12
        continueButton.addTarget(self, action: #selector(handleContinue), for: .touchUpInside)

        view.addSubview(signInButton)
        view.addSubview(continueButton)
        NSLayoutConstraint.activate([
            continueButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            continueButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            continueButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -14),
            continueButton.heightAnchor.constraint(equalToConstant: 50),

            signInButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            signInButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            signInButton.bottomAnchor.constraint(equalTo: continueButton.topAnchor, constant: -10),
            signInButton.heightAnchor.constraint(equalToConstant: 46)
        ])
    }

    private func configureHeader(_ label: UILabel) {
        label.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
    }

    private func syncFromStore() {
        switch LibraryStore.shared.appearanceMode {
        case .dark: themeSegment.selectedSegmentIndex = 0
        case .light: themeSegment.selectedSegmentIndex = 1
        case .system: themeSegment.selectedSegmentIndex = 2
        }

        iconsSegment.selectedSegmentIndex = LibraryStore.shared.classicIOS12Icons ? 1 : 0

        switch LibraryStore.shared.playerStyle {
        case .modern: playerSegment.selectedSegmentIndex = 0
        case .ios13: playerSegment.selectedSegmentIndex = 1
        case .ios12: playerSegment.selectedSegmentIndex = 2
        }
    }

    @objc private func applyThemeAndLocalization() {
        view.backgroundColor = Theme.background
        titleLabel.textColor = Theme.textPrimary
        subtitleLabel.textColor = Theme.textSecondary
        langHeader.textColor = Theme.textSecondary
        themeHeader.textColor = Theme.textSecondary
        iconsHeader.textColor = Theme.textSecondary
        playerHeader.textColor = Theme.textSecondary
        playerDescLabel.textColor = Theme.textSecondary

        [themeSegment, iconsSegment, playerSegment].forEach {
            $0.tintColor = Theme.accent
        }

        langButton.backgroundColor = Theme.surface
        langButton.setTitleColor(Theme.textPrimary, for: .normal)
        langButton.layer.borderColor = Theme.separator.cgColor
        langButton.setTitle("\(LibraryStore.shared.appLanguage.displayName)  ▾", for: .normal)

        titleLabel.text = L10n.t("Welcome to BitChord Legacy", "Bienvenido a BitChord Legacy")
        subtitleLabel.text = L10n.t(
            "Customize how BitChord looks and behaves. You can change any of these later in Settings.",
            "Personaliza cómo se ve y funciona BitChord. Puedes cambiar todo esto cuando quieras en Ajustes."
        )

        langHeader.text = L10n.t("Language", "Idioma")

        themeHeader.text = L10n.t("Appearance", "Apariencia")
        themeSegment.setTitle(L10n.t("Dark", "Oscuro"), forSegmentAt: 0)
        themeSegment.setTitle(L10n.t("Light", "Claro"), forSegmentAt: 1)
        themeSegment.setTitle(L10n.t("System", "Sistema"), forSegmentAt: 2)

        iconsHeader.text = L10n.t("App Icons Style", "Estilo de iconos")
        iconsSegment.setTitle(L10n.t("Modern", "Modernos"), forSegmentAt: 0)
        iconsSegment.setTitle(L10n.t("Classic iOS 12", "Clásicos iOS 12"), forSegmentAt: 1)

        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        playerHeader.text = isPad
            ? L10n.t("iPad Layout & Player Style", "Diseño de iPad y reproductor")
            : L10n.t("Now Playing Style", "Estilo del reproductor")
        playerSegment.setTitle(L10n.t("Modern (14+)", "Moderno (14+)"), forSegmentAt: 0)
        playerSegment.setTitle("iOS 13", forSegmentAt: 1)
        playerSegment.setTitle("iOS 12", forSegmentAt: 2)
        if isPad {
            switch LibraryStore.shared.playerStyle {
            case .modern:
                playerDescLabel.text = L10n.t("Apple Music iPadOS sidebar + full-screen split player", "Barra lateral moderna de iPad + reproductor a pantalla completa")
            case .ios13:
                playerDescLabel.text = L10n.t("Bottom tab bar + right-side expanding iOS 13 player with Lyrics", "Barra inferior + reproductor iOS 13 con Letras en el lado derecho")
            case .ios12:
                playerDescLabel.text = L10n.t("Bottom tab bar + right-side expanding classic iOS 12 player", "Barra inferior + reproductor clásico iOS 12 en el lado derecho")
            }
        } else {
            playerDescLabel.text = LibraryStore.shared.playerStyle.subtitle
        }

        if AuthStore.shared.isSignedIn {
            signInButton.setTitle(L10n.t("Signed in to YouTube Music ✓", "Sesión iniciada en YouTube Music ✓"), for: .normal)
            signInButton.setTitleColor(Theme.losslessBadge, for: .normal)
            signInButton.layer.borderColor = Theme.losslessBadge.cgColor
        } else {
            signInButton.setTitle(L10n.t("Sign in to YouTube Music (Optional)", "Iniciar sesión en YouTube Music (Opcional)"), for: .normal)
            signInButton.setTitleColor(Theme.accent, for: .normal)
            signInButton.layer.borderColor = Theme.accent.cgColor
        }

        continueButton.setTitle(L10n.t("Start Listening", "Empezar a escuchar"), for: .normal)
    }

    @objc private func handleLanguageTap() {
        let sheet = UIAlertController(title: L10n.t("Language", "Idioma"), message: nil, preferredStyle: .actionSheet)
        for lang in AppLanguage.allCases {
            sheet.addAction(UIAlertAction(title: lang.displayName, style: .default) { _ in
                LibraryStore.shared.appLanguage = lang
            })
        }
        sheet.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = langButton
            pop.sourceRect = langButton.bounds
        }
        present(sheet, animated: true)
    }

    @objc private func handleThemeChanged() {
        let modes: [AppAppearanceMode] = [.dark, .light, .system]
        LibraryStore.shared.appearanceMode = modes[themeSegment.selectedSegmentIndex]
    }

    @objc private func handleIconsChanged() {
        LibraryStore.shared.classicIOS12Icons = (iconsSegment.selectedSegmentIndex == 1)
    }

    @objc private func handlePlayerChanged() {
        let styles: [PlayerStyleMode] = [.modern, .ios13, .ios12]
        LibraryStore.shared.playerStyle = styles[playerSegment.selectedSegmentIndex]
        applyThemeAndLocalization()
    }

    @objc private func handleSignIn() {
        let loginVC = YouTubeLoginViewController()
        let nav = UINavigationController(rootViewController: loginVC)
        nav.modalPresentationStyle = .fullScreen
        present(nav, animated: true)
    }

    @objc private func handleContinue() {
        LibraryStore.shared.hasCompletedOnboarding = true
        dismiss(animated: true)
    }
}
