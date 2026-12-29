import MobileCoreServices
import UIKit

// MARK: - Main Categorized Settings Screen

final class SettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true
        applyLocalizedTitle()

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .libraryDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .authStateDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .languageDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: .themeDidChange, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    @objc private func applyTheme() {
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.reloadData()
    }

    private func applyLocalizedTitle() {
        navigationItem.title = L10n.t("Settings", "Ajustes")
    }

    @objc private func reload() {
        applyLocalizedTitle()
        tableView.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 4
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return L10n.t("YouTube Music Account", "Cuenta de YouTube Music")
        case 1: return L10n.t("Preferences", "Preferencias")
        case 2: return L10n.t("Data & General", "Datos y general")
        default: return L10n.t("About", "Acerca de")
        }
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return L10n.t(
                "Sign in to sync your personalized Home feed, Liked Music, History, Albums, Artists, and YouTube Music playlists.",
                "Inicia sesión para sincronizar tu Inicio, Canciones que te gustan, Historial, Álbumes, Artistas y Playlists de YouTube Music."
            )
        }
        return nil
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return AuthStore.shared.isSignedIn ? 2 : 1
        case 1: return 4
        case 2: return 4
        default: return 2
        }
    }

    private func makeCategoryBadge(icon: IconFactory.Name, color: UIColor) -> UIImage {
        let size = CGSize(width: 29, height: 29)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let rect = CGRect(origin: .zero, size: size)
            color.setFill()
            UIBezierPath(roundedRect: rect, cornerRadius: 7).fill()
            let glyph = IconFactory.image(icon, size: 16, color: .white)
            let tinted: UIImage
            if #available(iOS 13.0, *) {
                tinted = glyph.withTintColor(.white, renderingMode: .alwaysOriginal)
            } else {
                let gSize = glyph.size
                tinted = UIGraphicsImageRenderer(size: gSize).image { ctx in
                    UIColor.white.setFill()
                    ctx.fill(CGRect(origin: .zero, size: gSize))
                    glyph.draw(in: CGRect(origin: .zero, size: gSize), blendMode: .destinationIn, alpha: 1.0)
                }
            }
            let maxSide: CGFloat = 17
            let scale = min(maxSide / max(tinted.size.width, 1), maxSide / max(tinted.size.height, 1))
            let drawW = tinted.size.width * scale
            let drawH = tinted.size.height * scale
            tinted.draw(in: CGRect(x: (size.width - drawW) / 2, y: (size.height - drawH) / 2, width: drawW, height: drawH))
        }.withRenderingMode(.alwaysOriginal)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            if !AuthStore.shared.isSignedIn {
                let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "SignInCell")
                cell.backgroundColor = Theme.surface
                cell.imageView?.image = makeCategoryBadge(icon: .profile, color: Theme.accent)
                cell.textLabel?.text = L10n.t("Sign in to YouTube Music", "Iniciar sesión en YouTube Music")
                cell.textLabel?.textColor = Theme.accent
                cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
                cell.detailTextLabel?.text = L10n.t("Connect your Google account or paste cookie", "Conecta tu cuenta de Google o pega tu cookie")
                cell.detailTextLabel?.textColor = Theme.textSecondary
                cell.accessoryType = .disclosureIndicator
                return cell
            } else if indexPath.row == 0 {
                let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "AccountCell")
                cell.backgroundColor = Theme.surface
                cell.imageView?.image = makeCategoryBadge(icon: .profile, color: UIColor(red: 0.20, green: 0.78, blue: 0.35, alpha: 1.0))
                cell.textLabel?.text = L10n.t("Signed in to YouTube Music", "Sesión iniciada en YouTube Music")
                cell.textLabel?.textColor = Theme.textPrimary
                cell.detailTextLabel?.text = L10n.t("Tap to switch account or refresh session", "Toca para cambiar de cuenta o renovar")
                cell.detailTextLabel?.textColor = Theme.losslessBadge
                cell.accessoryType = .disclosureIndicator
                return cell
            } else {
                let cell = UITableViewCell(style: .default, reuseIdentifier: "SignOutCell")
                cell.backgroundColor = Theme.surface
                cell.textLabel?.text = L10n.t("Sign Out", "Cerrar sesión")
                cell.textLabel?.textColor = Theme.accent
                return cell
            }
        }

        if indexPath.section == 1 {
            let cell = UITableViewCell(style: .value1, reuseIdentifier: "CategoryCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.accessoryType = .disclosureIndicator
            switch indexPath.row {
            case 0:
                cell.imageView?.image = makeCategoryBadge(icon: .settings, color: UIColor(red: 0.35, green: 0.34, blue: 0.84, alpha: 1.0))
                cell.textLabel?.text = L10n.t("Appearance & App Icon", "Apariencia e icono")
                cell.detailTextLabel?.text = LibraryStore.shared.appearanceMode.displayName
            case 1:
                cell.imageView?.image = makeCategoryBadge(icon: .lyrics, color: Theme.accent)
                cell.textLabel?.text = L10n.t("Player & Lyrics", "Reproductor y letras")
                cell.detailTextLabel?.text = LibraryStore.shared.playerStyle.shortName
            case 2:
                cell.imageView?.image = makeCategoryBadge(icon: .play, color: UIColor(red: 1.0, green: 0.58, blue: 0.0, alpha: 1.0))
                cell.textLabel?.text = L10n.t("Playback & Queue", "Reproducción y cola")
                cell.detailTextLabel?.text = LibraryStore.shared.autoplayEnabled ? L10n.t("Autoplay On", "Infinita") : nil
            default:
                cell.imageView?.image = makeCategoryBadge(icon: .musicNote, color: UIColor(red: 0.0, green: 0.48, blue: 1.0, alpha: 1.0))
                cell.textLabel?.text = L10n.t("Audio Quality & Addons", "Audio y Addons")
                cell.detailTextLabel?.text = shortQuality(LibraryStore.shared.audioQuality)
            }
            return cell
        }

        if indexPath.section == 2 {
            let cell = UITableViewCell(style: .value1, reuseIdentifier: "GeneralCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.accessoryType = .disclosureIndicator
            switch indexPath.row {
            case 0:
                cell.imageView?.image = makeCategoryBadge(icon: .heartFilled, color: UIColor(red: 0.96, green: 0.25, blue: 0.45, alpha: 1.0))
                cell.textLabel?.text = L10n.t("Annual Summary", "Resumen anual")
                cell.detailTextLabel?.text = "Replay"
            case 1:
                cell.imageView?.image = makeCategoryBadge(icon: .download, color: UIColor(red: 0.20, green: 0.72, blue: 0.52, alpha: 1.0))
                cell.textLabel?.text = L10n.t("Backup & Storage", "Copia y almacenamiento")
                cell.detailTextLabel?.text = ImageLoader.shared.diskCacheSizeFormatted()
            case 2:
                cell.imageView?.image = makeCategoryBadge(icon: .search, color: UIColor(red: 0.55, green: 0.55, blue: 0.58, alpha: 1.0))
                cell.textLabel?.text = L10n.t("Language", "Idioma")
                cell.detailTextLabel?.text = LibraryStore.shared.appLanguage.displayName
            default:
                cell.imageView?.image = makeCategoryBadge(icon: .plus, color: UIColor(red: 0.69, green: 0.32, blue: 0.87, alpha: 1.0))
                cell.textLabel?.text = L10n.t("Welcome Setup", "Asistente de bienvenida")
                cell.detailTextLabel?.text = nil
            }
            return cell
        }

        let cell = UITableViewCell(style: .value1, reuseIdentifier: "AboutCell")
        cell.backgroundColor = Theme.surface
        cell.selectionStyle = .none
        cell.textLabel?.textColor = Theme.textPrimary
        cell.detailTextLabel?.textColor = Theme.textSecondary
        if indexPath.row == 0 {
            cell.textLabel?.text = "BitChord Legacy"
            cell.detailTextLabel?.text = "v2.9.1 (iOS 12+)"
        } else {
            cell.textLabel?.text = L10n.t("System Version", "Versión del sistema")
            cell.detailTextLabel?.text = "iOS \(UIDevice.current.systemVersion)"
        }
        return cell
    }

    private func shortQuality(_ pref: AudioQualityPreference) -> String {
        switch pref {
        case .max: return L10n.t("Max", "Máxima")
        case .high: return L10n.t("High", "Alta")
        case .normal: return "Normal"
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)

        if indexPath.section == 0 {
            if !AuthStore.shared.isSignedIn || indexPath.row == 0 {
                let loginVC = YouTubeLoginViewController()
                let nav = UINavigationController(rootViewController: loginVC)
                nav.modalPresentationStyle = .fullScreen
                present(nav, animated: true)
            } else {
                AuthStore.shared.signOut()
            }
        } else if indexPath.section == 1 {
            let vc: UIViewController
            switch indexPath.row {
            case 0: vc = AppearanceSettingsViewController()
            case 1: vc = PlayerSettingsViewController()
            case 2: vc = PlaybackSettingsViewController()
            default: vc = AudioSettingsViewController()
            }
            navigationController?.pushViewController(vc, animated: true)
        } else if indexPath.section == 2 {
            if indexPath.row == 3 {
                let welcome = WelcomeSetupViewController()
                if UIDevice.current.userInterfaceIdiom == .pad {
                    welcome.modalPresentationStyle = .formSheet
                    welcome.preferredContentSize = CGSize(width: 540, height: 640)
                } else if #available(iOS 13.0, *) {
                    welcome.modalPresentationStyle = .pageSheet
                } else {
                    welcome.modalPresentationStyle = .fullScreen
                }
                present(welcome, animated: true)
                return
            }
            let vc: UIViewController
            switch indexPath.row {
            case 0: vc = ReplayStatsViewController()
            case 1: vc = DataStorageSettingsViewController()
            default: vc = LanguageSettingsViewController()
            }
            navigationController?.pushViewController(vc, animated: true)
        }
    }
}

// MARK: - 1. Appearance & App Icon

final class AppearanceSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.t("Appearance & App Icon", "Apariencia e icono")
        if #available(iOS 11.0, *) {
            navigationItem.largeTitleDisplayMode = .never
        }
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: .themeDidChange, object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        tableView.reloadData()
    }

    @objc private func applyTheme() {
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int { return 3 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return L10n.t("Theme", "Tema")
        case 1: return L10n.t("App Icon", "Icono de la app")
        default: return L10n.t("Visual Effects", "Efectos visuales")
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return AppAppearanceMode.allCases.count
        case 1: return 2
        default: return 2
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let mode = AppAppearanceMode.allCases[indexPath.row]
            let cell = UITableViewCell(style: .default, reuseIdentifier: "ThemeCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = mode.displayName
            cell.textLabel?.textColor = Theme.textPrimary
            cell.tintColor = Theme.accent
            cell.accessoryType = (LibraryStore.shared.appearanceMode == mode) ? .checkmark : .none
            return cell
        }
        if indexPath.section == 1 {
            if indexPath.row == 0 {
                let cell = UITableViewCell(style: .value1, reuseIdentifier: "AppIconRow")
                cell.backgroundColor = Theme.surface
                cell.textLabel?.text = L10n.t("App Icon", "Icono de la app")
                cell.textLabel?.textColor = Theme.textPrimary
                let isClassicLight = AppIconPickerViewController.currentIconName == "ClassicLight"
                cell.detailTextLabel?.text = isClassicLight
                    ? L10n.t("Classic Light", "Claro clásico")
                    : L10n.t("BitChord Red", "BitChord Rojo")
                cell.detailTextLabel?.textColor = Theme.textSecondary
                cell.accessoryType = .disclosureIndicator
                return cell
            } else {
                let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "ClassicIconsToggle")
                cell.backgroundColor = Theme.surface
                cell.selectionStyle = .none
                cell.textLabel?.text = L10n.t("Classic iOS 12 Icons", "Iconos clásicos de iOS 12")
                cell.textLabel?.textColor = Theme.textPrimary
                cell.detailTextLabel?.text = L10n.t("Use original Apple Music iOS 12 icons on all iOS versions", "Usa los iconos originales de Apple Music de iOS 12 en cualquier iOS")
                cell.detailTextLabel?.textColor = Theme.textSecondary
                cell.detailTextLabel?.numberOfLines = 2
                let toggle = UISwitch()
                toggle.onTintColor = Theme.accent
                toggle.isOn = LibraryStore.shared.classicIOS12Icons
                toggle.addTarget(self, action: #selector(handleToggleClassicIcons(_:)), for: .valueChanged)
                cell.accessoryView = toggle
                return cell
            }
        }

        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "VisualToggleCell")
        cell.backgroundColor = Theme.surface
        cell.selectionStyle = .none
        cell.textLabel?.textColor = Theme.textPrimary
        cell.detailTextLabel?.textColor = Theme.textSecondary
        cell.detailTextLabel?.numberOfLines = 2
        let toggle = UISwitch()
        toggle.onTintColor = Theme.accent
        if indexPath.row == 0 {
            cell.textLabel?.text = L10n.t("Apple Music Animated Covers", "Portadas animadas de Apple Music")
            cell.detailTextLabel?.text = L10n.t("Play motion album artwork in Now Playing", "Reproduce el vídeo en bucle en el reproductor")
            toggle.isOn = LibraryStore.shared.animatedCoversEnabled
            toggle.addTarget(self, action: #selector(handleToggleAnimatedCovers(_:)), for: .valueChanged)
        } else {
            cell.textLabel?.text = L10n.t("Reduce Animations", "Reducir animaciones")
            cell.detailTextLabel?.text = L10n.t("Static backdrop in player for older devices", "Detiene las animaciones del fondo del reproductor")
            toggle.isOn = LibraryStore.shared.reduceAnimations
            toggle.addTarget(self, action: #selector(handleToggleReduceAnimations(_:)), for: .valueChanged)
        }
        cell.accessoryView = toggle
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            LibraryStore.shared.appearanceMode = AppAppearanceMode.allCases[indexPath.row]
        } else if indexPath.section == 1 && indexPath.row == 0 {
            navigationController?.pushViewController(AppIconPickerViewController(), animated: true)
        }
    }

    @objc private func handleToggleClassicIcons(_ sender: UISwitch) {
        LibraryStore.shared.classicIOS12Icons = sender.isOn
    }

    @objc private func handleToggleAnimatedCovers(_ sender: UISwitch) {
        LibraryStore.shared.animatedCoversEnabled = sender.isOn
    }

    @objc private func handleToggleReduceAnimations(_ sender: UISwitch) {
        LibraryStore.shared.reduceAnimations = sender.isOn
    }
}

// MARK: - 2. Player & Lyrics

final class PlayerSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.t("Player & Lyrics", "Reproductor y letras")
        if #available(iOS 11.0, *) {
            navigationItem.largeTitleDisplayMode = .never
        }
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    func numberOfSections(in tableView: UITableView) -> Int { return 3 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return UIDevice.current.userInterfaceIdiom == .pad
            ? L10n.t("iPad Layout & Player Style", "Diseño de iPad y reproductor")
            : L10n.t("Player Style", "Estilo del reproductor")
        case 1: return L10n.t("Now Playing", "Reproductor")
        default: return L10n.t("Lyrics", "Letras")
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return PlayerStyleMode.allCases.count
        case 1: return 2
        default: return 2
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let style = PlayerStyleMode.allCases[indexPath.row]
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "PlayerStyleCell")
            cell.backgroundColor = Theme.surface
            cell.tintColor = Theme.accent
            cell.textLabel?.text = style.displayName
            cell.textLabel?.textColor = Theme.textPrimary
            if UIDevice.current.userInterfaceIdiom == .pad {
                switch style {
                case .modern:
                    cell.detailTextLabel?.text = L10n.t("Sidebar layout + full-screen split player", "Barra lateral moderna + reproductor a pantalla completa")
                case .ios13:
                    cell.detailTextLabel?.text = L10n.t("Bottom tab bar + right-side expanding iOS 13 player with Lyrics", "Barra inferior + reproductor iOS 13 con Letras en el lado derecho")
                case .ios12:
                    cell.detailTextLabel?.text = L10n.t("Bottom tab bar + right-side expanding classic iOS 12 player", "Barra inferior + reproductor clásico iOS 12 en el lado derecho")
                }
            } else {
                cell.detailTextLabel?.text = style.subtitle
            }
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.detailTextLabel?.numberOfLines = 2
            cell.accessoryType = (LibraryStore.shared.playerStyle == style) ? .checkmark : .none
            return cell
        }

        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "PlayerOptCell")
        cell.backgroundColor = Theme.surface
        cell.selectionStyle = .none
        cell.textLabel?.textColor = Theme.textPrimary
        cell.detailTextLabel?.textColor = Theme.textSecondary
        cell.detailTextLabel?.numberOfLines = 2
        let toggle = UISwitch()
        toggle.onTintColor = Theme.accent

        if indexPath.section == 1 {
            if indexPath.row == 0 {
                cell.textLabel?.text = L10n.t("Show Technical Details", "Mostrar datos técnicos")
                cell.detailTextLabel?.text = L10n.t("Codec & bitrate badge in the player", "Códec y tasa de bits en el reproductor")
                toggle.isOn = LibraryStore.shared.showTechnicalSpecs
                toggle.addTarget(self, action: #selector(handleToggleTechSpecs(_:)), for: .valueChanged)
            } else {
                cell.textLabel?.text = L10n.t("Hide Volume Bar", "Ocultar barra de volumen")
                cell.detailTextLabel?.text = L10n.t("Remove the volume slider from Now Playing", "Quita el control de volumen del reproductor principal")
                toggle.isOn = LibraryStore.shared.hideVolumeBar
                toggle.addTarget(self, action: #selector(handleToggleHideVolume(_:)), for: .valueChanged)
            }
        } else {
            if indexPath.row == 0 {
                cell.textLabel?.text = L10n.t("Dim Inactive Lyrics", "Desenfocar letras no activas")
                cell.detailTextLabel?.text = L10n.t("Keep focus on the current lyric line", "Mantiene el foco en la línea actual")
                toggle.isOn = LibraryStore.shared.dimInactiveLyrics
                toggle.addTarget(self, action: #selector(handleToggleDimLyrics(_:)), for: .valueChanged)
            } else {
                cell.textLabel?.text = L10n.t("Word-by-Word Lyrics Sweep", "Letras sincronizadas letra por letra")
                cell.detailTextLabel?.text = L10n.t("Smooth left-to-right karaoke highlight on active line", "Ilumina suavemente de izquierda a derecha al cantar")
                toggle.isOn = LibraryStore.shared.wordByWordLyricsEnabled
                toggle.addTarget(self, action: #selector(handleToggleWordByWord(_:)), for: .valueChanged)
            }
        }
        cell.accessoryView = toggle
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            LibraryStore.shared.playerStyle = PlayerStyleMode.allCases[indexPath.row]
            tableView.reloadSections(IndexSet(integer: 0), with: .none)
        }
    }

    @objc private func handleToggleTechSpecs(_ sender: UISwitch) { LibraryStore.shared.showTechnicalSpecs = sender.isOn }
    @objc private func handleToggleHideVolume(_ sender: UISwitch) { LibraryStore.shared.hideVolumeBar = sender.isOn }
    @objc private func handleToggleDimLyrics(_ sender: UISwitch) { LibraryStore.shared.dimInactiveLyrics = sender.isOn }
    @objc private func handleToggleWordByWord(_ sender: UISwitch) { LibraryStore.shared.wordByWordLyricsEnabled = sender.isOn }
}

// MARK: - 3. Playback & Queue

final class PlaybackSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.t("Playback & Queue", "Reproducción y cola")
        if #available(iOS 11.0, *) {
            navigationItem.largeTitleDisplayMode = .never
        }
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { return 5 }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "PlaybackToggleCell")
        cell.backgroundColor = Theme.surface
        cell.selectionStyle = .none
        cell.textLabel?.textColor = Theme.textPrimary
        cell.detailTextLabel?.textColor = Theme.textSecondary
        cell.detailTextLabel?.numberOfLines = 2
        let toggle = UISwitch()
        toggle.onTintColor = Theme.accent
        switch indexPath.row {
        case 0:
            cell.textLabel?.text = L10n.t("Prefer music-only version", "Preferir versión solo audio")
            cell.detailTextLabel?.text = L10n.t(
                "Automatically play the official studio audio instead of music videos",
                "Reproduce automáticamente la versión de estudio en lugar del videoclip"
            )
            toggle.isOn = LibraryStore.shared.preferMusicOnlyVersion
            toggle.addTarget(self, action: #selector(handleToggleMusicOnly(_:)), for: .valueChanged)
        case 1:
            cell.textLabel?.text = L10n.t("Infinite Autoplay", "Reproducción infinita")
            cell.detailTextLabel?.text = L10n.t("Automatically queue similar songs when the queue ends", "Busca canciones similares automáticamente al terminar")
            toggle.isOn = LibraryStore.shared.autoplayEnabled
            toggle.addTarget(self, action: #selector(handleToggleAutoplay(_:)), for: .valueChanged)
        case 2:
            cell.textLabel?.text = L10n.t("Don't Repeat Songs in Session", "No repetir canciones en esta sesión")
            cell.detailTextLabel?.text = L10n.t("Autoplay won't suggest songs already played this session", "La reproducción automática evitará canciones ya escuchadas")
            toggle.isOn = LibraryStore.shared.noRepeatInSession
            toggle.addTarget(self, action: #selector(handleToggleNoRepeat(_:)), for: .valueChanged)
        case 3:
            cell.textLabel?.text = L10n.t("Play Next on Swipe", "Reproducir siguiente al deslizar")
            cell.detailTextLabel?.text = L10n.t("When off, swiping adds the song to the end of the queue", "Si está desactivado, deslizar añade al final de la cola")
            toggle.isOn = LibraryStore.shared.swipeToPlayNext
            toggle.addTarget(self, action: #selector(handleToggleSwipePlayNext(_:)), for: .valueChanged)
        default:
            cell.textLabel?.text = L10n.t("Show Queue History", "Mostrar historial de la cola")
            cell.detailTextLabel?.text = L10n.t("Show previously played songs above Now Playing in queue", "Muestra canciones anteriores encima de la actual en la cola")
            toggle.isOn = LibraryStore.shared.showQueueHistory
            toggle.addTarget(self, action: #selector(handleToggleQueueHistory(_:)), for: .valueChanged)
        }
        cell.accessoryView = toggle
        return cell
    }

    @objc private func handleToggleMusicOnly(_ sender: UISwitch) { LibraryStore.shared.preferMusicOnlyVersion = sender.isOn }
    @objc private func handleToggleAutoplay(_ sender: UISwitch) { LibraryStore.shared.autoplayEnabled = sender.isOn }
    @objc private func handleToggleNoRepeat(_ sender: UISwitch) { LibraryStore.shared.noRepeatInSession = sender.isOn }
    @objc private func handleToggleSwipePlayNext(_ sender: UISwitch) { LibraryStore.shared.swipeToPlayNext = sender.isOn }
    @objc private func handleToggleQueueHistory(_ sender: UISwitch) { LibraryStore.shared.showQueueHistory = sender.isOn }
}

// MARK: - 4. Audio Quality & Addons

final class AudioSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.t("Audio Quality & Addons", "Audio y Addons")
        if #available(iOS 11.0, *) {
            navigationItem.largeTitleDisplayMode = .never
        }
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .libraryDidChange, object: nil)
    }

    @objc private func reload() { tableView.reloadData() }

    func numberOfSections(in tableView: UITableView) -> Int { return 2 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0
            ? L10n.t("Audio Quality", "Calidad de Audio")
            : L10n.t("Addons & Lossless Servers", "Addons y Servidores Lossless")
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 1 {
            return L10n.t(
                "JioSaavn upgrades matching tracks to 320 kbps AAC. If a song doesn't match, tap the quality badge in Now Playing to load the original YouTube audio.",
                "JioSaavn mejora las canciones compatibles a 320 kbps AAC. Si una canción no coincide, toca la insignia de calidad en el reproductor para cargar el audio original de YouTube."
            )
        }
        return nil
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return AudioQualityPreference.allCases.count }
        return 1 + LibraryStore.shared.externalSources.count + 1
    }

    private func localizedQuality(_ pref: AudioQualityPreference) -> String {
        switch pref {
        case .max: return L10n.t("Maximum (Lossless / 320k AAC)", "Máxima (Lossless / 320k AAC)")
        case .high: return L10n.t("High (AAC)", "Alta (AAC)")
        case .normal: return L10n.t("Normal (Data Saver)", "Normal (Ahorro de datos)")
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let pref = AudioQualityPreference.allCases[indexPath.row]
            let cell = UITableViewCell(style: .default, reuseIdentifier: "QualityCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = localizedQuality(pref)
            cell.textLabel?.textColor = Theme.textPrimary
            cell.tintColor = Theme.accent
            cell.accessoryType = (LibraryStore.shared.audioQuality == pref) ? .checkmark : .none
            return cell
        }

        if indexPath.row == 0 {
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "JioSaavnCell")
            cell.backgroundColor = Theme.surface
            cell.selectionStyle = .none
            cell.textLabel?.text = "JioSaavn (320 kbps AAC)"
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.text = L10n.t("Built-in High-Quality Addon", "Addon integrado de alta calidad")
            cell.detailTextLabel?.textColor = Theme.losslessBadge
            let toggle = UISwitch()
            toggle.isOn = LibraryStore.shared.jioSaavnEnabled
            toggle.onTintColor = Theme.accent
            toggle.addTarget(self, action: #selector(handleToggleJioSaavn(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            return cell
        }

        let sources = LibraryStore.shared.externalSources
        let srcIdx = indexPath.row - 1
        if srcIdx == sources.count {
            let cell = UITableViewCell(style: .default, reuseIdentifier: "AddSourceCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = L10n.t("+ Add Server / Addon", "+ Añadir Servidor / Addon")
            cell.textLabel?.textColor = Theme.accent
            cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
            return cell
        }

        let src = sources[srcIdx]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "SourceCell")
        cell.backgroundColor = Theme.surface
        cell.textLabel?.text = src.name
        cell.textLabel?.textColor = Theme.textPrimary
        cell.detailTextLabel?.text = "\(src.type.rawValue) • \(src.baseURL)"
        cell.detailTextLabel?.textColor = Theme.textSecondary

        let toggle = UISwitch()
        toggle.isOn = src.isEnabled
        toggle.onTintColor = Theme.accent
        toggle.tag = srcIdx
        toggle.addTarget(self, action: #selector(handleToggleSource(_:)), for: .valueChanged)
        cell.accessoryView = toggle
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            LibraryStore.shared.audioQuality = AudioQualityPreference.allCases[indexPath.row]
            tableView.reloadSections(IndexSet(integer: 0), with: .none)
        } else if indexPath.row > 0 {
            let sources = LibraryStore.shared.externalSources
            let srcIdx = indexPath.row - 1
            if srcIdx == sources.count {
                presentSourceEditor(existing: nil)
            } else {
                presentSourceEditor(existing: sources[srcIdx])
            }
        }
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == 1 && indexPath.row > 0 && (indexPath.row - 1) < LibraryStore.shared.externalSources.count
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete && indexPath.section == 1 && indexPath.row > 0 {
            let src = LibraryStore.shared.externalSources[indexPath.row - 1]
            LibraryStore.shared.deleteExternalSource(id: src.id)
        }
    }

    @objc private func handleToggleJioSaavn(_ sender: UISwitch) {
        LibraryStore.shared.jioSaavnEnabled = sender.isOn
    }

    @objc private func handleToggleSource(_ sender: UISwitch) {
        let sources = LibraryStore.shared.externalSources
        guard sender.tag < sources.count else { return }
        LibraryStore.shared.toggleExternalSource(id: sources[sender.tag].id, enabled: sender.isOn)
    }

    private func presentSourceEditor(existing: ExternalSourceConfig?) {
        let sheet = UIAlertController(
            title: existing == nil ? L10n.t("Server Type", "Tipo de servidor") : L10n.t("Edit \(existing!.name)", "Editar \(existing!.name)"),
            message: L10n.t("Choose the server protocol", "Elige el protocolo del servidor"),
            preferredStyle: .actionSheet
        )
        for kind in ExternalServerType.allCases {
            sheet.addAction(UIAlertAction(title: kind.rawValue, style: .default) { [weak self] _ in
                self?.presentSourceForm(type: kind, existing: existing)
            })
        }
        if let existing = existing {
            sheet.addAction(UIAlertAction(title: L10n.t("Test Current Connection", "Probar conexión actual"), style: .default) { [weak self] _ in
                ExternalSourceService.shared.testConnection(source: existing) { ok, msg in
                    let alert = UIAlertController(title: ok ? L10n.t("Connection OK", "Conexión correcta") : "Error", message: msg, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self?.present(alert, animated: true)
                }
            })
        }
        sheet.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))
        if let pop = sheet.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        }
        present(sheet, animated: true)
    }

    private func presentSourceForm(type: ExternalServerType, existing: ExternalSourceConfig?) {
        let alert = UIAlertController(
            title: type.rawValue,
            message: type == .subsonic
                ? L10n.t("Enter your Navidrome/Subsonic server URL and credentials.", "Introduce la URL y credenciales de tu servidor Navidrome/Subsonic.")
                : L10n.t("Enter the server base URL or manifest.json URL.", "Introduce la URL base o URL de manifest.json del servidor."),
            preferredStyle: .alert
        )
        alert.addTextField {
            $0.placeholder = L10n.t("Name (e.g. My Lossless Addon)", "Nombre (ej. Mi Addon Lossless)")
            $0.text = existing?.name
        }
        alert.addTextField {
            $0.placeholder = "https://server.example/manifest.json"
            $0.keyboardType = .URL
            $0.autocapitalizationType = .none
            $0.text = existing?.baseURL
        }
        if type == .subsonic {
            alert.addTextField {
                $0.placeholder = L10n.t("Username", "Usuario")
                $0.autocapitalizationType = .none
                $0.text = existing?.username
            }
            alert.addTextField {
                $0.placeholder = L10n.t("Password", "Contraseña")
                $0.isSecureTextEntry = true
                $0.text = existing?.passwordOrToken
            }
        }

        alert.addAction(UIAlertAction(title: L10n.t("Cancel", "Cancelar"), style: .cancel))
        alert.addAction(UIAlertAction(title: L10n.t("Save & Test", "Guardar y probar"), style: .default) { [weak self] _ in
            let fields = alert.textFields ?? []
            let name = (fields.count > 0 ? fields[0].text : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let url = (fields.count > 1 ? fields[1].text : nil)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let user = fields.count > 2 ? fields[2].text : nil
            let pass = fields.count > 3 ? fields[3].text : nil

            guard !url.isEmpty else { return }
            let cfg = ExternalSourceConfig(
                id: existing?.id ?? UUID().uuidString,
                name: name.isEmpty ? type.rawValue : name,
                type: type,
                baseURL: url,
                username: user,
                passwordOrToken: pass,
                isEnabled: true,
                priority: existing?.priority ?? LibraryStore.shared.externalSources.count
            )
            LibraryStore.shared.upsertExternalSource(cfg)

            ExternalSourceService.shared.testConnection(source: cfg) { ok, msg in
                let result = UIAlertController(
                    title: ok ? L10n.t("Server Connected", "Servidor conectado") : L10n.t("Saved with Warning", "Guardado con aviso"),
                    message: msg,
                    preferredStyle: .alert
                )
                result.addAction(UIAlertAction(title: "OK", style: .default))
                self?.present(result, animated: true)
            }
        })
        present(alert, animated: true)
    }
}

// MARK: - 5. Backup & Storage

final class DataStorageSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate, UIDocumentPickerDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.t("Backup & Storage", "Copia y almacenamiento")
        if #available(iOS 11.0, *) {
            navigationItem.largeTitleDisplayMode = .never
        }
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    func numberOfSections(in tableView: UITableView) -> Int { return 2 }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0
            ? L10n.t("Backup (JSON)", "Copia de seguridad (JSON)")
            : L10n.t("Storage", "Almacenamiento")
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section == 0 ? 2 : 1
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "BackupCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.textColor = Theme.textSecondary
            cell.accessoryType = .disclosureIndicator
            if indexPath.row == 0 {
                cell.textLabel?.text = L10n.t("Export Data (JSON)", "Exportar datos")
                cell.detailTextLabel?.text = L10n.t("Backup settings, playlists & history to JSON", "Ajustes, playlists e historial en un archivo JSON")
            } else {
                cell.textLabel?.text = L10n.t("Import Data (JSON)", "Importar datos")
                cell.detailTextLabel?.text = L10n.t("Restore settings & history from a JSON backup", "Sustituye los ajustes y el historial desde JSON")
            }
            return cell
        }

        let cell = UITableViewCell(style: .value1, reuseIdentifier: "CacheCell")
        cell.backgroundColor = Theme.surface
        cell.textLabel?.text = L10n.t("Clear Artwork Cache", "Borrar caché de imágenes")
        cell.textLabel?.textColor = Theme.accent
        cell.detailTextLabel?.text = ImageLoader.shared.diskCacheSizeFormatted()
        cell.detailTextLabel?.textColor = Theme.textSecondary
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        if indexPath.section == 0 {
            if indexPath.row == 0 {
                exportBackupJSON()
            } else {
                importBackupJSON()
            }
        } else {
            ImageLoader.shared.clearCache()
            tableView.reloadSections(IndexSet(integer: 1), with: .none)
            let alert = UIAlertController(
                title: L10n.t("Cache Cleared", "Caché limpiada"),
                message: L10n.t("Cached artwork images have been removed.", "Se eliminaron las carátulas en caché."),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    private func exportBackupJSON() {
        guard let data = LibraryStore.shared.exportBackupData() else { return }
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("BitChordLegacy-Backup.json")
        do {
            try data.write(to: tempURL, options: .atomic)
            let act = UIActivityViewController(activityItems: [tempURL], applicationActivities: nil)
            if let pop = act.popoverPresentationController {
                pop.sourceView = view
                pop.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            }
            present(act, animated: true)
        } catch {
            let alert = UIAlertController(title: "Error", message: error.localizedDescription, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    private func importBackupJSON() {
        let picker = UIDocumentPickerViewController(documentTypes: [kUTTypeJSON as String, kUTTypePlainText as String], in: .import)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let ok: Bool
        if let data = try? Data(contentsOf: url) {
            ok = LibraryStore.shared.importBackupData(data)
        } else {
            ok = false
        }
        let alert = UIAlertController(
            title: ok ? L10n.t("Data Imported", "Datos importados") : L10n.t("Import Failed", "Error al importar"),
            message: ok
                ? L10n.t("Your settings, playlists and history have been restored.", "Se han restaurado tus ajustes, playlists e historial.")
                : L10n.t("The selected file is not a valid BitChord JSON backup.", "El archivo seleccionado no es una copia JSON válida."),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }
}

// MARK: - 6. Language Picker

final class LanguageSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.t("Language", "Idioma")
        if #available(iOS 11.0, *) {
            navigationItem.largeTitleDisplayMode = .never
        }
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        NotificationCenter.default.addObserver(self, selector: #selector(reload), name: .languageDidChange, object: nil)
    }

    @objc private func reload() {
        navigationItem.title = L10n.t("Language", "Idioma")
        tableView.reloadData()
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return AppLanguage.allCases.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let lang = AppLanguage.allCases[indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: "LangCell")
        cell.backgroundColor = Theme.surface
        cell.textLabel?.text = lang.displayName
        cell.textLabel?.textColor = Theme.textPrimary
        cell.tintColor = Theme.accent
        cell.accessoryType = (LibraryStore.shared.appLanguage == lang) ? .checkmark : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        LibraryStore.shared.appLanguage = AppLanguage.allCases[indexPath.row]
        tableView.reloadData()
    }
}

// MARK: - 7. App Icon Picker

final class AppIconPickerViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private static let savedIconKey = "bitchord.selectedAlternateIconName"

    static var currentIconName: String? {
        if let saved = UserDefaults.standard.string(forKey: savedIconKey) {
            return saved.isEmpty ? nil : saved
        }
        return UIApplication.shared.alternateIconName
    }

    private struct IconOption {
        let iconName: String?
        let previewAsset: String
        let titleEN: String
        let titleES: String
        let subtitleEN: String
        let subtitleES: String
    }

    private let options: [IconOption] = [
        IconOption(
            iconName: nil,
            previewAsset: "IconPreviewDefault",
            titleEN: "BitChord Red",
            titleES: "BitChord Rojo",
            subtitleEN: "Default red icon",
            subtitleES: "Icono rojo predeterminado"
        ),
        IconOption(
            iconName: "ClassicLight",
            previewAsset: "IconPreviewClassicLight",
            titleEN: "Classic Light",
            titleES: "Claro clásico",
            subtitleEN: "White icon with pastel gradient waves",
            subtitleES: "Icono blanco con ondas de colores"
        )
    ]

    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = L10n.t("App Icon", "Icono de la app")
        if #available(iOS 11.0, *) {
            navigationItem.largeTitleDisplayMode = .never
        }
        view.backgroundColor = Theme.background

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.rowHeight = 76
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 90, right: 0)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return options.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let option = options[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "AppIconOptionCell")
        cell.backgroundColor = Theme.surface
        cell.tintColor = Theme.accent

        let previewView = UIImageView(image: UIImage(named: option.previewAsset))
        previewView.translatesAutoresizingMaskIntoConstraints = false
        previewView.contentMode = .scaleAspectFill
        previewView.layer.cornerRadius = 12.5
        previewView.layer.masksToBounds = true
        previewView.layer.borderWidth = 0.5
        previewView.layer.borderColor = UIColor(white: 0.5, alpha: 0.35).cgColor

        let titleLabel = UILabel()
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = Theme.textPrimary
        titleLabel.text = L10n.t(option.titleEN, option.titleES)

        let subtitleLabel = UILabel()
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        subtitleLabel.textColor = Theme.textSecondary
        subtitleLabel.text = L10n.t(option.subtitleEN, option.subtitleES)

        let textStack = UIStackView(arrangedSubviews: [titleLabel, subtitleLabel])
        textStack.translatesAutoresizingMaskIntoConstraints = false
        textStack.axis = .vertical
        textStack.spacing = 2

        cell.contentView.addSubview(previewView)
        cell.contentView.addSubview(textStack)
        NSLayoutConstraint.activate([
            previewView.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16),
            previewView.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor),
            previewView.widthAnchor.constraint(equalToConstant: 56),
            previewView.heightAnchor.constraint(equalToConstant: 56),

            textStack.leadingAnchor.constraint(equalTo: previewView.trailingAnchor, constant: 14),
            textStack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -12),
            textStack.centerYAnchor.constraint(equalTo: cell.contentView.centerYAnchor)
        ])

        let currentName = Self.currentIconName
        cell.accessoryType = (currentName == option.iconName) ? .checkmark : .none
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let option = options[indexPath.row]
        guard UIApplication.shared.supportsAlternateIcons else {
            let alert = UIAlertController(
                title: L10n.t("Not Supported", "No compatible"),
                message: L10n.t("Alternate app icons are not supported on this device.", "Este dispositivo no admite iconos alternativos."),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
            return
        }

        UIApplication.shared.setAlternateIconName(option.iconName) { [weak self] error in
            DispatchQueue.main.async {
                if let error = error {
                    let alert = UIAlertController(
                        title: L10n.t("Could Not Change Icon", "No se pudo cambiar el icono"),
                        message: error.localizedDescription,
                        preferredStyle: .alert
                    )
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self?.present(alert, animated: true)
                } else {
                    UserDefaults.standard.set(option.iconName ?? "", forKey: Self.savedIconKey)
                }
                self?.tableView.reloadData()
            }
        }
    }
}
