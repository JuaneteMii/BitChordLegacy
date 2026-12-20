import UIKit

final class SettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Settings"
        view.backgroundColor = Theme.background
        navigationController?.navigationBar.prefersLargeTitles = true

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
    }

    @objc private func reload() {
        tableView.reloadData()
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 5
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "YouTube Music Account"
        case 1: return "Audio Quality"
        case 2: return "Lossless Servers & Addons (BitChord-style)"
        case 3: return "Storage"
        default: return "About"
        }
    }

    func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        if section == 0 {
            return "Sign in to sync your personalized Home feed and YouTube Music playlists."
        }
        if section == 2 {
            return "Add a BitChord-compatible Addon (manifest.json), a Subsonic/Navidrome server, or a custom JSON server to stream Lossless/FLAC before falling back to YouTube Music."
        }
        return nil
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0: return AuthStore.shared.isSignedIn ? 2 : 1
        case 1: return AudioQualityPreference.allCases.count
        case 2: return LibraryStore.shared.externalSources.count + 1
        case 3: return 1
        default: return 2
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        if indexPath.section == 0 {
            if !AuthStore.shared.isSignedIn {
                let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "SignInCell")
                cell.backgroundColor = Theme.surface
                cell.textLabel?.text = "Sign in to YouTube Music"
                cell.textLabel?.textColor = Theme.accent
                cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
                cell.detailTextLabel?.text = "Connect your Google account or paste cookie"
                cell.detailTextLabel?.textColor = Theme.textSecondary
                cell.accessoryType = .disclosureIndicator
                return cell
            } else if indexPath.row == 0 {
                let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "AccountCell")
                cell.backgroundColor = Theme.surface
                cell.textLabel?.text = "Signed in to YouTube Music"
                cell.textLabel?.textColor = Theme.textPrimary
                cell.detailTextLabel?.text = "Tap to switch account or refresh session"
                cell.detailTextLabel?.textColor = Theme.losslessBadge
                cell.accessoryType = .disclosureIndicator
                return cell
            } else {
                let cell = UITableViewCell(style: .default, reuseIdentifier: "SignOutCell")
                cell.backgroundColor = Theme.surface
                cell.textLabel?.text = "Sign Out"
                cell.textLabel?.textColor = Theme.accent
                return cell
            }
        }

        if indexPath.section == 1 {
            let pref = AudioQualityPreference.allCases[indexPath.row]
            let cell = UITableViewCell(style: .default, reuseIdentifier: "QualityCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = pref.rawValue
            cell.textLabel?.textColor = Theme.textPrimary
            cell.tintColor = Theme.accent
            cell.accessoryType = (LibraryStore.shared.audioQuality == pref) ? .checkmark : .none
            return cell
        }

        if indexPath.section == 2 {
            let sources = LibraryStore.shared.externalSources
            if indexPath.row == sources.count {
                let cell = UITableViewCell(style: .default, reuseIdentifier: "AddSourceCell")
                cell.backgroundColor = Theme.surface
                cell.textLabel?.text = "+ Add Server / Addon"
                cell.textLabel?.textColor = Theme.accent
                cell.textLabel?.font = UIFont.systemFont(ofSize: 16, weight: .semibold)
                return cell
            }
            let src = sources[indexPath.row]
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "SourceCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = src.name
            cell.textLabel?.textColor = Theme.textPrimary
            cell.detailTextLabel?.text = "\(src.type.rawValue) • \(src.baseURL)"
            cell.detailTextLabel?.textColor = Theme.textSecondary

            let toggle = UISwitch()
            toggle.isOn = src.isEnabled
            toggle.onTintColor = Theme.accent
            toggle.tag = indexPath.row
            toggle.addTarget(self, action: #selector(handleToggleSource(_:)), for: .valueChanged)
            cell.accessoryView = toggle
            return cell
        }

        if indexPath.section == 3 {
            let cell = UITableViewCell(style: .default, reuseIdentifier: "CacheCell")
            cell.backgroundColor = Theme.surface
            cell.textLabel?.text = "Clear Artwork Cache"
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
            cell.detailTextLabel?.text = "v1.3.0 (iOS 12+)"
        } else {
            cell.textLabel?.text = "System Version"
            cell.detailTextLabel?.text = "iOS \(UIDevice.current.systemVersion)"
        }
        return cell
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
            LibraryStore.shared.audioQuality = AudioQualityPreference.allCases[indexPath.row]
            tableView.reloadSections(IndexSet(integer: 1), with: .none)
        } else if indexPath.section == 2 {
            let sources = LibraryStore.shared.externalSources
            if indexPath.row == sources.count {
                presentSourceEditor(existing: nil)
            } else {
                presentSourceEditor(existing: sources[indexPath.row])
            }
        } else if indexPath.section == 3 {
            ImageLoader.shared.clearCache()
            let alert = UIAlertController(title: "Cache Cleared", message: "Cached artwork images have been removed.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "OK", style: .default))
            present(alert, animated: true)
        }
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        return indexPath.section == 2 && indexPath.row < LibraryStore.shared.externalSources.count
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        if editingStyle == .delete && indexPath.section == 2 {
            let src = LibraryStore.shared.externalSources[indexPath.row]
            LibraryStore.shared.deleteExternalSource(id: src.id)
        }
    }

    @objc private func handleToggleSource(_ sender: UISwitch) {
        let sources = LibraryStore.shared.externalSources
        guard sender.tag < sources.count else { return }
        LibraryStore.shared.toggleExternalSource(id: sources[sender.tag].id, enabled: sender.isOn)
    }

    private func presentSourceEditor(existing: ExternalSourceConfig?) {
        let sheet = UIAlertController(
            title: existing == nil ? "Server Type" : "Edit \(existing!.name)",
            message: "Choose the server protocol",
            preferredStyle: .actionSheet
        )
        for kind in ExternalServerType.allCases {
            sheet.addAction(UIAlertAction(title: kind.rawValue, style: .default) { [weak self] _ in
                self?.presentSourceForm(type: kind, existing: existing)
            })
        }
        if let existing = existing {
            sheet.addAction(UIAlertAction(title: "Test Current Connection", style: .default) { [weak self] _ in
                ExternalSourceService.shared.testConnection(source: existing) { ok, msg in
                    let alert = UIAlertController(title: ok ? "Connection OK" : "Error", message: msg, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self?.present(alert, animated: true)
                }
            })
        }
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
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
                ? "Enter your Navidrome/Subsonic server URL and credentials."
                : "Enter the server base URL or manifest.json URL.",
            preferredStyle: .alert
        )
        alert.addTextField {
            $0.placeholder = "Name (e.g. My Lossless Addon)"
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
                $0.placeholder = "Username"
                $0.autocapitalizationType = .none
                $0.text = existing?.username
            }
            alert.addTextField {
                $0.placeholder = "Password"
                $0.isSecureTextEntry = true
                $0.text = existing?.passwordOrToken
            }
        }

        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Save & Test", style: .default) { [weak self] _ in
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
                let result = UIAlertController(title: ok ? "Server Connected" : "Saved with Warning", message: msg, preferredStyle: .alert)
                result.addAction(UIAlertAction(title: "OK", style: .default))
                self?.present(result, animated: true)
            }
        })
        present(alert, animated: true)
    }
}
