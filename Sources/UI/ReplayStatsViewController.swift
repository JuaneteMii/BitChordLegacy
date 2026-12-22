import UIKit

/// BitChord / Apple Music Replay-style Listening Summary ("Resumen anual") showing
/// total listening time, total plays, Top Songs (tap to play), and Top Artists (iOS 12+ UIKit).
final class ReplayStatsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    private let tableView = UITableView(frame: .zero, style: .grouped)
    private var topTracks: [(track: Track, count: Int)] = []
    private var topArtists: [(artist: String, count: Int)] = []

    override func viewDidLoad() {
        super.viewDidLoad()
        title = L10n.t("Annual Summary", "Resumen anual")
        view.backgroundColor = Theme.background
        navigationItem.largeTitleDisplayMode = .always

        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.backgroundColor = Theme.background
        tableView.separatorColor = Theme.separator
        tableView.dataSource = self
        tableView.delegate = self
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 96, right: 0)

        view.addSubview(tableView)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.topAnchor),
            tableView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        reloadStats()
        NotificationCenter.default.addObserver(self, selector: #selector(reloadStats), name: .libraryDidChange, object: nil)
    }

    @objc private func reloadStats() {
        topTracks = LibraryStore.shared.topPlayedTracks(limit: 25)
        topArtists = LibraryStore.shared.topPlayedArtists(limit: 15)
        tableView.tableHeaderView = makeSummaryHeader()
        tableView.reloadData()
    }

    private func makeSummaryHeader() -> UIView {
        let header = UIView(frame: CGRect(x: 0, y: 0, width: max(view.bounds.width, 320), height: 152))
        header.backgroundColor = Theme.background

        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = Theme.accent
        card.layer.cornerRadius = 16
        card.clipsToBounds = true

        let grad = CAGradientLayer()
        grad.colors = [Theme.accent.cgColor, UIColor(red: 0.72, green: 0.09, blue: 0.25, alpha: 1.0).cgColor]
        grad.startPoint = CGPoint(x: 0, y: 0)
        grad.endPoint = CGPoint(x: 1, y: 1)
        grad.frame = CGRect(x: 0, y: 0, width: max(view.bounds.width, 768), height: 140)
        card.layer.insertSublayer(grad, at: 0)

        let totalMins = Int(LibraryStore.shared.totalListeningSeconds / 60.0)
        let hours = totalMins / 60
        let mins = totalMins % 60
        let timeStr = hours > 0 ? "\(hours)h \(mins)m" : "\(mins) min"

        let titleLbl = UILabel()
        titleLbl.translatesAutoresizingMaskIntoConstraints = false
        titleLbl.text = L10n.t("YOUR LISTENING REPLAY", "TU RESUMEN DE ESCUCHA")
        titleLbl.font = UIFont.systemFont(ofSize: 11, weight: .bold)
        titleLbl.textColor = UIColor(white: 1.0, alpha: 0.8)

        let bigLbl = UILabel()
        bigLbl.translatesAutoresizingMaskIntoConstraints = false
        bigLbl.text = timeStr
        bigLbl.font = UIFont.systemFont(ofSize: 36, weight: .heavy)
        bigLbl.textColor = .white

        let subLbl = UILabel()
        subLbl.translatesAutoresizingMaskIntoConstraints = false
        subLbl.text = L10n.t(
            "\(LibraryStore.shared.totalPlayCount) plays • \(LibraryStore.shared.artistPlayCounts.count) artists",
            "\(LibraryStore.shared.totalPlayCount) reproducciones • \(LibraryStore.shared.artistPlayCounts.count) artistas"
        )
        subLbl.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        subLbl.textColor = UIColor(white: 1.0, alpha: 0.9)

        card.addSubview(titleLbl)
        card.addSubview(bigLbl)
        card.addSubview(subLbl)
        header.addSubview(card)

        NSLayoutConstraint.activate([
            card.topAnchor.constraint(equalTo: header.topAnchor, constant: 12),
            card.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -8),
            card.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            card.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),

            titleLbl.topAnchor.constraint(equalTo: card.topAnchor, constant: 18),
            titleLbl.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),

            bigLbl.topAnchor.constraint(equalTo: titleLbl.bottomAnchor, constant: 4),
            bigLbl.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),

            subLbl.topAnchor.constraint(equalTo: bigLbl.bottomAnchor, constant: 6),
            subLbl.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 18),
            subLbl.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -18)
        ])

        return header
    }

    func numberOfSections(in tableView: UITableView) -> Int {
        return 2
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section == 0
            ? L10n.t("Top Songs", "Canciones más escuchadas")
            : L10n.t("Top Artists", "Artistas más escuchados")
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        if section == 0 { return max(1, topTracks.count) }
        return max(1, topArtists.count)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: "StatCell")
        cell.backgroundColor = Theme.surface
        cell.textLabel?.textColor = Theme.textPrimary
        cell.detailTextLabel?.textColor = Theme.textSecondary

        if indexPath.section == 0 {
            if topTracks.isEmpty {
                cell.textLabel?.text = L10n.t("Play some songs to build your summary", "Escucha canciones para crear tu resumen")
                cell.textLabel?.textColor = Theme.textSecondary
                cell.selectionStyle = .none
                return cell
            }
            let item = topTracks[indexPath.row]
            cell.textLabel?.text = "\(indexPath.row + 1).  \(item.track.title)"
            cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            cell.detailTextLabel?.text = "\(item.track.artist) • \(item.count) \(L10n.t("plays", "reproducciones"))"
            return cell
        } else {
            if topArtists.isEmpty {
                cell.textLabel?.text = L10n.t("No artists yet", "Aún no hay artistas")
                cell.textLabel?.textColor = Theme.textSecondary
                cell.selectionStyle = .none
                return cell
            }
            let item = topArtists[indexPath.row]
            cell.textLabel?.text = "\(indexPath.row + 1).  \(item.artist)"
            cell.textLabel?.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
            cell.detailTextLabel?.text = "\(item.count) \(L10n.t("plays", "reproducciones"))"
            cell.selectionStyle = .none
            return cell
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 0, indexPath.row < topTracks.count else { return }
        let queue = topTracks.map { $0.track }
        AudioPlayerManager.shared.play(track: queue[indexPath.row], queue: queue, startIndex: indexPath.row)
    }
}
