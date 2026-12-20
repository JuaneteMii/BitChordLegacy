import UIKit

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

    @objc private func applyTheme() {
        view.backgroundColor = Theme.background
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.reloadData()
    }

    private func applyLocalizedTitle() {
        title = L10n.t("Settings", "Ajustes")
    }

    @objc private func reload() {
        applyLocalizedTitle()
        tableView.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 8
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return L10n.t("YouTube Music Account", "Cuenta de YouTube Music")
        case 1: return L10n.t("Playback & Covers", "Reproducción y Portadas")
        case 2: return L10n.t("Audio Quality", "Calidad de Audio")
        case 3: return L10n.t("Addons & Lossless Servers", "Addons y Servidores Lossless")
        case 4: return L10n.t("Appearance", "Apariencia")
        case 5: return L10n.t("Language", "Idioma")
        case 6: return L10n.t("Storage", "Almacenamiento")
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
        if section == 3 {
            return L10n.t(
                "JioSaavn upgrades matching tracks to 320 kbps AAC. If a song doesn't match, tap the quality badge in Now Playing to load the original YouTube audio.",
                "JioSaavn mejora las canciones compatibles a 320 kbps AAC. Si una canción no coincide, toca la insignia de calidad en el reproductor para cargar el audio original de YouTube."
            )
        }
        return nil
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return AuthStore.shared.isSignedIn ? 2 : 1
        case 1: return 2
        case 2: return AudioQualityPreference.allCases.count
        case 3: return 1 + LibraryStore.shared.externalSources.count + 1
        case 4: return AppAppearanceMode.allCases.count
        case 5: return AppLanguage.allCases.count
        case 6: return 1
        default: return 2
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            if !AuthStore.shared.isSignedIn {
                let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "SignInCell")
                cell.backgroundColor = Theme.surface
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
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "PlaybackToggleCell")
            cell.backgroundColor = Theme.surface
            cell.selectionStyle = .none
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.textColor = Theme.textSecondary
            let toggle = UISwitch()
            toggle.onTintColor = Theme.accent
            if indexPath.row == 0 {
                cell.textLabel?.text = L10n.t("Infinite Autoplay", "Reproducción infinita")
                cell.detailTextLabel?.text = L10n.t("Automatically queue similar songs when the queue ends", "Busca canciones similares automáticamente al terminar")
                toggle.isOn = LibraryStore.shared.autoplayEnabled
                toggle.addTarget(self, action: #selector(handleToggleAutoplay(_:)), for: .valueChanged)
            } else {
                cell.textLabel?.text = L10n.t("Apple Music Animated Covers", "Portadas animadas de Apple Music")
                cell.detailTextLabel?.text = L10n.t("Play motion album artwork in Now Playing", "Mostrar portadas animadas en el reproductor")
                toggle.isOn = LibraryStore.shared.animatedCoversEnabled
                toggle.addTarget(self, action: #selector(handleToggleAnimatedCovers(_:)), for: .valueChanged)
            }
            cell.accessoryView = toggle
            return cell
        }

        if indexPath.section == 2 {
            let pref = AudioQualityPreference.allCases[indexPath.row]
            let cell = UITableViewCell(style: .default, reuseIdentifier: "QualityCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = localizedQuality(pref)
            cell.textLabel?.textColor = Theme.textPrimary
            cell.tintColor = Theme.accent
            cell.accessoryType = (LibraryStore.shared.audioQuality == pref) ? .checkmark : .none
            return cell
        }

        if indexPath.section == 3 {
            // Row 0: Built-in JioSaavn 320 kbps Addon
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

        if indexPath.section == 4 {
            let mode = AppAppearanceMode.allCases[indexPath.row]
            let cell = UITableViewCell(style: .default, reuseIdentifier: "AppearanceCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = mode.displayName
            cell.textLabel?.textColor = Theme.textPrimary
            cell.tintColor = Theme.accent
            cell.accessoryType = (LibraryStore.shared.appearanceMode == mode) ? .checkmark : .none
            return cell
        }

        if indexPath.section == 5 {
            let lang = AppLanguage.allCases[indexPath.row]
            let cell = UITableViewCell(style: .default, reuseIdentifier: "LangCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = lang.displayName
            cell.textLabel?.textColor = Theme.textPrimary
            cell.tintColor = Theme.accent
            cell.accessoryType = (LibraryStore.shared.appLanguage == lang) ? .checkmark : .none
            return cell
        }

        if indexPath.section == 6 {
            let cell = UITableViewCell(style: .default, reuseIdentifier: "CacheCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = L10n.t("Clear Artwork Cache", "Limpiar caché de carátulas")
            cell.textLabel?.textColor = Theme.accent
            return cell
        }

        let cell = UITableViewCell(style: .value1, reuseIdentifier: "AboutCell")
        cell.backgroundColor = Theme.surface
        cell.selectionStyle = .none
        cell.textLabel?.textColor = Theme.textPrimary
        cell.detailTextLabel?.textColor = Theme.textSecondary
        if indexPath.row == 0 {
            cell.textLabel?.text = "BitChord Legacy"
            cell.detailTextLabel?.text = "v2.2.0 (iOS 12+)"
        } else {
            cell.textLabel?.text = L10n.t("System Version", "Versión del sistema")
            cell.detailTextLabel?.text = "iOS \(UIDevice.current.systemVersion)"
        }
        return cell
    }

    private func localizedQuality(_ pref: AudioQualityPreference) -> String {
        switch pref {
        case .max: return L10n.t("Maximum (Lossless / 320k AAC)", "Máxima (Lossless / 320k AAC)")
        case .high: return L10n.t("High (AAC)", "Alta (AAC)")
        case .normal: return L10n.t("Normal (Data Saver)", "Normal (Ahorro de datos)")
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
        } else if indexPath.section == 2 {
            LibraryStore.shared.audioQuality = AudioQualityPreference.allCases[indexPath.row]
            tableView.reloadSections(IndexSet(integer: 2), with: .none)
        } else if indexPath.section == 3 {
            guard indexPath.row > 0 else { return }
            let sources = LibraryStore.shared.externalSources
            let srcIdx = indexPath.row - 1
            if srcIdx == sources.count {
                presentSourceEditor(existing: nil)
            } else {
                presentSourceEditor(existing: sources[srcIdx])
            }
        } else if indexPath.section == 4 {
            LibraryStore.shared.appearanceMode = AppAppearanceMode.allCases[indexPath.row]
        } else if indexPath.section == 5 {
            LibraryStore.shared.appLanguage = AppLanguage.allCases[indexPath.row]
        } else if indexPath.section == 6 {
            ImageLoader.shared.clearCache()
            let alert = UIAlertController(
                title: L10n.t("Cache Cleared", "Caché limpiada"),
                message: L10n.t("Cached artwork images have been removed.", "Se eliminaron las carátulas en caché."),
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == 3 && indexPath.row > 0 && (indexPath.row - 1) < LibraryStore.shared.externalSources.count
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete && indexPath.section == 3 && indexPath.row > 0 {
            let src = LibraryStore.shared.externalSources[indexPath.row - 1]
            LibraryStore.shared.deleteExternalSource(id: src.id)
        }
    }

    @objc private func handleToggleAutoplay(_ sender: UISwitch) {
        LibraryStore.shared.autoplayEnabled = sender.isOn
    }

    @objc private func handleToggleAnimatedCovers(_ sender: UISwitch) {
        LibraryStore.shared.animatedCoversEnabled = sender.isOn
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
