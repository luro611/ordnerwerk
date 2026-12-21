import SwiftUI
import AppKit
import QuickLookThumbnailing

/// Vorschaubilder über das System (Bilder, RAW, Videos, PDF). Nur für sichtbare Kacheln; nicht mehr sichtbare werden abbestellt.
@MainActor
final class BetrachterVorschauen {
    static let shared = BetrachterVorschauen()
    private let speicher = NSCache<NSString, NSImage>()

    private init() { speicher.totalCostLimit = 250 * 1024 * 1024 }

    /// Feste Stufen, damit der Schieberegler nicht bei jedem Schritt neu rechnet.
    static let stufen: [CGFloat] = [160, 280, 512, 768]
    static func stufe(_ punkte: CGFloat) -> CGFloat { stufen.first { punkte <= $0 } ?? 768 }

    /// Die schärfste schon geladene Vorschau.
    func beste(_ url: URL) -> NSImage? { Self.stufen.reversed().lazy.compactMap { self.vorhanden(url, stufe: $0) }.first }

    private func schluessel(_ url: URL, _ stufe: CGFloat) -> NSString { "\(Int(stufe))|\(url.path)" as NSString }

    func vorhanden(_ url: URL, stufe: CGFloat) -> NSImage? { speicher.object(forKey: schluessel(url, stufe)) }

    func leeren() { speicher.removeAllObjects() }

    /// `nil`: keine Vorschau möglich. Wird die umgebende Aufgabe abgebrochen, bestellt sie beim System ab.
    func lade(_ url: URL, stufe: CGFloat, faktor: CGFloat) async -> NSImage? {
        if let b = vorhanden(url, stufe: stufe) { return b }
        let auftrag = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: stufe, height: stufe), scale: faktor, representationTypes: .thumbnail)
        let kasten = Kasten(auftrag)
        let bild: NSImage? = await withTaskCancellationHandler {
            await withCheckedContinuation { weiter in
                guard kasten.merke(weiter) else { return }
                QLThumbnailGenerator.shared.generateBestRepresentation(for: kasten.auftrag) { r, _ in
                    kasten.fertig(r.map { NSImage(cgImage: $0.cgImage, size: NSSize(width: $0.cgImage.width, height: $0.cgImage.height)) })
                }
            }
        } onCancel: {
            QLThumbnailGenerator.shared.cancel(kasten.auftrag)
            // Selbst fortsetzen, falls das System nach dem Abbestellen nichts mehr meldet.
            kasten.fertig(nil)
        }
        if let bild { speicher.setObject(bild, forKey: schluessel(url, stufe), cost: Int(bild.size.width * bild.size.height) * 4) }
        return bild
    }

    /// Setzt die wartende Aufgabe genau einmal fort.
    private final class Kasten: @unchecked Sendable {
        let auftrag: QLThumbnailGenerator.Request
        private let sperre = NSLock()
        private var weiter: CheckedContinuation<NSImage?, Never>?
        private var erledigt = false
        init(_ a: QLThumbnailGenerator.Request) { auftrag = a }

        /// `false`: schon abgebrochen, gar nicht erst bestellen.
        func merke(_ w: CheckedContinuation<NSImage?, Never>) -> Bool {
            sperre.lock(); defer { sperre.unlock() }
            if erledigt { w.resume(returning: nil); return false }
            weiter = w
            return true
        }

        func fertig(_ bild: NSImage?) {
            sperre.lock()
            erledigt = true
            let w = weiter; weiter = nil
            sperre.unlock()
            w?.resume(returning: bild)
        }
    }
}

/// Der „Wasserfall“ als NSCollectionView: auch bei Tausenden Bildern werden nur die sichtbaren Kacheln angelegt.
struct BetrachterRaster: NSViewRepresentable {
    let modell: BetrachterModell
    let listenStand: Int
    let massStand: Int
    let groesse: Double
    let aktuell: URL?
    let gross: Bool
    var auswahlStand = 0

    func makeCoordinator() -> Koordinator { Koordinator(modell) }

    func makeNSView(context: Context) -> NSScrollView {
        let k = context.coordinator
        let liste = RasterAnsicht()
        liste.collectionViewLayout = k.layout
        liste.dataSource = k
        liste.register(Kachel.self, forItemWithIdentifier: Kachel.kennung)
        liste.backgroundColors = [.clear]
        liste.koordinator = k
        k.layout.koordinator = k
        k.liste = liste
        let s = NSScrollView()
        s.documentView = liste
        s.hasVerticalScroller = true
        s.drawsBackground = false
        return s
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.aktualisiere(listenStand: listenStand, massStand: massStand, groesse: groesse, aktuell: aktuell, gross: gross, auswahlStand: auswahlStand)
    }

    @MainActor
    final class Koordinator: NSObject, NSCollectionViewDataSource {
        let modell: BetrachterModell
        let layout = WasserfallLayout()
        weak var liste: RasterAnsicht?
        private var stand = -1
        private var masse = -1
        private var groesse = 0.0
        private var aktuell: URL?
        private var warGross = false
        private var auswahlMerk = -1
        private(set) var dateien: [Betrachter.Datei] = []

        init(_ modell: BetrachterModell) { self.modell = modell }

        var spaltenBreite: CGFloat { CGFloat(modell.groesse) }

        func aktualisiere(listenStand: Int, massStand: Int, groesse: Double, aktuell: URL?, gross: Bool, auswahlStand: Int) {
            guard let liste else { return }
            if listenStand != stand {
                let neu = modell.dateien
                // Wächst die Liste nur hinten an, bleibt die Stelle erhalten; sonst beginnt sie oben.
                let angehaengt = !dateien.isEmpty && neu.count >= dateien.count && neu.first == dateien.first
                stand = listenStand
                dateien = neu
                layout.invalidateLayout()
                liste.reloadData()
                if !angehaengt { liste.scroll(.zero) }
                masse = massStand; self.groesse = groesse
            } else if massStand != masse || groesse != self.groesse {
                let neuerMassstab = BetrachterVorschauen.stufe(CGFloat(groesse)) != BetrachterVorschauen.stufe(CGFloat(self.groesse))
                masse = massStand; self.groesse = groesse
                mitAnker { layout.invalidateLayout(); if neuerMassstab { liste.reloadData() } }
            }
            let geaendert = aktuell != self.aktuell
            self.aktuell = aktuell
            if geaendert || auswahlStand != auswahlMerk {
                auswahlMerk = auswahlStand
                for k in liste.visibleItems() { if let k = k as? Kachel { k.gewaehlt = k.url.map(modell.istGewaehlt) ?? false } }
            }
            // Zurück aus der Großansicht: zur zuletzt gezeigten Datei und Tasten wieder hierher.
            // In der Großansicht darf die unsichtbare Übersicht keine Tasten bekommen.
            if gross && !warGross && liste.window?.firstResponder === liste { liste.window?.makeFirstResponder(nil) }
            if warGross && !gross {
                zeige(aktuell)
                DispatchQueue.main.async { [weak liste] in liste?.window?.makeFirstResponder(liste) }
            }
            warGross = gross
        }

        /// Beim Umrechnen bleibt das oberste sichtbare Bild an seiner Stelle.
        private func mitAnker(_ aendern: () -> Void) {
            guard let liste, let clip = liste.enclosingScrollView?.contentView else { return aendern() }
            let sichtbar = liste.visibleRect
            let anker = sichtbar.minY > 1 ? layout.wasserfall.sichtbar(sichtbar).first : nil
            let abstand = anker.map { layout.wasserfall.rahmen[$0].minY - sichtbar.minY }
            aendern()
            liste.layoutSubtreeIfNeeded()
            if let anker, let abstand, anker < layout.wasserfall.rahmen.count {
                clip.scroll(to: NSPoint(x: 0, y: max(0, layout.wasserfall.rahmen[anker].minY - abstand)))
                liste.enclosingScrollView?.reflectScrolledClipView(clip)
            }
        }

        private func zeige(_ url: URL?) {
            guard let liste, let url, let i = dateien.firstIndex(where: { $0.url.path == url.path }) else { return }
            liste.layoutSubtreeIfNeeded()
            if i < layout.wasserfall.rahmen.count { liste.scrollToVisible(layout.wasserfall.rahmen[i].insetBy(dx: 0, dy: -10)) }
        }

        func collectionView(_ c: NSCollectionView, numberOfItemsInSection section: Int) -> Int { dateien.count }

        func collectionView(_ c: NSCollectionView, itemForRepresentedObjectAt ort: IndexPath) -> NSCollectionViewItem {
            let k = c.makeItem(withIdentifier: Kachel.kennung, for: ort) as! Kachel
            let d = dateien[ort.item]
            // Nach der wirklichen Kachelgröße (Spalten sind breiter als eingestellt, Hochformate höher als breit).
            let r = ort.item < layout.wasserfall.rahmen.count ? layout.wasserfall.rahmen[ort.item].size : NSSize(width: spaltenBreite, height: spaltenBreite)
            k.zeige(d, stufe: BetrachterVorschauen.stufe(max(r.width, r.height)), faktor: c.window?.backingScaleFactor ?? 2) { [weak self] v in
                self?.modell.merke(verhaeltnis: v, fuer: d.url)
            }
            k.gewaehlt = modell.istGewaehlt(d.url)
            return k
        }

        // MARK: Maus und Tasten

        func klick(_ i: Int, doppelt: Bool, mod: NSEvent.ModifierFlags = []) {
            guard i < dateien.count else { return }
            if doppelt { modell.oeffneGross(dateien[i].url); return }
            if mod.contains(.shift) { modell.waehle(dateien[i].url, art: .bereich) }
            else if mod.contains(.command) { modell.waehle(dateien[i].url, art: .umschalten) }
            else { modell.waehle(dateien[i].url) }
        }

        func alleWaehlen() { modell.alleWaehlen() }

        func taste(_ code: UInt16) -> Bool {
            guard !modell.gross, !dateien.isEmpty else { return false }
            let i = dateien.firstIndex { $0.url.path == modell.aktuell?.path }
            let neu: Int
            switch code {
            case 123: neu = max((i ?? 0) - 1, 0)                                            // ←
            case 124: neu = i.map { min($0 + 1, dateien.count - 1) } ?? 0                   // →
            case 125: neu = i.map { layout.wasserfall.oberUnter($0, schritt: 1) } ?? 0      // ↓
            case 126: neu = i.map { layout.wasserfall.oberUnter($0, schritt: -1) } ?? 0     // ↑
            case 36, 76, 49:                                                               // Eingabe, Leertaste
                if let i { modell.oeffneGross(dateien[i].url); return true }
                return false
            default: return false
            }
            modell.waehle(dateien[neu].url)
            zeige(dateien[neu].url)
            return true
        }
    }
}

/// Die Liste nimmt Tasten an und unterscheidet Klick und Doppelklick selbst.
final class RasterAnsicht: NSCollectionView {
    weak var koordinator: BetrachterRaster.Koordinator?

    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(e.locationInWindow, from: nil)
        if let ort = indexPathForItem(at: p) { koordinator?.klick(ort.item, doppelt: e.clickCount >= 2, mod: e.modifierFlags) }
    }

    override func keyDown(with e: NSEvent) {
        if e.modifierFlags.intersection([.command, .control, .option, .shift]) == .command, e.charactersIgnoringModifiers == "a" {
            koordinator?.alleWaehlen(); return
        }
        if e.modifierFlags.intersection([.command, .control, .option]).isEmpty, koordinator?.taste(e.keyCode) == true { return }
        super.keyDown(with: e)
    }
}

final class WasserfallLayout: NSCollectionViewLayout {
    weak var koordinator: BetrachterRaster.Koordinator?
    private(set) var wasserfall = Betrachter.Wasserfall()
    private var breite: CGFloat = 0

    private var verfuegbar: CGFloat { collectionView?.enclosingScrollView?.contentSize.width ?? collectionView?.bounds.width ?? 0 }

    override func prepare() {
        super.prepare()
        guard let k = koordinator else { return }
        breite = verfuegbar
        let v = k.dateien.map { k.modell.verhaeltnisse[$0.url] ?? Betrachter.angenommen($0.art) }
        wasserfall = Betrachter.wasserfall(verhaeltnisse: v, breite: breite, spaltenBreite: k.spaltenBreite, abstand: 8)
    }

    override var collectionViewContentSize: NSSize { NSSize(width: breite, height: wasserfall.hoehe) }

    private func eintrag(_ i: Int) -> NSCollectionViewLayoutAttributes {
        let a = NSCollectionViewLayoutAttributes(forItemWith: IndexPath(item: i, section: 0))
        a.frame = wasserfall.rahmen[i]
        return a
    }

    override func layoutAttributesForElements(in rect: NSRect) -> [NSCollectionViewLayoutAttributes] {
        wasserfall.sichtbar(rect).map(eintrag)
    }

    override func layoutAttributesForItem(at ort: IndexPath) -> NSCollectionViewLayoutAttributes? {
        ort.item < wasserfall.rahmen.count ? eintrag(ort.item) : nil
    }

    override func shouldInvalidateLayout(forBoundsChange neu: NSRect) -> Bool { abs(neu.width - breite) > 0.5 }
}

/// Eine Kachel: Vorschau, Zeichen für Video und PDF, Rahmen bei Auswahl.
final class Kachel: NSCollectionViewItem {
    static let kennung = NSUserInterfaceItemIdentifier("betrachter.kachel")
    private(set) var url: URL?
    private var aufgabe: Task<Void, Never>?
    private let bild = NSView()
    private let zeichen = NSImageView()
    private let name = NSTextField(labelWithString: "")

    var gewaehlt = false { didSet { rahmen() } }

    override func loadView() {
        let v = NSView()
        v.wantsLayer = true
        v.layer?.cornerRadius = 4
        v.layer?.masksToBounds = true
        bild.wantsLayer = true
        bild.layer?.contentsGravity = .resizeAspectFill
        bild.layer?.masksToBounds = true
        bild.autoresizingMask = [.width, .height]
        v.addSubview(bild)
        zeichen.translatesAutoresizingMaskIntoConstraints = false
        zeichen.wantsLayer = true
        zeichen.shadow = NSShadow()
        zeichen.layer?.shadowOpacity = 0.6
        zeichen.layer?.shadowRadius = 3
        v.addSubview(zeichen)
        name.translatesAutoresizingMaskIntoConstraints = false
        name.font = .systemFont(ofSize: 10)
        name.textColor = .secondaryLabelColor
        name.alignment = .center
        name.lineBreakMode = .byTruncatingMiddle
        name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        v.addSubview(name)
        NSLayoutConstraint.activate([
            zeichen.centerXAnchor.constraint(equalTo: v.centerXAnchor),
            zeichen.centerYAnchor.constraint(equalTo: v.centerYAnchor),
            name.leadingAnchor.constraint(equalTo: v.leadingAnchor, constant: 4),
            name.trailingAnchor.constraint(equalTo: v.trailingAnchor, constant: -4),
            name.bottomAnchor.constraint(equalTo: v.bottomAnchor, constant: -3),
        ])
        view = v
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        bild.frame = view.bounds
        rahmen()
    }

    private func rahmen() {
        guard isViewLoaded else { return }
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.layer?.borderColor = NSColor.controlAccentColor.cgColor
            view.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        }
        view.layer?.borderWidth = gewaehlt ? 4 : 0
    }

    private func symbol(_ s: String, groesse: CGFloat, farbe: NSColor) {
        zeichen.image = NSImage(systemSymbolName: s, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: groesse, weight: .regular))
        zeichen.contentTintColor = farbe
        zeichen.isHidden = false
    }

    func zeige(_ d: Betrachter.Datei, stufe: CGFloat, faktor: CGFloat, mass: @escaping (Double) -> Void) {
        aufgabe?.cancel()
        url = d.url
        view.toolTip = d.url.lastPathComponent
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityLabel(d.url.lastPathComponent)
        bild.layer?.contents = nil
        name.stringValue = ""
        zeichen.isHidden = true
        if d.nurCloud {
            symbol("icloud", groesse: 22, farbe: .secondaryLabelColor)
            name.stringValue = d.url.lastPathComponent
            return
        }
        if let b = BetrachterVorschauen.shared.vorhanden(d.url, stufe: stufe) { setze(b, d, mass: mass); return }
        aufgabe = Task { [weak self] in
            let b = await BetrachterVorschauen.shared.lade(d.url, stufe: stufe, faktor: faktor)
            guard !Task.isCancelled, let self, self.url == d.url else { return }
            if let b { self.setze(b, d, mass: mass) }
            else {
                self.symbol(d.art == .video ? "film" : d.art == .pdf ? "doc.richtext" : "photo", groesse: 24, farbe: .secondaryLabelColor)
                self.name.stringValue = d.url.lastPathComponent
            }
        }
    }

    private func setze(_ b: NSImage, _ d: Betrachter.Datei, mass: (Double) -> Void) {
        bild.layer?.contents = b
        switch d.art {
        case .video: symbol("play.circle.fill", groesse: 30, farbe: .white)
        case .pdf: name.stringValue = d.url.lastPathComponent
        default: break
        }
        // Bei Videos steht das Verhältnis erst mit der Vorschau fest; bei Bildern bestätigt sie den Dateikopf.
        if d.art == .video, b.size.height > 0 { mass(b.size.width / b.size.height) }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        aufgabe?.cancel()
        url = nil
        bild.layer?.contents = nil
    }
}
