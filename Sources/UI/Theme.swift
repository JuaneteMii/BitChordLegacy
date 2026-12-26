import UIKit

enum Theme {
    static var isLight: Bool {
        switch LibraryStore.shared.appearanceMode {
        case .light: return true
        case .dark: return false
        case .system:
            if #available(iOS 13.0, *) {
                return UIScreen.main.traitCollection.userInterfaceStyle == .light
            }
            return false
        }
    }

    static var background: UIColor {
        return isLight ? UIColor.white : UIColor(red: 0.04, green: 0.04, blue: 0.05, alpha: 1.0)
    }
    static var surface: UIColor {
        return isLight ? UIColor(red: 0.95, green: 0.95, blue: 0.97, alpha: 1.0) : UIColor(red: 0.09, green: 0.09, blue: 0.11, alpha: 1.0)
    }
    static var elevated: UIColor {
        return isLight ? UIColor(red: 0.90, green: 0.90, blue: 0.93, alpha: 1.0) : UIColor(red: 0.14, green: 0.14, blue: 0.17, alpha: 1.0)
    }
    static var separator: UIColor {
        return isLight ? UIColor(white: 0.0, alpha: 0.10) : UIColor(white: 1.0, alpha: 0.10)
    }
    static let accent = UIColor(red: 0.98, green: 0.14, blue: 0.24, alpha: 1.0)             // BitChord / Apple Music Red #FA243C
    static let losslessBadge = UIColor(red: 0.95, green: 0.72, blue: 0.22, alpha: 1.0)      // Gold Hi-Res/Lossless
    static var textPrimary: UIColor {
        return isLight ? UIColor.black : UIColor.white
    }
    static var textSecondary: UIColor {
        return isLight ? UIColor(white: 0.36, alpha: 1.0) : UIColor(white: 0.68, alpha: 1.0)
    }
    static var textTertiary: UIColor {
        return isLight ? UIColor(white: 0.56, alpha: 1.0) : UIColor(white: 0.45, alpha: 1.0)
    }

    static func applyGlobalAppearance() {
        let light = isLight
        let navAppearance = UINavigationBar.appearance()
        navAppearance.barStyle = light ? .default : .black
        navAppearance.isTranslucent = true
        navAppearance.barTintColor = background
        navAppearance.tintColor = accent
        navAppearance.titleTextAttributes = [.foregroundColor: textPrimary]
        navAppearance.largeTitleTextAttributes = [.foregroundColor: textPrimary]

        let tabAppearance = UITabBar.appearance()
        tabAppearance.barStyle = light ? .default : .black
        tabAppearance.isTranslucent = false
        tabAppearance.barTintColor = light ? .white : UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1.0)
        tabAppearance.tintColor = accent
        tabAppearance.unselectedItemTintColor = light ? UIColor(white: 0.58, alpha: 1.0) : UIColor(white: 0.55, alpha: 1.0)

        if #available(iOS 13.0, *) {
            let navBarApp = UINavigationBarAppearance()
            navBarApp.configureWithOpaqueBackground()
            navBarApp.backgroundColor = background
            navBarApp.shadowColor = .clear
            navBarApp.titleTextAttributes = [.foregroundColor: textPrimary]
            navBarApp.largeTitleTextAttributes = [.foregroundColor: textPrimary]
            navAppearance.standardAppearance = navBarApp
            navAppearance.scrollEdgeAppearance = navBarApp

            let tabBarApp = UITabBarAppearance()
            tabBarApp.configureWithOpaqueBackground()
            tabBarApp.backgroundColor = light ? .white : UIColor(red: 0.07, green: 0.07, blue: 0.08, alpha: 1.0)
            tabBarApp.shadowColor = separator
            tabAppearance.standardAppearance = tabBarApp
            if #available(iOS 15.0, *) {
                tabAppearance.scrollEdgeAppearance = tabBarApp
            }

            let style: UIUserInterfaceStyle
            switch LibraryStore.shared.appearanceMode {
            case .dark: style = .dark
            case .light: style = .light
            case .system: style = .unspecified
            }
            for win in UIApplication.shared.windows {
                win.backgroundColor = .black
                win.overrideUserInterfaceStyle = style
            }
        }
    }
}

/// Crisp CoreGraphics vector icons that render identically from iOS 12 to iOS 18+ without requiring SF Symbols.
enum IconFactory {
    static var artworkPlaceholder: UIImage? {
        return UIImage(named: "ArtworkPlaceholder")
    }

    enum Name {
        case home, search, library, settings
        case play, pause, next, previous
        case shuffle, repeatMode, heart, heartFilled
        case queue, lyrics, more, download, checkmark
        case chevronDown, chevronRight, plus, musicNote, trash, airplay, profile
    }

    enum StyleOverride {
        case automatic
        case modern
        case classicIOS12
    }

    static func image(_ name: Name, size: CGFloat = 22, color: UIColor = .white, style: StyleOverride = .automatic) -> UIImage {
        // Optional authentic Apple Music iOS 12 icon pack (works across iOS 12–18+)
        let useClassic: Bool
        switch style {
        case .classicIOS12: useClassic = true
        case .modern: useClassic = false
        case .automatic: useClassic = LibraryStore.shared.classicIOS12Icons
        }
        if useClassic {
            let classicAsset: String?
            switch name {
            case .library: classicAsset = "classic_library"
            case .heartFilled: classicAsset = "classic_heartFilled"
            case .musicNote: classicAsset = "classic_musicNote"
            case .search: classicAsset = "classic_search"
            case .profile: classicAsset = "classic_profile"
            case .play: classicAsset = "classic_play"
            case .pause: classicAsset = "classic_pause"
            case .next: classicAsset = "classic_next"
            case .previous: classicAsset = "classic_previous"
            case .airplay: classicAsset = "classic_airplay"
            case .shuffle: classicAsset = "classic_shuffle"
            case .repeatMode: classicAsset = "classic_repeatMode"
            case .lyrics: classicAsset = "classic_lyrics"
            case .queue: classicAsset = "classic_queue"
            case .heart: classicAsset = "classic_heart"
            case .more: classicAsset = "classic_more"
            case .download: classicAsset = "classic_download"
            case .plus: classicAsset = "classic_plus"
            case .checkmark: classicAsset = "classic_checkmark"
            default: classicAsset = nil
            }
            if let assetName = classicAsset, let classic = UIImage(named: assetName) {
                let maxDim = max(classic.size.width, classic.size.height)
                if maxDim > 0 {
                    let scale = size / maxDim
                    let targetSize = CGSize(width: classic.size.width * scale, height: classic.size.height * scale)
                    let resized = UIGraphicsImageRenderer(size: targetSize).image { _ in
                        classic.draw(in: CGRect(origin: .zero, size: targetSize))
                    }
                    return resized.withRenderingMode(.alwaysTemplate)
                }
                return classic.withRenderingMode(.alwaysTemplate)
            }
        }

        if #available(iOS 13.0, *) {
            let symbolName: String
            switch name {
            case .home: symbolName = "house.fill"
            case .search: symbolName = "magnifyingglass"
            case .library: symbolName = "music.note.square.stack.fill"
            case .settings: symbolName = "gear"
            case .play: symbolName = "play.fill"
            case .pause: symbolName = "pause.fill"
            case .next: symbolName = "forward.fill"
            case .previous: symbolName = "backward.fill"
            case .shuffle: symbolName = "shuffle"
            case .repeatMode: symbolName = "repeat"
            case .heart: symbolName = "heart"
            case .heartFilled: symbolName = "heart.fill"
            case .queue: symbolName = "list.bullet"
            case .lyrics: symbolName = "quote.bubble"
            case .more: symbolName = "ellipsis"
            case .download: symbolName = "arrow.down.circle"
            case .checkmark: symbolName = "checkmark.circle.fill"
            case .chevronDown: symbolName = "chevron.compact.down"
            case .chevronRight: symbolName = "chevron.right"
            case .plus: symbolName = "plus"
            case .musicNote: symbolName = "music.note"
            case .trash: symbolName = "trash"
            case .airplay: symbolName = "airplayaudio"
            case .profile: symbolName = "person.crop.circle.fill"
            }
            let config = UIImage.SymbolConfiguration(pointSize: size * 0.88, weight: .semibold)
            if let sym = UIImage(systemName: symbolName, withConfiguration: config) {
                if name == .library {
                    // UITabBar on iOS 13+ ignores SymbolConfiguration.pointSize on raw SF Symbol images,
                    // shrinking music.note.square.stack.fill optically. Rasterizing it into a crisp @3x
                    // template UIImage makes UITabBar & UIButton respect the exact target optical height.
                    let hiResConfig = UIImage.SymbolConfiguration(pointSize: size * 1.35, weight: .semibold)
                    let src = UIImage(systemName: symbolName, withConfiguration: hiResConfig) ?? sym
                    let aspect = src.size.width / max(src.size.height, 1)
                    let targetH = size * 1.22
                    let targetW = targetH * aspect
                    let targetSize = CGSize(width: targetW, height: targetH)
                    let rendered = UIGraphicsImageRenderer(size: targetSize).image { _ in
                        src.draw(in: CGRect(origin: .zero, size: targetSize))
                    }
                    return rendered.withRenderingMode(.alwaysTemplate)
                }
                return sym.withRenderingMode(.alwaysTemplate)
            }
        }

        // On iOS 12, load the bundled real Apple SF Symbol @3x template asset (rendered from Apple's SF Symbols!)
        let bundledName: String
        switch name {
        case .home: bundledName = "sf_home"
        case .search: bundledName = "sf_search"
        case .library: bundledName = "sf_library"
        case .settings: bundledName = "sf_settings"
        case .play: bundledName = "sf_play"
        case .pause: bundledName = "sf_pause"
        case .next: bundledName = "sf_next"
        case .previous: bundledName = "sf_previous"
        case .shuffle: bundledName = "sf_shuffle"
        case .repeatMode: bundledName = "sf_repeatMode"
        case .heart: bundledName = "sf_heart"
        case .heartFilled: bundledName = "sf_heartFilled"
        case .queue: bundledName = "sf_queue"
        case .lyrics: bundledName = "sf_lyrics"
        case .more: bundledName = "sf_more"
        case .download: bundledName = "sf_download"
        case .checkmark: bundledName = "sf_checkmark"
        case .chevronDown: bundledName = "sf_chevronDown"
        case .chevronRight: bundledName = "sf_chevronRight"
        case .plus: bundledName = "sf_plus"
        case .musicNote: bundledName = "sf_musicNote"
        case .trash: bundledName = "sf_trash"
        case .airplay: bundledName = "sf_airplay"
        case .profile: bundledName = "sf_profile"
        }
        if let bundled = UIImage(named: bundledName) {
            let maxDim = max(bundled.size.width, bundled.size.height)
            if maxDim > 0 && abs(maxDim - size) > 2 {
                let scale = size / maxDim
                let targetSize = CGSize(width: bundled.size.width * scale, height: bundled.size.height * scale)
                let resized = UIGraphicsImageRenderer(size: targetSize).image { _ in
                    bundled.draw(in: CGRect(origin: .zero, size: targetSize))
                }
                return resized.withRenderingMode(.alwaysTemplate)
            }
            return bundled.withRenderingMode(.alwaysTemplate)
        }

        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            cg.setStrokeColor(color.cgColor)
            cg.setFillColor(color.cgColor)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)
            let s = size
            let lw = max(1.6, s * 0.085)
            cg.setLineWidth(lw)

            switch name {
            case .home:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.14, y: s * 0.48))
                p.addLine(to: CGPoint(x: s * 0.50, y: s * 0.15))
                p.addLine(to: CGPoint(x: s * 0.86, y: s * 0.48))
                p.move(to: CGPoint(x: s * 0.24, y: s * 0.44))
                p.addLine(to: CGPoint(x: s * 0.24, y: s * 0.85))
                p.addLine(to: CGPoint(x: s * 0.76, y: s * 0.85))
                p.addLine(to: CGPoint(x: s * 0.76, y: s * 0.44))
                p.lineWidth = lw
                p.stroke()

            case .search:
                let r = s * 0.28
                let center = CGPoint(x: s * 0.43, y: s * 0.43)
                let circle = UIBezierPath(arcCenter: center, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                circle.lineWidth = lw
                circle.stroke()
                let handle = UIBezierPath()
                handle.move(to: CGPoint(x: s * 0.64, y: s * 0.64))
                handle.addLine(to: CGPoint(x: s * 0.86, y: s * 0.86))
                handle.lineWidth = lw * 1.15
                handle.stroke()

            case .library:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.20, y: s * 0.22))
                p.addLine(to: CGPoint(x: s * 0.20, y: s * 0.82))
                p.move(to: CGPoint(x: s * 0.44, y: s * 0.22))
                p.addLine(to: CGPoint(x: s * 0.44, y: s * 0.82))
                p.move(to: CGPoint(x: s * 0.64, y: s * 0.26))
                p.addLine(to: CGPoint(x: s * 0.82, y: s * 0.82))
                p.lineWidth = lw * 1.1
                p.stroke()

            case .settings:
                let center = CGPoint(x: s * 0.5, y: s * 0.5)
                let inner = UIBezierPath(arcCenter: center, radius: s * 0.16, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                inner.lineWidth = lw
                inner.stroke()
                let outer = UIBezierPath(arcCenter: center, radius: s * 0.34, startAngle: 0, endAngle: .pi * 2, clockwise: true)
                outer.setLineDash([s * 0.14, s * 0.12], count: 2, phase: 0)
                outer.lineWidth = lw * 1.2
                outer.stroke()

            case .play:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.26, y: s * 0.16))
                p.addLine(to: CGPoint(x: s * 0.84, y: s * 0.50))
                p.addLine(to: CGPoint(x: s * 0.26, y: s * 0.84))
                p.close()
                p.fill()

            case .pause:
                let r1 = UIBezierPath(roundedRect: CGRect(x: s * 0.24, y: s * 0.18, width: s * 0.18, height: s * 0.64), cornerRadius: s * 0.05)
                let r2 = UIBezierPath(roundedRect: CGRect(x: s * 0.58, y: s * 0.18, width: s * 0.18, height: s * 0.64), cornerRadius: s * 0.05)
                r1.fill()
                r2.fill()

            case .next:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.18, y: s * 0.22))
                p.addLine(to: CGPoint(x: s * 0.66, y: s * 0.50))
                p.addLine(to: CGPoint(x: s * 0.18, y: s * 0.78))
                p.close()
                p.fill()
                let bar = UIBezierPath(roundedRect: CGRect(x: s * 0.72, y: s * 0.22, width: s * 0.12, height: s * 0.56), cornerRadius: s * 0.04)
                bar.fill()

            case .previous:
                let bar = UIBezierPath(roundedRect: CGRect(x: s * 0.16, y: s * 0.22, width: s * 0.12, height: s * 0.56), cornerRadius: s * 0.04)
                bar.fill()
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.82, y: s * 0.22))
                p.addLine(to: CGPoint(x: s * 0.34, y: s * 0.50))
                p.addLine(to: CGPoint(x: s * 0.82, y: s * 0.78))
                p.close()
                p.fill()

            case .shuffle:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.16, y: s * 0.30))
                p.addLine(to: CGPoint(x: s * 0.36, y: s * 0.30))
                p.addLine(to: CGPoint(x: s * 0.64, y: s * 0.70))
                p.addLine(to: CGPoint(x: s * 0.84, y: s * 0.70))
                p.move(to: CGPoint(x: s * 0.16, y: s * 0.70))
                p.addLine(to: CGPoint(x: s * 0.36, y: s * 0.70))
                p.addLine(to: CGPoint(x: s * 0.64, y: s * 0.30))
                p.addLine(to: CGPoint(x: s * 0.84, y: s * 0.30))
                p.lineWidth = lw
                p.stroke()

            case .repeatMode:
                let rect = CGRect(x: s * 0.18, y: s * 0.28, width: s * 0.64, height: s * 0.44)
                let p = UIBezierPath(roundedRect: rect, cornerRadius: s * 0.14)
                p.lineWidth = lw
                p.stroke()

            case .heart, .heartFilled:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.50, y: s * 0.82))
                p.addCurve(to: CGPoint(x: s * 0.15, y: s * 0.38),
                           controlPoint1: CGPoint(x: s * 0.20, y: s * 0.64),
                           controlPoint2: CGPoint(x: s * 0.12, y: s * 0.50))
                p.addArc(withCenter: CGPoint(x: s * 0.33, y: s * 0.34), radius: s * 0.18, startAngle: .pi, endAngle: 0, clockwise: true)
                p.addArc(withCenter: CGPoint(x: s * 0.67, y: s * 0.34), radius: s * 0.18, startAngle: .pi, endAngle: 0, clockwise: true)
                p.addCurve(to: CGPoint(x: s * 0.50, y: s * 0.82),
                           controlPoint1: CGPoint(x: s * 0.88, y: s * 0.50),
                           controlPoint2: CGPoint(x: s * 0.80, y: s * 0.64))
                p.close()
                if name == .heartFilled {
                    p.fill()
                } else {
                    p.lineWidth = lw
                    p.stroke()
                }

            case .queue:
                let p = UIBezierPath()
                for y in [0.28, 0.50, 0.72] as [CGFloat] {
                    p.move(to: CGPoint(x: s * 0.18, y: s * y))
                    p.addLine(to: CGPoint(x: s * 0.82, y: s * y))
                }
                p.lineWidth = lw
                p.stroke()

            case .lyrics:
                let rect = UIBezierPath(roundedRect: CGRect(x: s * 0.18, y: s * 0.20, width: s * 0.64, height: s * 0.54), cornerRadius: s * 0.12)
                rect.lineWidth = lw
                rect.stroke()
                let line = UIBezierPath()
                line.move(to: CGPoint(x: s * 0.32, y: s * 0.40))
                line.addLine(to: CGPoint(x: s * 0.68, y: s * 0.40))
                line.move(to: CGPoint(x: s * 0.32, y: s * 0.56))
                line.addLine(to: CGPoint(x: s * 0.56, y: s * 0.56))
                line.lineWidth = lw * 0.9
                line.stroke()

            case .more:
                let r = s * 0.08
                for x in [0.24, 0.50, 0.76] as [CGFloat] {
                    UIBezierPath(ovalIn: CGRect(x: s * x - r, y: s * 0.5 - r, width: r * 2, height: r * 2)).fill()
                }

            case .download:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.50, y: s * 0.16))
                p.addLine(to: CGPoint(x: s * 0.50, y: s * 0.66))
                p.move(to: CGPoint(x: s * 0.30, y: s * 0.48))
                p.addLine(to: CGPoint(x: s * 0.50, y: s * 0.68))
                p.addLine(to: CGPoint(x: s * 0.70, y: s * 0.48))
                p.move(to: CGPoint(x: s * 0.20, y: s * 0.82))
                p.addLine(to: CGPoint(x: s * 0.80, y: s * 0.82))
                p.lineWidth = lw
                p.stroke()

            case .checkmark:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.20, y: s * 0.52))
                p.addLine(to: CGPoint(x: s * 0.42, y: s * 0.74))
                p.addLine(to: CGPoint(x: s * 0.82, y: s * 0.28))
                p.lineWidth = lw * 1.15
                p.stroke()

            case .chevronDown:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.22, y: s * 0.36))
                p.addLine(to: CGPoint(x: s * 0.50, y: s * 0.64))
                p.addLine(to: CGPoint(x: s * 0.78, y: s * 0.36))
                p.lineWidth = lw * 1.2
                p.stroke()

            case .chevronRight:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.36, y: s * 0.22))
                p.addLine(to: CGPoint(x: s * 0.64, y: s * 0.50))
                p.addLine(to: CGPoint(x: s * 0.36, y: s * 0.78))
                p.lineWidth = lw * 1.1
                p.stroke()

            case .plus:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.50, y: s * 0.20))
                p.addLine(to: CGPoint(x: s * 0.50, y: s * 0.80))
                p.move(to: CGPoint(x: s * 0.20, y: s * 0.50))
                p.addLine(to: CGPoint(x: s * 0.80, y: s * 0.50))
                p.lineWidth = lw * 1.15
                p.stroke()

            case .musicNote:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.40, y: s * 0.72))
                p.addLine(to: CGPoint(x: s * 0.40, y: s * 0.24))
                p.addLine(to: CGPoint(x: s * 0.78, y: s * 0.16))
                p.addLine(to: CGPoint(x: s * 0.78, y: s * 0.64))
                p.lineWidth = lw
                p.stroke()
                UIBezierPath(ovalIn: CGRect(x: s * 0.22, y: s * 0.64, width: s * 0.20, height: s * 0.16)).fill()
                UIBezierPath(ovalIn: CGRect(x: s * 0.60, y: s * 0.56, width: s * 0.20, height: s * 0.16)).fill()

            case .trash:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.20, y: s * 0.28))
                p.addLine(to: CGPoint(x: s * 0.80, y: s * 0.28))
                p.move(to: CGPoint(x: s * 0.38, y: s * 0.20))
                p.addLine(to: CGPoint(x: s * 0.62, y: s * 0.20))
                p.move(to: CGPoint(x: s * 0.28, y: s * 0.28))
                p.addLine(to: CGPoint(x: s * 0.32, y: s * 0.82))
                p.addLine(to: CGPoint(x: s * 0.68, y: s * 0.82))
                p.addLine(to: CGPoint(x: s * 0.72, y: s * 0.28))
                p.lineWidth = lw
                p.stroke()

            case .airplay:
                let p = UIBezierPath()
                p.move(to: CGPoint(x: s * 0.26, y: s * 0.64))
                p.addLine(to: CGPoint(x: s * 0.16, y: s * 0.64))
                p.addLine(to: CGPoint(x: s * 0.16, y: s * 0.24))
                p.addLine(to: CGPoint(x: s * 0.84, y: s * 0.24))
                p.addLine(to: CGPoint(x: s * 0.84, y: s * 0.64))
                p.addLine(to: CGPoint(x: s * 0.74, y: s * 0.64))
                p.lineWidth = lw
                p.stroke()
                let tri = UIBezierPath()
                tri.move(to: CGPoint(x: s * 0.50, y: s * 0.56))
                tri.addLine(to: CGPoint(x: s * 0.68, y: s * 0.82))
                tri.addLine(to: CGPoint(x: s * 0.32, y: s * 0.82))
                tri.close()
                tri.fill()

            case .profile:
                UIBezierPath(ovalIn: CGRect(x: s * 0.12, y: s * 0.12, width: s * 0.76, height: s * 0.76)).stroke()
                UIBezierPath(ovalIn: CGRect(x: s * 0.36, y: s * 0.24, width: s * 0.28, height: s * 0.28)).fill()
                UIBezierPath(ovalIn: CGRect(x: s * 0.24, y: s * 0.56, width: s * 0.52, height: s * 0.28)).fill()
            }
        }
        return img.withRenderingMode(.alwaysTemplate)
    }
}
