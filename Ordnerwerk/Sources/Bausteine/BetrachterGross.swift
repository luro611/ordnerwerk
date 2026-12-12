import SwiftUI
import AppKit
import AVKit
import PDFKit
import QuickLookUI
import ImageIO

/// Verbindet die Zoom-Knöpfe und Tasten mit der gerade gezeigten Ansicht.
@MainActor
final class BetrachterZoom {
    var zoomen: ((CGFloat) -> Void)?
    var passen: (() -> Void)?
    var abspielen: (() -> Void)?
    func zuruecksetzen() { zoomen = nil; passen = nil; abspielen = nil }
}

/// Die große Ansicht einer Datei. Liest im Hintergrund; nur in der Cloud liegende Dateien werden nicht geladen.
struct BetrachterGross: View {
    let url: URL
    let zoom: BetrachterZoom

    private enum Inhalt {
        case laedt
        case cloud
        case bild(NSImage)
        case video(AVPlayer)
        case pdf(PDFDocument)
        case anderes
        case fehler
    }
    @State private var inhalt = Inhalt.laedt

    var body: some View {
        Group {
            switch inhalt {
            case .laedt:
                if let v = BetrachterVorschauen.shared.beste(url) {
                    Image(nsImage: v).resizable().scaledToFit().overlay { ProgressView() }
                } else {
                    ProgressView()
                }
            case .cloud: BetrachterHinweis(symbol: "icloud.and.arrow.down", text: "btr.icloud")
            case .bild(let b): ZoomBild(bild: b, zoom: zoom)
            case .video(let p): VideoAnsicht(spieler: p, zoom: zoom)
            case .pdf(let d): PDFAnsicht(dokument: d, zoom: zoom)
            case .anderes: VorschauAnsicht(url: url)
            case .fehler: BetrachterHinweis(symbol: "eye.slash", text: "btr.nichtanzeigbar")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task { await lade() }
    }

    private struct Daten: @unchecked Sendable { var cg: CGImage?; var roh: Data? }

    /// Höchstens drei große Dateien zugleich; beim schnellen Blättern Übersprungene werden gar nicht erst gelesen.
    private static let schlange: OperationQueue = {
        let q = OperationQueue()
        q.maxConcurrentOperationCount = 3
        q.qualityOfService = .userInitiated
        return q
    }()

    private static func imHintergrund(_ lesen: @escaping @Sendable () -> Daten) async -> Daten {
        let zeichen = Abbruchzeichen()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { weiter in
                schlange.addOperation { weiter.resume(returning: zeichen.gesetzt ? Daten() : autoreleasepool(invoking: lesen)) }
            }
        } onCancel: {
            zeichen.setzen()
        }
    }

    private func lade() async {
        zoom.zuruecksetzen()
        let u = url
        let d = await Task.detached(priority: .userInitiated) { Betrachter.datei(u) }.value
        guard !Task.isCancelled else { return }
        if d.nurCloud { inhalt = .cloud; return }
        switch d.art {
        case .bild:
            let bewegt = ["gif"].contains(u.pathExtension.lowercased())
            let r = await Self.imHintergrund {
                if !bewegt, let q = CGImageSourceCreateWithURL(u as CFURL, nil) {
                    // Gedreht wie im Finder und höchstens 8192 Punkte breit (auch bei RAW).
                    let o: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                              kCGImageSourceCreateThumbnailWithTransform: true,
                                              kCGImageSourceThumbnailMaxPixelSize: 8192]
                    if let cg = CGImageSourceCreateThumbnailAtIndex(q, 0, o as CFDictionary) { return Daten(cg: cg) }
                }
                return Daten(roh: try? Data(contentsOf: u))     // GIF (bewegt), SVG und Ähnliches
            }
            guard !Task.isCancelled else { return }
            if let cg = r.cg { inhalt = .bild(NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))) }
            else if let data = r.roh, let b = NSImage(data: data) { inhalt = .bild(b) }
            else { inhalt = .fehler }
        case .video:
            let abspielbar = (try? await AVURLAsset(url: u).load(.isPlayable)) ?? false
            guard !Task.isCancelled else { return }
            inhalt = abspielbar ? .video(AVPlayer(url: u)) : .fehler
        case .pdf:
            let data = await Self.imHintergrund { Daten(roh: try? Data(contentsOf: u, options: .mappedIfSafe)) }.roh
            guard !Task.isCancelled else { return }
            inhalt = data.flatMap(PDFDocument.init(data:)).map { .pdf($0) } ?? .fehler
        case .andere:
            inhalt = .anderes
        }
    }
}

/// Bild mit Zoom (Trackpad, ⌘+ ⌘− ⌘0, Doppelklick) und Verschieben mit der Maus.
private struct ZoomBild: NSViewRepresentable {
    let bild: NSImage
    let zoom: BetrachterZoom

    func makeNSView(context: Context) -> Rollflaeche {
        let s = Rollflaeche()
        s.drawsBackground = false
        s.allowsMagnification = true
        s.minMagnification = 1
        s.maxMagnification = 24
        s.hasVerticalScroller = true
        s.hasHorizontalScroller = true
        s.autohidesScrollers = true
        s.scrollerStyle = .overlay      // sonst bleiben Rollbalken sichtbar, wenn das Bild ganz zu sehen ist
        let f = BildFlaeche()
        f.imageScaling = .scaleProportionallyDown
        f.imageAlignment = .alignCenter
        f.animates = true
        f.image = bild
        f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        s.documentView = f
        zoom.zoomen = { [weak s] faktor in s?.zoomen(s!.magnification * faktor) }
        zoom.passen = { [weak s] in s?.zoomen(1) }
        return s
    }

    func updateNSView(_ s: Rollflaeche, context: Context) {
        (s.documentView as? NSImageView)?.image = bild
    }

    final class Rollflaeche: NSScrollView {
        override func tile() {
            super.tile()
            documentView?.frame = NSRect(origin: .zero, size: frame.size)
        }

        func zoomen(_ m: CGFloat, um punkt: NSPoint? = nil) {
            guard let d = documentView else { return }
            let mitte = punkt ?? NSPoint(x: contentView.bounds.midX, y: contentView.bounds.midY)
            setMagnification(min(max(m, minMagnification), maxMagnification), centeredAt: d.convert(mitte, from: contentView))
        }
    }

    final class BildFlaeche: NSImageView {
        override func mouseDown(with e: NSEvent) {
            guard e.clickCount == 2, let s = enclosingScrollView as? Rollflaeche, let b = image else { return }
            // Wechsel zwischen „passend“ und Originalgröße (ein Bildpunkt je Bildschirmpunkt).
            let passend = min(bounds.width / b.size.width, bounds.height / b.size.height, 1)
            let original = 1 / (passend * (window?.backingScaleFactor ?? 2))
            s.zoomen(s.magnification > 1.01 ? 1 : max(original, 2), um: s.contentView.convert(e.locationInWindow, from: nil))
        }

        override func mouseDragged(with e: NSEvent) {
            guard let s = enclosingScrollView, s.magnification > 1 else { return }
            let c = s.contentView
            var p = c.bounds.origin
            p.x -= e.deltaX / s.magnification
            p.y += e.deltaY / s.magnification
            c.scroll(to: c.constrainBoundsRect(NSRect(origin: p, size: c.bounds.size)).origin)
            s.reflectScrolledClipView(c)
        }
    }
}

private struct VideoAnsicht: NSViewRepresentable {
    let spieler: AVPlayer
    let zoom: BetrachterZoom

    func makeNSView(context: Context) -> AVPlayerView {
        let v = AVPlayerView()
        v.controlsStyle = .floating
        v.player = spieler
        spieler.play()
        zoom.abspielen = { [weak spieler] in
            guard let spieler else { return }
            if spieler.timeControlStatus == .paused { spieler.play() } else { spieler.pause() }
        }
        return v
    }

    func updateNSView(_ v: AVPlayerView, context: Context) {}

    static func dismantleNSView(_ v: AVPlayerView, coordinator: ()) { v.player?.pause(); v.player = nil }
}

private struct PDFAnsicht: NSViewRepresentable {
    let dokument: PDFDocument
    let zoom: BetrachterZoom

    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.document = dokument
        v.autoScales = true
        v.backgroundColor = .clear
        zoom.zoomen = { [weak v] f in guard let v else { return }; v.scaleFactor *= f }
        zoom.passen = { [weak v] in v?.autoScales = true }
        return v
    }

    func updateNSView(_ v: PDFView, context: Context) {
        if v.document !== dokument { v.document = dokument }
    }
}

/// Quick-Look-Vorschau für andere Dateien (nur wenn der Commander eine solche unter dem Cursor hat).
private struct VorschauAnsicht: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let v = QLPreviewView(frame: .zero, style: .normal)!
        v.autostarts = true
        v.previewItem = url as NSURL
        return v
    }

    func updateNSView(_ v: QLPreviewView, context: Context) {
        if (v.previewItem as? NSURL) as URL? != url { v.previewItem = url as NSURL }
    }

    static func dismantleNSView(_ v: QLPreviewView, coordinator: ()) { v.close() }
}

struct BetrachterHinweis: View {
    let symbol: String
    let text: LocalizedStringKey
    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 34)).foregroundStyle(.secondary)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 340)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
