import SwiftUI

/// Seitenüberschrift in Systemschrift. Die beiden Teile werden hintereinander gesetzt ("Deine " + "Aufträge").
struct AkzentTitel: View {
    let lead: LocalizedStringKey
    let accent: LocalizedStringKey
    var size: CGFloat = 40

    var body: some View {
        (Text(lead) + Text(accent))
            .font(size >= 34 ? .largeTitle.weight(.semibold) : .title2.weight(.semibold))
            .foregroundStyle(Theme.ink)
    }
}

/// Kleine Überzeile über einem Titel oder in der Seitenleiste.
struct Eyebrow: View {
    let key: LocalizedStringKey
    init(_ key: LocalizedStringKey) { self.key = key }
    var body: some View {
        Text(key)
            .font(.caption.weight(.semibold))
            .foregroundStyle(Theme.muted)
    }
}

/// Wortmarke lu*ro* als Link zu lurohome.de (Teil des Logos, darum mit eigener Schrift Instrument Serif und Terrakotta; einzige eingebettete Schrift).
struct Wortmarke: View {
    var size: CGFloat = 20
    var body: some View {
        Link(destination: URL(string: "https://lurohome.de")!) {
            (Text("lu").font(.custom("InstrumentSerif-Regular", size: size)).foregroundColor(Theme.ink)
             + Text("ro").font(.custom("InstrumentSerif-Italic", size: size)).foregroundColor(Theme.logoAkzent))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("luro · lurohome.de")
    }
}

/// Ordnerwerk-Siegel (Doppelring, zwei Ordner, powered by luro HOMELAB); hell/dunkel kommt aus dem Asset-Katalog.
struct Siegel: View {
    var size: CGFloat = 120
    var body: some View {
        Image("Siegel")
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityLabel("luro · HOMELAB")
    }
}

extension View {
    /// Systemknopf: `primaer` = hervorgehobener Standardknopf, sonst normaler Knopf.
    @ViewBuilder func knopf(_ primaer: Bool = false) -> some View {
        // fixedSize: Knopftitel werden in langen Sprachen (es, it, fr) nie abgeschnitten, wie beim früheren Knopfstil.
        if primaer { self.buttonStyle(.borderedProminent).fixedSize(horizontal: true, vertical: false) }
        else { self.buttonStyle(.bordered).fixedSize(horizontal: true, vertical: false) }
    }

    /// Systemeingabefeld.
    func luroFeld() -> some View { textFieldStyle(.roundedBorder) }
}


// MARK: Seitenaufbau (Apple-Stil wie Fotos, Mail und die Systemeinstellungen)

/// Titelzeile einer Seite: Symbol in einer Kachel, Titel und ein kurzer Satz. Rechts stehen die Aktionen der Seite.
struct SeitenTitel<Aktionen: View>: View {
    let symbol: String
    let lead: LocalizedStringKey
    let accent: LocalizedStringKey
    var intro: LocalizedStringKey?
    @ViewBuilder var aktionen: () -> Aktionen

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: symbol)
                .font(.title2).foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent.opacity(0.12)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                (Text(lead) + Text(accent)).font(.title2.weight(.semibold))
                if let intro {
                    Text(intro).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        .help(Text(intro))
                }
            }
            Spacer(minLength: 12)
            aktionen()
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension SeitenTitel where Aktionen == EmptyView {
    init(symbol: String, lead: LocalizedStringKey, accent: LocalizedStringKey, intro: LocalizedStringKey? = nil) {
        self.init(symbol: symbol, lead: lead, accent: accent, intro: intro) { EmptyView() }
    }
}

/// Leere Seite wie in Fotos oder Mail: großes Symbol, Titel, kurzer Satz und ein Hauptknopf.
struct Leerzustand<Knoepfe: View>: View {
    let symbol: String
    let lead: LocalizedStringKey
    let accent: LocalizedStringKey
    var intro: LocalizedStringKey?
    @ViewBuilder var knoepfe: () -> Knoepfe

    var body: some View {
        ContentUnavailableView {
            Label { (Text(lead) + Text(accent)) } icon: { Image(systemName: symbol) }
        } description: {
            if let intro { Text(intro).frame(maxWidth: 460) }
        } actions: {
            knoepfe().controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Gruppe mit Überschrift, die Fläche kommt vom System (wie die Gruppen in den Systemeinstellungen).
struct Abschnitt<Inhalt: View>: View {
    var titel: LocalizedStringKey?
    @ViewBuilder var inhalt: () -> Inhalt

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let titel { Text(titel).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary).padding(.leading, 4) }
            VStack(alignment: .leading, spacing: 10) { inhalt() }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: Theme.radius + 2, style: .continuous).fill(Theme.surface))
                .overlay(RoundedRectangle(cornerRadius: Theme.radius + 2, style: .continuous).stroke(Theme.line.opacity(0.6), lineWidth: 0.5))
        }
    }
}

/// Ein gewählter Pfad: Ordnersymbol und Pfad, in der Mitte gekürzt.
struct PfadAnzeige: View {
    let pfad: String?
    var symbol = "folder"
    var body: some View {
        if let pfad, !pfad.isEmpty {
            Label { Text(verbatim: pfad).lineLimit(1).truncationMode(.middle) } icon: { Image(systemName: symbol) }
                .font(.callout).foregroundStyle(.secondary)
                .help(Text(verbatim: pfad))
        }
    }
}

/// Kleiner grauer Erklärtext unter einem Schalter.
struct Hinweistext: View {
    let key: LocalizedStringKey
    init(_ key: LocalizedStringKey) { self.key = key }
    var body: some View { Text(key).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
}

// MARK: Auftragsliste für Seiten mit zwei Spalten

extension Auftrag {
    /// „Quelle → Ziel“ in kurzer Form für die graue Unterzeile.
    var kurzbeschreibung: String {
        let q = (quelle as NSString).lastPathComponent
        let z = ssh != nil ? (ssh?.host ?? "") : (ziel as NSString).lastPathComponent
        if q.isEmpty && z.isEmpty { return "" }
        return "\(q) → \(z)"
    }
}

/// Linke Spalte: die Aufträge als Liste mit Symbol, Name und kurzer Unterzeile.
struct AuftragsListe: View {
    let titel: LocalizedStringKey
    let auftraege: [Auftrag]
    @Binding var auswahl: Auftrag.ID?
    var symbol: (Auftrag) -> (name: String, aktiv: Bool) = { _ in ("tray.full", false) }
    var loeschen: ((Auftrag.ID) -> Void)?
    var loeschenGesperrt = false
    var kopfAktionen: AnyView = AnyView(EmptyView())

    var body: some View {
        List(selection: $auswahl) {
            ForEach(auftraege) { a in
                let sym = symbol(a)
                HStack(spacing: 10) {
                    Image(systemName: sym.name)
                        .foregroundStyle(sym.aktiv ? Theme.accent : .secondary)
                        .frame(width: 20)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: a.name.isEmpty ? tr("job.untitled") : a.name).lineLimit(1)
                        let k = a.kurzbeschreibung
                        if !k.isEmpty { Text(verbatim: k).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                    }
                }
                .padding(.vertical, 2)
                .tag(a.id)
            }
        }
        .listStyle(.sidebar)
        .contextMenu(forSelectionType: Auftrag.ID.self) { ids in
            if let id = ids.first, let loeschen {
                Button("job.delete", role: .destructive) { loeschen(id) }.disabled(loeschenGesperrt)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Text(titel).font(.headline)
                Spacer()
                kopfAktionen
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(.bar)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 0.5) }
        }
    }
}

/// Titel eines gewählten Auftrags auf der rechten Seite.
struct AuftragsKopf: View {
    let symbol: String
    let auftrag: Auftrag
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.accent.opacity(0.12)))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: auftrag.name.isEmpty ? tr("job.untitled") : auftrag.name).font(.title2.weight(.semibold))
                if !auftrag.kurzbeschreibung.isEmpty {
                    Text(verbatim: auftrag.kurzbeschreibung).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Zeile „Auswahl“: links der gewählte Pfad (oder ein grauer Platzhalter), rechts der Knopf zum Wählen.
struct AuswahlZeile: View {
    let knopf: LocalizedStringKey
    var pfad: String?
    var platzhalter: LocalizedStringKey = "auswahl.nichts"
    var symbol = "folder"
    var hervorgehoben = false
    let aktion: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if let pfad, !pfad.isEmpty { PfadAnzeige(pfad: pfad, symbol: symbol) }
            else { Text(platzhalter).font(.callout).foregroundStyle(.tertiary) }
            Spacer(minLength: 8)
            Button(knopf, action: aktion).knopf(hervorgehoben)
        }
    }
}
