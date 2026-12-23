# Detailentwurf Block 5: Bild-Metadaten schreiben (zur Prüfung durch Opus)

**Stand:** 22.12.2026, **überarbeitet nach Opus-Prüfung Runde 1 und 2; Runde 3: offen hoch 0, offen mittel 0, baureif** (Abschnitt 18 listet jeden Befund mit Fundstelle). **Status:** Entwurf, kein Code. **Risiko: HOCH** (verändert Originaldateien von Lutz, auch auf dem NAS).
**Ablauf (Modellregel von Lutz):** Opus prüft diesen Entwurf (Runde 1 erledigt, Runde 2 folgt) → Lutz beantwortet Abschnitt 16 → Sonnet baut in Teilblöcken 5a bis 5f (Abschnitt 15) → Fable prüft den Diff (gibt es kein Fable im Konto: Opus `/code-review max`).
**Grundlage:** `ENTWURF-Bild-Metadaten.md` Abschnitte 4, 5, 6, 8, 9, 10, **17 (H1–H6, M1–M10, E1–E5, verbindlich)**, 18 bis 18.y; `ENTWURF-Commander.md` Abschnitt 10 (Journal, Wiederanlauf, Papierkorb, Volume-Fähigkeiten, Identität) und die vorhandenen `Commander*`-Dateien.
**Vorrang:** Dieser Entwurf verfeinert Abschnitt 9 und 10 des Hauptentwurfs und **ändert** an vier Stellen, was dort steht, weil Messungen es verlangen (Abschnitt 0, Punkte 2 bis 5). Wo er sich mit Abschnitt 17 des Hauptentwurfs deckt, gilt 17; wo er ihm widerspricht, ist es ausdrücklich gesagt. Die Korrekturen der Prüfung stehen **direkt im Text**; es gibt keinen Nachtrag, der dem Text widerspricht.
**Messungen:** Alle mit **ExifTool 13.69** (`Vendor/exiftool`), Systemperl, erfundenen Wegwerfbildern in einem temporären Ordner (nach Gebrauch entfernt). Block 0 wurde nie als eigener Block gemacht; die nötigen Messreihen sind in Abschnitt 1 nachgeholt. Was **nicht** gemessen wurde, steht in Abschnitt 17.

---

## 0. Kurzfassung: was dieser Entwurf festlegt

1. **Ein einziger Weg für alle Schreibvorgänge:** *Arbeitskopie → ExifTool schreibt in der Arbeitskopie → Prüfung → Sicherung → Austausch.* Das Original wird nie von ExifTool angefasst und bleibt bis zum atomaren Austausch unverändert.
2. **Änderung gegenüber Hauptentwurf 9/17 („`-o` statt Überschreiben“):** ExifTool läuft mit **`-overwrite_original_in_place` auf einer eigenen Arbeitskopie** (nicht mit `-o` auf das Original). Grund (gemessen): `-o` verliert Finder-Tags, Etiketten, Herkunft, Quarantäne, Erstelldatum, Rechte und ACL des Originals; ein **Klon** (APFS, `clonefile`) trägt sie alle, ExifTool lässt sie bei `-overwrite_original_in_place` auf der Kopie stehen. Das Original bleibt unberührt (gemessen). **Ausnahme Rechte:** Der vorhandene Klon-Code des Commanders (`SystemDateisystem.klonen`) setzt danach `fchmod 0600`; Rechte und Besitzer werden deshalb in Schritt 6.1 **immer** ausdrücklich vom Original übernommen (Prüfbefund H-B). Die Regel „kein `-overwrite_original`“ gilt weiter **für jedes Nutzerdatei-Ziel**: ExifTool bekommt nur den Namen einer Arbeitskopie im Arbeitsordner, nie einen Nutzerpfad (Abschnitt 5.4, Test T-A3).
3. **Änderung gegenüber Block 4 (Listen):** Die Form `-TAG=` gefolgt von `-TAG+=…` **ersetzt keine Liste** (gemessen: die alten Einträge bleiben, auch in XMP). Richtig ist `-sep <U+001F>` und **ein** `-TAG=a<U+001F>b<U+001F>c`. Das Steuerzeichen kann in Werten nicht vorkommen (`MetadatenSchreibText.bereinigen` entfernt es schon). `MetadatenPlan` (`zeilen`) muss in 5a umgestellt werden (Abschnitt 6.2). Das ist ein **Fehler im gebauten Block 4**, kein Schönheitsfehler: ohne die Korrektur würde „Ersetzen“ stillschweigend zu „Hinzufügen“.
4. **Änderung gegenüber Hauptentwurf 10/17 M2 (Sicherung):** Auf APFS ist die Sicherung **das Original selbst** (`RENAME_SWAP`: Arbeitskopie und Original tauschen atomar die Namen; das Original liegt danach unter dem Arbeitsnamen und wird in `.ordnerwerk-sicherung/<Lauf>/` verschoben). Kein Kopieren während des Laufs, kein Fenster mit fehlendem Namen, alle Attribute des Originals bleiben erhalten, und eine Änderung im Mikrosekundenfenster zwischen Prüfung und Austausch geht nicht verloren (sie liegt in der Sicherung, fehlt aber im Ergebnis: Restrisiko, 9.2). **Platz:** Nach dem Lauf teilt die Arbeitskopie keine Blöcke mehr mit dem Original; die Sicherung belegt also dauerhaft den vollen Platz der Datei (Abschnitt 8.1). Auf allen anderen Volumes (SMB, exFAT, HFS+: Swap gemessen **nicht** verfügbar): Sicherungskopie neben der Datei, dann `rename` (überschreibend, atomar).
5. **Begleitdatei:** immer dieselbe Pipeline; die Arbeitskopie ist eine Kopie der vorhandenen `.xmp` (ergänzen, nie ersetzen, fremde Einträge bleiben, gemessen) oder **ein festes Minimal-XMP-Paket** (neue Begleitdatei; eine **leere** Arbeitskopie ohne `.xmp`-Endung macht ExifTool zu einer EXV-Datei, gemessen in der Prüfung, Befund H-A). Austausch exklusiv `RENAME_EXCL`: eine inzwischen entstandene Begleitdatei wird nie überschrieben. Die Prüfung verlangt `File:FileType` **positiv** (XMP bzw. JPEG/TIFF/PNG, 5.2 Nr. 5). Das Plan-Lesen der Begleitdatei kommt in 5d; **bis dahin wird ein Ziel mit vorhandener Begleitdatei übersprungen** (Abschnitt 7 Nr. 14, Befund M-7).
6. **Fehlererkennung:** Exit-Code, stderr **und** stdout werden ausgewertet (alles außer „1 image files updated“ ohne jede Warnung = Datei fehlgeschlagen); entscheidend ist aber die **Prüfung durch erneutes Lesen** (Planwerte exakt, alles andere unverändert bis auf eine gemessene Positivliste, Bild-Hash gleich).
7. **Wiederverwendung (M5):** Journal-Schreiber und -Leser, Volume-Fähigkeiten, Identität, Aktionssperre, Papierkorb, Dateisystem-Schnittstelle und Kill-Punkt-Testwerkzeug des Commanders werden **unverändert** genutzt; nur additive Erweiterungen (Abschnitt 2).
8. **Rückgängig:** Auf APFS ist es ein **zweiter Swap** (Sicherung zurück an den Namen, die geschriebene Datei in den Papierkorb), sonst Arbeitskopie der Sicherung + dieselbe Pipeline. Stufe 2 (nur Felder zurückschreiben) kommt erst nach 2.2.0-Kern (Frage F4).
9. **Zustandsautomat statt „Verwerfen“ überall (Befund H-C):** Die Pipeline hat benannte Zustände; **nach dem Austausch** gibt es kein Verwerfen mehr, nur „erneut in die Sicherung verschieben“ oder „zurücktauschen“ (4, Schritt 9 und X).
10. **Offene Fragen an Lutz:** Abschnitt 16 (sieben, jede mit Empfehlung). Nichts davon blockiert 5a.

---

## 1. Messergebnisse (ExifTool 13.69, Systemperl 5.34, APFS, Wegwerfbilder)

| Nr | Frage | Ergebnis |
|---|---|---|
| **H2-a** | Fehler beim Schreiben mit `-o` | Gültig: stdout „1 image files created“, stderr leer, Exit 0. Ungültige Zahl (`FNumber=abc`): stderr `Warning: Not a floating point number for ExifIFD:FNumber`, stdout „1 image files **copied**“, **Exit 0**, Datei unverändert. Unbekannter Tag: `Warning: Tag 'Foo:Bar' is not defined`, „copied“, Exit 0. Zu langer IIM-Wert: `Warning: [Minor] … exceeds length limit (truncated)`, „created“, Exit 0, **Datei gekürzt geschrieben**. IIM in PNG: `Warning: [minor] Creating non-standard IPTC in PNG`, geschrieben, Exit 0. Ziel existiert: `Error: … already exists`, Exit **1**. Datei fehlt / kaputt: `Error: …`, Exit 1. Gleicher Wert wie vorher: „created“, nicht von einer echten Änderung zu unterscheiden. |
| **H2-b** | dasselbe mit `-overwrite_original_in_place` (die gewählte Betriebsart) | Gültig: „1 image files updated“, Exit 0. Ungültige Zahl und unbekannter Tag: stderr `Warning: …`, stdout `Nothing to do.`, Exit **1** (klarer als bei `-o`). Zu lang: Warnung, „updated“, Exit 0. Kaputt: `Error: Not a valid JPG`, „weren't updated due to errors“, Exit 1, Datei **byte-gleich** unverändert. Gleicher Wert: „updated“. |
| **H2-c** | `-m` | Unterdrückt die `[Minor]`-Warnung und kürzt trotzdem still. **`-m` wird nie gesetzt** (Test T-A4). |
| **M2-a** | Werteübergabe über Argumentdatei (`-@`), Zeile = ein Argument | Umlaute, `Ł€`, `"`, `'`, `,`, `\|`, `+`, führendes `-` `@` `=`, „Rodinal 1+50“ kommen unverändert an. UTF-8 wird byteweise durchgereicht: **NFD in der Datei bleibt NFD** im Bild, die App muss NFC liefern (B2-1 bestätigt). Ein literales `\n` bleibt Text. |
| **M2-b** | Mehrzeilige Werte | `-TAG<=Datei` überträgt den Dateiinhalt **byte-genau** (Zeilenumbruch, auch CRLF, auch ein Wert, der mit `-` beginnt) in XMP, IIM und EXIF; ein Zeilenumbruch am Dateiende wird mitgeschrieben (Datei also ohne abschließenden Umbruch schreiben). Funktioniert. Entscheidung: Frage F1. |
| **M2-c** | IIM-Zeichensatz | `-IPTC:CodedCharacterSet=UTF8` in derselben Argumentdatei schreibt UTF-8 richtig. Nur `CodedCharacterSet=UTF8` auf eine bestehende Latin-1-IIM ohne Umkodieren: **Zeichensalat** (Falle bestätigt, 6.3). Umkodieren in einem Lauf geht mit `-charset iptc=latin1 -tagsFromFile <Arbeitskopie-Vorher> -IPTC:all -IPTC:CodedCharacterSet=UTF8`, auch zusammen mit neuen Werten im selben Lauf (Abschnitt 6.3). `-IPTC:all=` plus Neuschreiben geht ebenfalls. |
| **M3-a** | Listen (**wichtig, korrigiert Block 4**) | `-IPTC:Keywords=a -IPTC:Keywords+=a` ergibt `a, a` (keine Dublettenprüfung, wie 17 M7). **`-TAG=` und danach `-TAG+=x` lässt die alten Einträge stehen** (IPTC, XMP-`Subject` und `HierarchicalSubject`, auch mit `=N1` gefolgt von `+=N2`). **Ersetzen gelingt nur mit `-sep X` und einem einzigen `-TAG=a X b X c`**; getestet mit U+001F, Werte mit `, `, `+`, `\|`, `\|\|\|`, führendem `-`/`@`/`=` und Anführungszeichen blieben je ein Eintrag. Leeren: `-TAG=` allein. Entfernen: `-TAG-=alt` geht, wird aber nicht gebraucht (die App setzt fertige Listen). **Warum die frühere Aussage „erst leeren, dann `+=`“ (Hauptentwurf 18.x, Block 4) trotzdem gemessen wirkte** (Wiederholung mit Alt-Liste `alt1, alt2`, je JPEG mit IPTC und XMP): *ein* ExifTool-Lauf mit `-TAG=` und `-TAG+=N1 -TAG+=N2` ⇒ `alt1, alt2, N1, N2` (Kommandozeile, Argumentdatei, `-o` und In-Place gleich); `-TAG=N1 -TAG+=N2` ⇒ ebenfalls Alt-Liste plus Neues. **Ersetzen gelingt nur** (a) in **zwei getrennten Läufen** (erst `-TAG=`, dann `+=`), (b) mit `-execute` zwischen beiden Befehlen, (c) mit `-sep` und einem einzigen Wert; und bei (d) einer Datei **ohne** Alt-Liste (dann ist `=` wirkungslos und `+=` sieht richtig aus). Die frühere Messung hat vermutlich einen der Fälle (a), (b) oder (d) gesehen; ExifTool wertet `-TAG=` und `+=` im selben Lauf als Änderungen am **Ausgangsstand** aus. Entscheidung: (c), weil es **ein** Lauf, **eine** Zeile und kein Zwischenzustand ist. |
| **M3-b** | IIM-Kürzung | ExifTool kürzt nach Bytes (64 Byte), also potenziell mitten im UTF-8-Zeichen (17 M8 bestätigt); die App kürzt selbst, ExifTool bekommt nie zu Langes. |
| **M4-a** | Was `-o` und was ein Klon mitnimmt | `-o`: Datei mit `0644`, **keine** erweiterten Attribute (nur `com.apple.provenance` kommt vom System), Erstelldatum neu, kein ACL. **Klon (`clonefile`)**: Rechte, Besitzer, alle erweiterten Attribute (Finder-Tags, `FinderInfo`/Etikett, `kMDItemWhereFroms`, **Quarantäne unverändert**, eigene), **Erstelldatum**, Änderungsdatum; ACL nur mit `CLONE_ACL` (gemessen: Flag 4 kopiert sie). `clonefile` ändert die **ctime der Quelle nicht** (gemessen in der Prüfung), die ctime-Prüfung vor dem Austausch trägt also. **Aber** `SystemDateisystem.klonen` (Commander) setzt danach `fchmod 0600` (Quelltext, `CommanderDateisystem.swift`): der reine Klon trägt `0644`, der Klon des Commanders nicht (6.1). ExifTool `-overwrite_original_in_place` auf dem Klon: Attribute und Inode bleiben, Änderungsdatum wird „jetzt“, Original unverändert (Inode, Größe, Metadaten gemessen), keine `_original`-Datei. |
| **M4-b** | Attribute ohne Klon (Kopie) | `copyfile(XATTR)` und auch `setxattr` **schreiben `com.apple.quarantine` um** (Zeitstempel neu, Programmname leer; Kennzeichen `0083` bleibt). Das System erlaubt der App nicht, die Quarantäne byte-genau zu übernehmen. Erstelldatum geht verloren, wenn man es nicht mit `setattrlist(ATTR_CMN_CRTIME)` setzt (gemessen: geht). `copyfile(STAT)` setzt auch die **Zeiten** (Erstellung und Änderung = alt), `copyfile(ACL)` allein kopiert nur die ACL. Reihenfolge, die stimmt: Attribute → (bei „beibehalten“: `utimensat`) → **zuletzt** `setattrlist(CRTIME)`, weil ein früheres Änderungsdatum das Erstelldatum nach hinten zieht. |
| **M4-c** | Austausch und Sperren | `RENAME_SWAP` auf APFS: ok, atomar, **ctime beider Dateien ändert sich**, Inodes tauschen die Namen. Auf **exFAT: nein**, **HFS+: errno 45 (nicht unterstützt)**, **SMB: Fähigkeit „nicht gültig“ (also nein)**; auf APFS ist `VOL_CAP_INT_RENAME_SWAP` gesetzt. Datei mit ACL „deny delete“: `rename` und Swap scheitern mit `EACCES` (Datei unverändert). `uchg`: `EPERM`. **Nur-lesen-Datei (`0444`) in beschreibbarem Ordner: `rename` und Swap gelingen**, das Schreibschutz-Flag schützt also **nicht** vor dem Austausch; der Schreibschutz muss deshalb ausdrücklich geprüft werden (Abschnitt 7). Ordner nicht beschreibbar oder ACL „deny add_file“: `EACCES`. ACL „deny write“ auf der Datei: Austausch gelingt (nur Datei-Inhalt gesperrt), also ebenfalls ausdrücklich prüfen. SMB: keine dauerhaften IDs, kein ACL, Erweiterte Attribute ja. |
| **M4-d** | ctime | ändert sich bei Inhalt, Attributen (auch `xattr`), `touch` und Umbenennen; **kann nicht gesetzt werden**. Taugt für die Prüfung „hat jemand die Datei angefasst“; nach dem eigenen Swap ist sie bewusst verändert (danach zählen Inode, Größe, Änderungszeit). Auf SMB nicht gemessen (Abschnitt 17). |
| **M5** | Nur Jahr | `XMP-photoshop:DateCreated=1978`, `IPTC:DateCreated=1978:01:01` und `ExifIFD:DateTimeOriginal=1978:01:01 12:00:00` werden geschrieben und so gelesen; `IPTC:DateCreated=1978:00:00` wird ohne Meldung geschrieben (wie 11.87). |
| **M7-a** | Bild-Hash | `ImageDataHash` gibt es in 13.69 für **JPEG, TIFF (Streifen, 16 Bit, mehrseitig) und PNG**; vor und nach dem Schreiben von Metadaten **gleich** (getestet je Format). **BigTIFF** (`FileType BTF`): kein Hash und **ExifTool schreibt es nicht** (`Error: ExifTool does not support writing of BigTIFF images`). Block 4 stuft `BTF` schon als „nur lesen“ ein (`MetadatenAbbildung.art`, Standardfall), die Vorschau muss den Grund nennen. |
| **M7-b** | Zeiten (288 MB, 16 Bit, lokal, APFS) | Arbeitskopie 0 s (Klon), Schreiben in der Kopie 1,1 s, Hash 0,6 s, Lesen der Felder 0,07 s. `F_FULLFSYNC` 5 ms je Aufruf (interne APFS-SSD). NAS **nicht gemessen**. |
| **M9** | Positivliste „erlaubte Abweichungen“ (JPEG, TIFF, PNG; erfundene Bilder) | Beim Schreiben der Planfelder änderten sich außer ihnen nur: `File:CurrentIPTCDigest`, `Composite:Aperture` (wenn Blende geschrieben), alle `System:*` (Größe, Zeiten, Name), `SourceFile`; bei PNG entstanden `IPTC:CodedCharacterSet` und `IPTC:EnvelopeRecordVersion`, **weil die Argumentdatei den Zeichensatz-Tag trug, obwohl kein IIM-Feld geschrieben wurde** (Regel: nur schreiben, wenn ein IIM-Feld geschrieben wird; Block 4 macht das). Bei neu entstehendem IIM-Block kommen `IPTC:CodedCharacterSet`, `IPTC:EnvelopeRecordVersion`, `IPTC:ApplicationRecordVersion` dazu. **Echte Kamera- und Scanner-Dateien (MakerNotes, Vorschaubild, ICC) wurden nicht gemessen** (Abschnitt 17, Frage F7). |
| **XMP-a** | Begleitdatei | `-o Name.xmp -- Name.nef` kopiert **alle** Metadaten der Quelle als XMP in die neue Begleitdatei (Bildmaße, Belichtung …): nicht gewollt. Besser: Arbeitskopie mit **Minimal-XMP-Paket** und `-overwrite_original_in_place` darauf: schreibt nur die geplanten Tags (gemessen: `File:FileType XMP`, 536 Byte). **Eine leere Arbeitskopie (0 Byte) ohne `.xmp`-Endung wird dagegen zu `FileType EXV`** (Exiv2-Sidecar, 3002 Byte, gemessen), heißt sie `….xmp`, entsteht XMP; die Prüfung „Typ bleibt gleich“ hätte bei einer neuen Datei nichts verglichen (Befund H-A, H-D). Vorhandene `.xmp` mit `crs:*` und `xmp:Rating` und `dc:subject`: nach dem Schreiben bleiben alle fremden Einträge, `Subject` zeigt die gesetzte Liste. `-o` auf vorhandene Zieldatei: Fehler, Exit 1. |
| **N-1** | Werte mit Leerzeichen am Rand, Backslash (Prüfung) | ExifTool entfernt Leerzeichen am Anfang und Ende eines Werts aus der Argumentdatei (`Model=Ende Leer␣␣` ⇒ `Ende Leer`); ein Wert, der auf `\` endet, verschluckt die nächste Zeile **nicht**. Der Plan trimmt deshalb selbst (6.1). |
| **Prozess** | `kill -9` mitten im In-Place-Schreiben | Es bleibt `<Arbeitskopie>_exiftool_tmp` (unvollständig) neben der Arbeitskopie; das Original (und der Klon, solange ExifTool noch nicht zurückkopiert hat) ist unversehrt. Der Wiederanlauf muss dieses Suffix kennen (Abschnitt 9.3). |

Nicht als Messung, sondern aus dem ExifTool-Quelltext (13.69): Die Zwischendatei von `-overwrite_original_in_place` heißt `<Datei>_exiftool_tmp` und liegt neben der Datei; existiert sie, bricht ExifTool mit Fehler ab.

---

## 2. Wiederverwendung aus dem Commander (Antwort auf 17.2 M5)

| Baustein (Datei) | Verwendung in Block 5 | Änderung |
|---|---|---|
| `Commander.Pfad` (Rohbytes), `neuerZwischenname()`, `istZwischenname`, `zwischenPraefix` (`CommanderGrundtypen`) | Alle Pfade im Journal und in der Pipeline als Rohbytes; Name der Arbeitskopie `.ordnerwerk-tmp-<UUID>` | **unverändert** |
| `Commander.Kennung` (`lstat`-Auszug, `gleich(wie:inodeZaehlt:)`, `nurInICloud`) | Identität im Plan und vor dem Austausch | **unverändert**. Die ctime fehlt dort. **Kennung wird nicht erweitert** (Equatable in bestehenden Tests); die ctime steht in einem neuen `MetadatenIdentitaet` (Kennung + ctime ns + Volume-UUID + Elternordner-Identität, eigenes `lstat`). |
| `JournalZeile`, `JournalSchreiber`, `DateiJournalSenke` (`F_FULLFSYNC` der Datei **und** des Ordners beim Anlegen), `Journal.lesen` (halbe Zeile, beschädigt) (`CommanderJournal`) | Journal der Metadaten-Läufe, gleiches Format (JSON Lines, nur anhängend, `absicht` mit `fest`, `fertig` mit `lose`) | additiv: ein optionales Feld `extra: [String: String]?` in `JournalZeile` (Hash, ctime, Modus). Ordner: eigener, `AppOrdner.basis/Metadaten/Journal/` (damit die Commander-Wiederanlauf-Oberfläche diese Journale nie sieht und fehldeutet). **Die Aktionssperre bleibt trotzdem die des Commanders:** `AktionsSperrenHalter(ordner: Commander.Journal.standardOrdner)` (derselbe `aktion.lock`), nicht der Metadaten-Journalordner. |
| `VolumeAuskunft`/`SystemVolumeAuskunft`/`VolumeFaehigkeiten` (UUID, `renameExcl`, `dauerhafteIDs`, Papierkorb, `nurLesen`, `lokal`, Dateisystemtyp) (`CommanderVolume`) | Entscheidet Swap oder Kopie, Rückgängig, Platzprüfung | additiv: Felder `renameSwap` und `klonen` (Standard `false`), gelesen aus `ATTR_VOL_CAPABILITIES` (`VOL_CAP_INT_RENAME_SWAP`, `VOL_CAP_INT_CLONE`) über eine **neue** Funktion neben `volumeCaps` (Rückgabe der bestehenden bleibt). |
| `CommanderIdentitaet.mitVolume/aufloesen/pruefe` (`CommanderIdentitaet`) | Wiederanlauf und Rückgängig erkennen Dateien über Volume-UUID | **unverändert** |
| `CommanderSperre` (`flock`), `AktionsSperrenHalter`, `CommanderAktivitaet` (`beginActivity`) (`CommanderSperre`, `AktionsSperre`) | App-weite Aktionssperre und kein App Nap/Ruhezustand während des Laufs | **unverändert** (derselbe `aktion.lock`, also auch gegen Commander, Spiegeln, Zusammenführen; `ordner:` ausdrücklich `Commander.Journal.standardOrdner`, Test `sperreIstDieDesCommanders`) |
| `CommanderDateisystem`/`SystemDateisystem` (`kennung`, `zwischendateiKopieren` mit Klon oder `fcopyfile` Daten+xattr, `fsync`, Prüfung der Quelle am offenen Deskriptor, `umbenennen` mit `.exklusiv`/`.einfach`/`.pruefenDann`, `zwischendateiEntfernen` (`unlinkat` mit Inode-Prüfung), `papierkorb`, `sync(voll:)`, `schreibbar`, `freierPlatz`, `pruefsumme`) | Arbeitskopie anlegen, Austausch (nicht Swap), Aufräumen, Sync | **Klon und Kopie liefern `0600`** (`klonen` setzt `fchmod 0600`, `fcopyfile`-Pfad ebenso, ohne Besitzer, Erstelldatum, ACL): Rechte, Besitzer, Erstelldatum und ACL kommen **nur** über die neuen Methoden unten. Neue Methoden als **Pflicht im Protokoll, ohne Standardimplementierung** (anders als zuerst vorgesehen: eine Standard-`ENOTSUP`-Implementierung ließe jeden Wrapper still `ENOTSUP` liefern, statt zu delegieren; so findet der Compiler jeden Typ, der `CommanderDateisystem` erfüllt, im Quelltext **und in den Tests**, `TestDS` bekommt sie mit Kill-Punkt): (1) **`tauschen(a:b:)`** = `renameatx_np(RENAME_SWAP)` relativ zu Ordner-Deskriptoren, (2) **`attributeUebertragen(von:auf:zeiten:)`** ohne Änderungsdatum (Bestandsfunktion nimmt `COPYFILE_STAT` und setzt die Zeiten mit; bleibt unverändert), (3) **`erstelldatumSetzen`**, (4) **`zeitenSetzen`**, (5) **`rechteUebernehmen(von:auf:)`** (`fchmod` Modus des Originals, `fchown` Gruppe; Besitzer nur prüfen, 6.1). `endgueltigEntfernen` wird **nie** aufgerufen. |
| `CommanderPapierkorb.weglegen/suchen/zurueckholen`, `moeglich(fuer:)` | Rückgängig (geschriebene Datei in den Papierkorb), Aufräumen von Resten früherer Läufe, „Sicherungen löschen“ | **unverändert** |
| `CommanderSchutz.einstufenEintrag(_:umgebung:)/einstufenZielordner` | Schutzliste und Pakete auch fürs Schreiben (Vorabprüfung 7 Nr. 3) | **unverändert** (Aufruf mit `Umgebung.system()`, in Tests mit Test-Umgebung) |
| `CommanderLaufRegister` (⌘Q-Rückfrage in `applicationShouldTerminate`) | Läuft ein Metadaten-Lauf, fragt ⌘Q „abbrechen und beenden?“ | **unverändert**; der Lauf meldet sich dort an (wie Commander). Der Lauf bricht zwischen zwei Dateien ab, die laufende Datei wird fertig oder verworfen (Abschnitt 8.4). |
| `CommanderWiederanlauf` (Einordnung, Angebote) | **nicht** wiederverwendet: eigene Schrittnamen und eigene Entscheidungstabelle (Abschnitt 9) | Nur ihre Bausteine (`CommanderIdentitaet`, `CommanderPapierkorb`, `Journal.lesen`) |
| `CommanderRueckgaengig`, `CommanderPlan`, `CommanderAusfuehrer` | **nicht** wiederverwendbar (auf Kopieren/Verschieben zugeschnitten) | – |
| `ExifToolLocator`, `ExifToolProzess.lauf` (Perl, Umgebung, Zeit- und Ausgabegrenze, getrennte Ströme) | Schreiblauf | additiv (alle mit Standardwert, bestehende Aufrufe bleiben): `arbeitsordner` (`currentDirectoryURL`); `fortschritt: @Sendable () -> Bool` (verlängert die Zeitgrenze, 8.3); **`abbruch: @Sendable () -> Bool`** (alle 200 ms geprüft; bei `true` SIGTERM, nach 2 s SIGKILL, Ergebnis „abgebrochen“); die bisher feste Zeitwache (`DispatchWorkItem`) wird **neu planbar** (Frist verlängern); `Process` bleibt nach außen verborgen. Heute gibt es keinen Abbruchweg (Prüfbefund M-3). |
| `MetadatenLeser`, `MetadatenAnsicht`, `MetadatenPlaner.gleich(alt:neu:art:liste:)` | Prüfung nach dem Schreiben | additiv: Lesen mit Ordner und relativem Namen (Abschnitt 5.4). **`gleich(…)` ist heute `private static` (`MetadatenPlan.swift:485`) und wird auf `internal` angehoben** (Prüfbefund M-6); Verhalten unverändert. |
| `MetadatenPlan.Bestaetigung` (heute `struct Bestaetigung { fileprivate init() {} }`) | Token mit Inhalt (Abschnitt 11) | **Umbau, nicht nur Ergänzung:** Feld `planHash`, der Initialisierer bleibt `fileprivate`/in `MetadatenPlan`, nur `bestaetigen(angezeigteAnzahl:)` erzeugt es. Bestehende Tests, die `Bestaetigung` erzeugen, werden in 5a angepasst. |
| `MetadatenPlanDatei.pfad` (heute `String`) | Rohbytes für NFD-Namen (SMB, HFS+) | **Pflicht in 5a:** jede Plan-Datei trägt zusätzlich den Pfad als `Commander.Pfad` (Rohbytes); der Schreiblauf benutzt **nie** den `String`. |

**Regel für alle Erweiterungen:** nur neue Felder/Methoden mit Standardwerten; alle bestehenden Aufrufer und Tests bleiben unverändert und grün (Commander-Tests laufen im Diff-Check von 5a und 5b mit).

---

## 3. Aufbau (Dateien und Typen)

`Ordnerwerk/Sources/Bausteine/Metadaten/` (neu, Namen als Vorschlag):

- `MetadatenSchreibLauf.swift` — `MetadatenLauf` (Ablauf über alle Dateien, Fortschritt, Abbruch, Notbremse, Bericht). Nimmt Plan + `Bestaetigung`, `CommanderDateisystem`, `VolumeAuskunft`, einen `MetadatenWerkzeug` (ExifTool-Aufruf, in Tests ersetzbar), Journal-Schreiber.
- `MetadatenDatei.swift` — **die Pipeline für eine Datei** (Abschnitt 4), ein Zustandsautomat mit benannten Schritten, damit Kill-Punkte pro Schritt injizierbar sind.
- `MetadatenVorabpruefung.swift` — reine Prüfungen (Abschnitt 7), liefern `Uebersprungen(grund)`.
- `MetadatenSchreibAufruf.swift` — Argumentdatei schreiben, Prozess starten (cwd = Arbeitsordner), stdout/stderr auswerten (Abschnitt 5, 6).
- `MetadatenPruefung.swift` — Vorher/Nachher-Vergleich, Positivliste, Hash (Abschnitt 5.3).
- `MetadatenSicherung.swift` — Wahl Swap/Kopie, Pfade der Sicherung, Platzbedarf, Index.
- `MetadatenJournal.swift` — Zeilenarten (Abschnitt 9.1), Schreiben, Aufbewahrung.
- `MetadatenWiederanlauf.swift` — Einordnung und Angebote (Abschnitt 9.3).
- `MetadatenRueckgaengig.swift` — Abschnitt 10.
- `MetadatenLaufSteuerung.swift` (`@MainActor @Observable`) — Bestätigung, Fortschritt, Bericht, Rückgängig-Knopf (Abschnitt 11). Texte in fünf Sprachen.
- Änderungen in `MetadatenPlan.swift` (Listenform, Identität je Datei, Plan-Hash, Begleitdatei-Konflikte), `MetadatenAbbildung.swift` (nichts außer Test), `MetadatenSteuerung.swift` (Einstieg).

**Tests:** `Ordnerwerk/Tests/MetadatenSchreibenTests.swift` (Logik, Argumente, Prüfung), `MetadatenAustauschTests.swift` (Dateisystem, Kill-Punkte, Wiederanlauf, Rückgängig), `MetadatenSchreibMessTests.swift` (Messreihen als Tests, brauchen ExifTool aus `Vendor`).

---

## 4. Die Pipeline je Datei (verbindlich, ersetzt 9 „Je Datei“)

**Begriffe.** *Ziel* = die Datei, die geändert wird (Bilddatei oder vorhandene `.xmp`) oder neu entsteht (neue Begleitdatei). *P* = Elternordner des Ziels (über Deskriptor geöffnet, Identität `(dev, ino)` im Plan). *A* = `P/.ordnerwerk-tmp/` (Arbeitsordner, `0700`). *W* = `A/.ordnerwerk-tmp-<UUID>` (Arbeitskopie; Name nach `Commander.neuerZwischenname`). *S* = `P/.ordnerwerk-sicherung/<Lauf>/<Name des Ziels>` (Sicherung; Ordner `0700`). *O* = Inode des Originals.

**Zustände (Zustandsautomat, Befund H-C).** Jede Datei durchläuft genau diese Zustände; das Journal und der Test-Kill-Punkt kennen sie beim Namen:

| Zustand | Bedeutung | Erlaubte Rückkehr bei Fehler |
|---|---|---|
| `Z0 vorbereitet` | vor Schritt 2.1 | nichts angelegt, überspringen |
| `Z1 arbeitet` | `absicht arbeit` geschrieben; A, W, Argumente, ExifTool, Sicherungskopie S-tmp/S (Kopie-Fall) existieren | **Verwerfen (Schritt X)**: W, Reste, S-tmp/S weg, Original unberührt |
| `Z2 bereit` | Prüfung bestanden, Sicherung vollständig, **Schritt 8 (Original geprüft) und 8b (ACL) erledigt**, **vor** `absicht tausch` | Verwerfen (X) |
| `Z3 tausch angekündigt` | `absicht tausch` (fest) geschrieben, `rename` noch nicht (oder unbekannt) | Verwerfen **nur**, wenn der Zielname noch die Inode O hat; sonst weiter wie `Z4` |
| `Z4 getauscht` | Zielname hat die Inode von W; im Swap-Fall liegt das **Original unter dem Arbeitsnamen W in A** | **nie Verwerfen.** Nur: (1) Original nach S verschieben (erneut versuchen), (2) **zurücktauschen** (`absicht s=tausch.rueck`, fest; Bedingung: der Zielname zeigt noch auf W **und** der Name W ist eine reguläre Datei ungleich W, also das Original **oder** die Datei eines Dritten, der das Ziel vor dem Swap ersetzt hat; Opus 5b/5c) und danach Z1-Verwerfen der dann überflüssigen neuen Datei unter W, (3) wenn beides scheitert: Lauf stoppt, Journal bleibt offen, **A bleibt unangetastet**, Meldung „Original liegt unter …“ |
| `Z5 gesichert` | Original in S (oder Sicherungskopie S vorhanden und Ziel ersetzt) | nur noch `fertig`; Aufräumen darf nicht fehlschlagen lassen |
| `Z6 fertig` | `fertig tausch` geschrieben | – |

`verwerfen()` hat die **Vorbedingung `zustand ∈ {Z0, Z1, Z2}`** (oder `Z3` mit Zielname = O), im Code eine Fehlerbedingung, die bei Verstoß die Datei nicht anfasst und den Lauf stoppt (Test `verwerfenNachSwapVerboten`). Damit ist „W löschen“ nach dem Swap kein Zufall der Inode-Prüfung mehr, sondern ausgeschlossen.

Alle Schritte auf Nutzerdateien **relativ zu geöffneten Ordner-Deskriptoren** (`openat`, `renameatx_np`, `unlinkat`, `fstatat`), die Identität der Ordner wird gegen den Plan geprüft, nie der Pfad neu aufgelöst (Commander 10.7, 10.15). ExifTool sieht **nie** einen Nutzerpfad.

**Schritt 0 (einmal je Lauf).** Token einlösen (einmalig, Abschnitt 11). Aktionssperre nehmen (`AktionsSperrenHalter.nehmen`; sonst „Es läuft schon eine Aktion“, nichts beginnt). `CommanderAktivitaet` (kein App Nap, kein Leerlaufschlaf). `ExifToolLocator.pruefenSynchron` (Version, Perl vorhanden; sonst Lauf verweigert). Journal anlegen (`kopf`; Datei und Ordner mit `F_FULLFSYNC`), mindestens 50 MB frei auf dem Datenvolume, sonst kein Start. **Kann das Journal nicht geschrieben werden, schreibt der Lauf nichts.** Beim Lauf-Start wird außerdem geprüft, ob offene Journale früherer Läufe zu **denselben Dateien** gehören (Wiederanlauf-Befund offen): dann Start verweigert, bis Lutz den Befund gesehen hat (Abschnitt 9.3).

**Schritt 1: Vorabprüfung** (Abschnitt 7; jedes Mal frisch, direkt vor der Datei; `lstat`, nie `stat`). Bei „nein“: `fehler`/`uebersprungen` mit Grund, nichts angelegt, nächste Datei.

**Schritt 2: Arbeitsordner und Arbeitskopie anlegen**
2.1 `absicht` (`s=arbeit`, `fest` mit `F_FULLFSYNC`): Ziel-Pfad (Rohbytes, lesbar), Kennung + ctime + Volume-UUID des Ziels (`extra`), Pfade von A, W und der Argumentdatei, Betriebsart (`aendern` | `neu`), Sicherungsart (`swap` | `kopie`), Name der Sicherung. Danach darf Bestand entstehen.
2.2 A anlegen (`mkdirat`, `0700`). Existiert A schon: nur weiterverwenden, wenn es ein Ordner ist, dem aktuellen Benutzer gehört und `0700` hat (`fstat` am geöffneten Deskriptor, `O_NOFOLLOW`), sonst Datei übersprungen („Arbeitsordner nicht verwendbar“). **Volumes ohne POSIX-Modi** (Dateisystemtyp `smbfs`, `exfat`, `msdos`): Modus und Besitzer sind dort Mount-Optionen (erwartet `0755`/`0777`, **nicht gemessen**); die `0700`-Prüfung **entfällt**, es bleibt „Ordner, `O_NOFOLLOW`, gehört dem aktuellen Benutzer, soweit das Volume `st_uid` liefert“. Test `smbOrdnerOhne0700` mit Test-Volume-Doppel (Befund M-4). A wird **nicht** von früheren Läufen übernommen, wenn dort fremde Dateien liegen (nur zählen und melden).
2.3 W anlegen:
- *aendern, Klon möglich* (APFS, gleiches Volume): `zwischendateiKopieren` (`fclonefileat`; prüft die Quelle am offenen Deskriptor gegen die Plan-Kennung inkl. „liegt nicht erst seit dem Plan in iCloud“). Der Klon trägt erweiterte Attribute, Erstelldatum und Zeiten; **Rechte und Besitzer nicht verlässlich**: `klonen` setzt `0600` (Prüfbefund H-B), Schritt 6.1 stellt sie her.
- *aendern, kein Klon* (SMB, exFAT, HFS+): `zwischendateiKopieren` (`fcopyfile` Daten + erweiterte Attribute, `0600`, `fsync`), danach in Schritt 6 Attribute und Erstelldatum nachziehen. Quarantäne wird dabei vom System umgeschrieben (M4-b); der Bericht sagt es einmal („Quarantäne-Zeitstempel erneuert“), kein Fehler.
- *neu* (Begleitdatei gibt es nicht): `openat(O_CREAT|O_EXCL|O_NOFOLLOW, 0600)`, Inhalt = das **feste Minimal-XMP-Paket** (gemessen, 233 Byte): `<?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?>` Zeilenumbruch `<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about=""/></rdf:RDF></x:xmpmeta>` Zeilenumbruch `<?xpacket end="w"?>` Zeilenumbruch (das `begin`-Attribut trägt das BOM-Zeichen U+FEFF), als Konstante im Code, mit Test `minimalXMPPaketIstXMP`, nie 0 Byte (H-A). Gemessen: so wird `FileType XMP`, ohne `.xmp`-Endung.
2.4 Kennung von W lesen (Inode, Größe) und für den Wiederanlauf ins Journal (`fertig s=arbeit`, `lose`). **Vor jedem ExifTool-Aufruf auf W** (Laufzeitschutz zu T-A3, Befund M-1): W ist eine reguläre Datei in A, `st_nlink == 1`, Name beginnt mit `.ordnerwerk-tmp-`, Inode ≠ O; sonst Datei verworfen (ein hartes Link auf das Original würde sonst durch das In-Place-Schreiben das Original treffen).

**Schritt 3: Vorher lesen.** ExifTool liest **W** (nicht das Original) mit denselben Optionen wie der Inspektor (`-json -G0:1:4 -a -u -struct`, ohne Nutzerpfad: cwd = A, Name relativ) und `-ImageDataHash` (nur Stufe „Gründlich“, Abschnitt 8.5). Ergebnis ist **„Vorher“**. `File:FileType` muss dem Plan entsprechen und schreibbar sein (nicht `BTF`, nicht RAW in der Datei); sonst verwerfen. **Harte Positivliste {JPEG, TIFF, PNG, XMP}; ein leerer erwarteter Typ ist ein Fehler (Opus 5b/5c).** **Erwarteter Typ je Ziel** (aus Plan, nicht aus „Vorher“): Bilddatei ⇒ `JPEG`, `TIFF` oder `PNG` (genau der Typ aus dem Plan), Begleitdatei (neu oder vorhanden) ⇒ **`XMP`**. Neue Begleitdatei: Vorher = nur der XMP-Rahmen (`XMP-x:XMPToolkit` fehlt noch, sonst nichts), **nicht** „leer“; die Prüfung vergleicht den Typ gegen die **Erwartung**, nie gegen eine leere Basis.

**Schritt 4: ExifTool schreibt in W**
4.1 Argumentdatei `A/<W-Name>.args` (`0600`, `O_EXCL`), Inhalt Abschnitt 6.1. cwd des Prozesses = A. Aufruf (Rohbytes der Argumente, nie über `String`-Umbau außer den ASCII-Namen): `perl -I <lib> <skript> -config <leer> -@ <W-Name>.args -overwrite_original_in_place -- <W-Name>`. **Nie** `-m`, nie `-o`, nie `-overwrite_original`, nie `-P`, kein `-stay_open`, keine Option, die URLs lädt.
4.2 Zeitgrenze nach Größe (Abschnitt 8.3), Ausgabegrenze wie beim Lesen. Prozess läuft in einem eigenen Hintergrund-Task; der Abbruch des Laufs beendet ihn (SIGTERM, nach 2 s SIGKILL).
4.3 Auswertung (Abschnitt 5.1). Jede Abweichung ⇒ **Schritt X (Verwerfen)**.

**Schritt 5: Prüfung von W** (Abschnitt 5.2, 5.3). Lesen von W (cwd = A), Vergleich mit Plan und „Vorher“, Hash, Größe. Jede Abweichung ⇒ **Schritt X**.

**Schritt 6: W vollenden**
6.1 **Rechte und Besitzer in beiden Fällen ausdrücklich** (Befund H-B; der Klon des Commanders hat `0600`): `fchmod(W, st_mode & 0o777 des Originals)` über `rechteUebernehmen`, Gruppe (`fchown(-1, gid)`, nur wenn sie abweicht; Fehler zählen, sofern das Ergebnis nicht weiter geöffnet wird). **Der Besitzer ist nicht änderbar** (die App läuft nie als root): Gehört das Original nicht dem aktuellen Benutzer, wird die Datei schon in der Vorabprüfung übersprungen („gehört einem anderen Benutzer“, Abschnitt 7 Nr. 13); ein `lchown`-Fehler wird hier **nicht** nur gezählt, sondern verwirft die Datei. Setuid/Setgid/Sticky werden nicht übernommen. `fchmod` ist **nicht** abschwächbar: scheitert es, wird die Datei verworfen (Ergebnis `0600` würde andere Benutzer und Dienste still aussperren). Erweiterte Attribute trägt der Klon schon; im Kopie-Fall kommen sie über `fcopyfile` (Quarantäne wird umgeschrieben, M4-b); Flags (nur `UF_HIDDEN`, `UF_NODUMP`) in beiden Fällen. **Die ACL kommt hier noch nicht** (Prüfbefund M2-1, gemessen: eine Datei mit `everyone deny delete` lässt sich weder mit `rm` noch mit `unlink` entfernen, erst `chmod -N` hilft; sie würde bei einem späteren Verwerfen unlöschbar in A liegen bleiben und widerspräche 17.1 H6): sie wird erst **nach Schritt 8, unmittelbar vor 9.1** gesetzt (Schritt 8b). Test `rechteBleiben` (0644, 0664, 0600, 0640 mit Gruppe) für Klon **und** Kopie. **Neue Begleitdatei (Entscheidung Opus 5b/5c):** Modus des Bildes, aber **mindestens `0600` für den Besitzer** (`Modus des Bildes | 0600`); ein `0444`-Bild vererbt keinen Schreibschutz auf die Begleitdatei (Test `begleitdateiRechte`).
6.2 Zeiten: **Änderungsdatum** wie Einstellung (Standard *aktualisieren*: so lassen, wie ExifTool es gesetzt hat; *beibehalten*: `utimensat` auf Zugriffs- und Änderungszeit des Originals). **Erstelldatum immer das des Originals** (`setattrlist(ATTR_CMN_CRTIME)`, zuletzt; im Klon-Fall schon richtig, trotzdem nach `utimensat` setzen, weil ein älteres Änderungsdatum es verschieben kann).
6.3 Fehler in 6.1/6.2 sind für **Flags, Gruppe, Zeiten, erweiterte Attribute** nicht fatal, werden gezählt („Attribute nicht gesetzt“, Commander 10.4); **fatal** (Datei verwerfen) sind: `fchmod` scheitert, Besitzer ungleich (6.1), und Rechte oder ACL, die das Ergebnis **weiter öffnen** würden als das Original.
6.4 Identität des Ergebnisses: SHA-256 über W (lokale Volumes ganz; Netz: erste und letzte 4 MiB + Größe, Abschnitt 10.2) für das Rückgängig. `fsync(W)` und `fcntl(F_FULLFSYNC)` auf W.

**Schritt 7: Sicherung vorbereiten**
- *swap* (APFS, `renameSwap` zugesagt, P und A auf demselben Volume): nur den Ordner `P/.ordnerwerk-sicherung/<Lauf>/` anlegen (`0700`, `F_FULLFSYNC` des Elternordners). Keine Kopie.
- *kopie* (alles andere): `zwischendateiKopieren` vom Ziel nach `S-tmp` (Klon wo möglich, sonst Kopie), Prüfung gegen die Plan-Kennung, **danach dieselben Attribut-Schritte wie 6.1/6.2 mit dem Ziel als Quelle** (Rechte, Erstelldatum, Zeiten; die ACL erst in Schritt 8b; die Sicherung soll dem Original gleichen, damit „Original zurück“ und ein manuelles Zurückkopieren durch Lutz nichts verlieren; Quarantäne-Zeitstempel bleibt umgeschrieben), `fsync`; dann `renameatx(RENAME_EXCL)` auf S, `fertig s=sicherung` (`lose`). **`absicht s=sicherung` (fest: Pfade S-tmp und S, ohne Kennung) steht vor der Kopie** (Opus 5b/5c: der Name von S-tmp steht vorher fest; so findet der Wiederanlauf auch eine halbe S-tmp, und eine Größenheuristik ist nicht mehr nötig). Erst dann ist die Sicherung vollständig; bei Fehler: S-tmp bzw. S **in den Papierkorb** (nie `unlink`, es ist eine vollständige Nutzerdatei), Datei verworfen.
- *neu*: keine Sicherung.
Ist kein Platz (Abschnitt 8.1) oder das Anlegen scheitert: Datei **übersprungen**, nie „ohne Sicherung weiter“ (E1/M1).

**Schritt 8: Original unmittelbar vor dem Austausch prüfen (H3)**
`fstatat` des Ziels (NOFOLLOW) gegen den Plan: Art, Größe, mtime ns, **ctime ns**, Inode, Volume-UUID, `st_nlink == 1`, `st_uid == geteuid()`, Flags; Identität von P und A (`(dev, ino)`); `access(W_OK)` ist weiterhin erfüllt. Bei ctime-unzuverlässigen Volumes (Netz, Abschnitt 17) zählen nur Art, Größe, mtime ns, Inode (soweit dauerhaft). Abweichung ⇒ **Schritt X** mit Grund „hat sich geändert“, Original unberührt. Nach `F_FULLFSYNC` von W (Schritt 6.4) und von S (nur Kopie-Fall).

**Schritt 8b: ACL setzen** (nur wo das Volume ACL kennt und das Original eine hat): `copyfile(ACL)` vom Original auf W. Die Sicherungskopie S (Kopie-Fall) bekommt ihre ACL **erst nach dem Austausch** (Zustand `Z5`, Fehler nur zählen), nie vorher. Nach 8b wird W noch einmal voll auf Platte gebracht (`F_FULLFSYNC`; Opus 5b/5c), dann folgt 9.1. Jeder Fehler hier ⇒ Verwerfen, das **zuerst `chmod -N` auf W und S-tmp/S** ausführt (das gilt für **jedes** spätere Verwerfen, auch nach dem Zurücktauschen in `Z4`; `chmod -N` läuft vor jedem `unlink` oder Papierkorb-Zug von W, S-tmp und S; Test `verwerfenEntferntAclZuerst`) (Test `aclDenyDeleteAmOriginal`: A ist danach leer). Zusätzlich verlangt Vorabprüfung 15, dass die ACL des Originals keine `deny`-Einträge für `delete`, `write`, `add_file`, `delete_child` enthält (sonst überspringen „ACL verbietet Austausch“): die einfache sichere Variante, Schritt 8b ist die zweite Verteidigungslinie.

**Schritt 9: Austausch (nicht mehr abbrechbar ab 9.1)**
9.1 `absicht` (`s=tausch`, **`fest`** mit `F_FULLFSYNC`): Ziel (Pfad, Kennung, ctime, Volume-UUID), W (Pfad, Inode, Größe, Hash, ctime), S (Pfad), Modus (`swap` | `ersetzen` | `neu`). **Journal nicht schreibbar ⇒ kein Austausch.**
9.2 Austausch:
- *swap*: `renameatx_np(W, Ziel, RENAME_SWAP)` ⇒ Zustand **`Z4 getauscht`**. Danach prüfen: das Ziel hat die Inode von W; der Name W hat die Inode O des Originals; Größe und mtime des ausgetauschten Originals gleich dem Wert aus Schritt 8. **Stimmt das nicht** (jemand hat im Mikrosekundenfenster geändert): **zurücktauschen** (siehe unten, nur wenn der Zielname noch auf die Inode von W zeigt), Journal `fehler`, Grund „hat sich beim Austausch geändert“. **Liegt unter dem Namen W weder das Original noch W, sondern eine andere reguläre Datei** (ein Dritter hat das Ziel zwischen Schritt 8 und dem Swap ersetzt; Opus 5b/5c), gilt dasselbe: zurücktauschen, die neuere Fremddatei liegt wieder am Zielnamen, nichts bleibt versteckt in A. Sonst: Original von W-Name nach S **verschieben** (`RENAME_EXCL`, gleiches Volume, Ordner A→`.ordnerwerk-sicherung/<Lauf>`) ⇒ `Z5`.
  **Meldet das Volume `RENAME_SWAP`, der Aufruf scheitert aber mit `ENOTSUP`/`EINVAL`** (Befund N2-6), schaltet der Lauf **einmal** auf die Kopie-Betriebsart um (in `Z1` existiert noch keine Sicherungskopie, nur der Ordner) und merkt es sich für das Volume, statt jede Datei einzeln zu verwerfen.
  **Scheitert das Verschieben** (`EACCES`, `ENOSPC`, `EEXIST`, `EXDEV` bei Bind-Mount …, H-C): bleibt der Zustand `Z4`. Reihenfolge der Antworten: (1) **ein** erneuter Versuch (bei `EEXIST` mit neuem Laufunterordner `<Lauf>-2`, dessen Ort als `absicht s=sicherung.ausweich` **vor** dem Verschieben im Journal steht; der Wiederanlauf liest ihn in jeder Betriebsart von dort), (2) **Zurücktauschen**: `absicht s=tausch.rueck` (**fest**, `F_FULLFSYNC`), `renameatx_np(W, Ziel, RENAME_SWAP)` nur wenn der Zielname noch die Inode von W hat **und** der Name W eine reguläre Datei ungleich W ist (das Original oder die Datei eines Dritten; Opus 5b/5c); danach liegt das Original wieder am Zielnamen und unsere Datei unter W, die jetzt (Zustand `Z1`) verworfen werden darf; `fertig s=tausch.rueck`, `fehler`, Grund „Sicherung nicht möglich“. (3) Scheitert auch das (Ziel inzwischen von Dritten ersetzt, Ordner nicht schreibbar): **Lauf stoppt**, Journal bleibt offen (**kein** `fehler`- und kein `ende`-Eintrag für diese Datei, sonst ordnet 9.3 „absicht ohne fertig/fehler“ sie nicht mehr ein, Befund N2-8), A bleibt unangetastet, Bericht „Original der Datei … liegt unter `…/.ordnerwerk-tmp/…`“; Wiederanlauf bietet nur die erlaubten Wege (9.3). **In keinem Fall** Papierkorb oder `unlink` auf W in `Z4`. Test `fehlerNachSwapVerliertNichts` (Fehlerinjektion an genau diesem `umbenennen`, je `EACCES`, `ENOSPC`, `EEXIST`, `EXDEV`).
  **Restrisiko (Befund M-8, im Bericht ehrlich genannt):** Eine Änderung, die Größe und mtime nicht verändert (zurückgesetzte Zeiten, `-P`), und Prozesse mit offenem Dateizeiger auf die alte Inode schreiben nach dem Swap in **S**: die Änderung geht **nicht verloren** (sie liegt in der Sicherung), fehlt aber im Ergebnis.
- *ersetzen* (S als Kopie schon vorhanden): `renameatx(W → Ziel)` einfach (überschreibend, atomar). **Ob es geschah, zeigt das Verschwinden des Namens W** (nicht Größe und mtime, die ohne dauerhafte IDs gleich sein können; Opus 5b/5c); dasselbe in *neu* und beim Verwerfen in `Z3`. Restfenster: ein Schreiber, der zwischen Schritt 8 und diesem `rename` ändert, verliert seine Änderung (nur Nicht-APFS; Restrisiko wie Commander 10.14, im Bericht erwähnt).
- *neu*: `renameatx(W → Ziel, RENAME_EXCL)` (Volume ohne `RENAME_EXCL`: `.pruefenDann`); `EEXIST` ⇒ „Begleitdatei ist inzwischen entstanden“, W weg, Datei verworfen.
9.3 `F_FULLFSYNC` des Elternordners P **und** von `.ordnerwerk-sicherung/<Lauf>` (und von A, wenn dort etwas entfernt wurde). Auf APFS ist die Transaktion atomar, auf HFS+/exFAT nicht (Befund N-2): dort ist diese Reihenfolge die einzige Absicherung.
9.4 `fertig` (`s=tausch`, `lose`): Kennung des Ergebnisses am Zielnamen, Pfad der Sicherung. Berichtszeile „geändert“ (nicht „auf Platte geprüft“).
9.5 (nach 9.4, nur Kopie-Betriebsart) **ACL der Sicherungskopie S** setzen (Zustand `Z5`, Fehler nur zählen; Test `sicherungAclErstNachAustausch`; für das Wiederanlauf unkritisch, 9.3 braucht sie nicht).

**Schritt 10: Aufräumen.** Argumentdatei und etwaige `W_exiftool_tmp` dieses Laufs entfernen (`unlinkat`, nur nach den Bedingungen von Commander 10.4: im Journal verzeichnet, in diesem Lauf angelegt, `lstat` regulär, `nlink 1`, Name = unser Präfix + UUID (+ `.args` / `_exiftool_tmp`), im Arbeitsordner A, ExifTool-Prozess beendet). Ist A leer: `rmdir`. Reste **früherer** Läufe gehen nie über `unlink`, sondern in den Papierkorb.

**Schritt X: Verwerfen** (nur in den Zuständen `Z0` bis `Z2`, in `Z3` nur wenn der Zielname noch die Inode O hat, siehe Zustandstabelle; **nie** nach dem Swap): Prozess beenden falls läuft, W, `W_exiftool_tmp`, Argumentdatei (nach 10.4), bei Kopie-Sicherung die dann überflüssige Sicherungskopie S **in den Papierkorb** (nie `unlink`: sie ist eine vollständige Nutzerdatei), A wenn leer. Journal: `fehler` mit Code. Das Original ist unberührt; der Bericht prüft das (Kennung gleich wie im Plan). Nach dem Swap gilt die Rückkehr aus 9.2 (verschieben, zurücktauschen, stoppen).

**Fehlerverhalten.** Fehler in einer Datei: verwerfen, die anderen laufen weiter. **Notbremse:** drei Fehler **hintereinander** (nicht Überspringen), `ENOSPC`, Journal nicht schreibbar, Laufwerk weg (`ENXIO`, `EIO`, `ENOTCONN`, `EHOSTDOWN`, `ETIMEDOUT` bei Netz) ⇒ Lauf stoppt, Bericht „X geändert, Y fehlgeschlagen, Z offen“. `ENOSPC` ⇒ kein Weitermachen mit kleineren Dateien (Commander 10.11).

**Reihenfolge der Dauerhaftigkeit (H1, getestet über die Dateisystem-Schnittstelle):** Daten von W (`fsync`, `F_FULLFSYNC`) → Sicherungskopie (Kopie-Fall, mit `absicht s=sicherung` davor) → `absicht tausch` fest (`F_FULLFSYNC` des Journals) → Austausch → `F_FULLFSYNC` P und Sicherungsordner → `fertig`. Für den ersten Journal-Eintrag eines Laufs zusätzlich `F_FULLFSYNC` des Journalordners (macht `DateiJournalSenke` schon).

---

## 5. Fehlererkennung beim Schreiben (Antwort auf H2, M9)

### 5.1 Auswertung des Prozesses

Ein Schreibaufruf gilt als **erfolgreich** nur, wenn **alles** zutrifft:
- Prozess ist regulär beendet (nicht per Zeitgrenze oder Ausgabegrenze), Exit-Code **0**;
- **stderr ist leer** (nach Entfernen von Zeilenenden); **jede** `Warning:`/`Error:`-Zeile macht die Datei zu „fehlgeschlagen“;
- stdout besteht aus genau einer Zeile, die (nach Trimmen) `1 image files updated` lautet (gemessen für `-overwrite_original_in_place`; die Zeile wird beim Programmstart mit einem Muster aus Test „Messung“ gegen die Wirklichkeit geprüft, damit eine andere ExifTool-Version sofort auffällt).
Alles andere (`Nothing to do.`, `weren't updated due to errors`, `1 image files unchanged`, zusätzliche Zeilen) ⇒ fehlgeschlagen. Die Texte von ExifTool erscheinen im Bericht als „Meldung von ExifTool“ (Englisch, als reiner Text, auf 300 Zeichen gekürzt); **ins Journal kommt nur ein Code** (z. B. `exiftool.warnung`), damit keine Metadaten-Texte dort landen.

**Positivliste harmloser Meldungen: zunächst leer** (die Messung an erfundenen Bildern ergab keine harmlose Meldung). Sie ist eine Tabelle in `MetadatenSchreibAufruf` (Muster auf die ganze Zeile, mit Test je Eintrag). Einträge kommen nur nach Messung an echten Dateien (Frage F7) und nur für Meldungen, die ExifTool selbst als „repariert und geschrieben“ kennzeichnet. Bis dahin lieber eine Datei zu viel überspringen als eine unbemerkt geänderte durchwinken.

**Vorbestehende Warnungen (Prüfbefund M-2; im Code als Schalter, bis F7 gemessen ist: aus).** Echte Scans und ältere Kamera-JPEG tragen oft schon beim **Lesen** Meldungen (`Warning: [minor] …`, `ExifTool:Warning` im JSON). Ist der Schalter an, gilt eine Schreib-Warnung nur dann nicht als Fehler, wenn (a) dieselbe Meldung (Text ohne Präfix `Warning:`/`[minor]`, normalisiert) schon beim Lesen von W in Schritt 3 stand, (b) Planwerte und Rest-Felder stimmen (5.2) **und** (c) der **Bild-Hash vorher/nachher gleich ist, auch in der Stufe „Schnell“** (der Hash ist für solche Dateien Pflicht, Widerspruch zu F5 aufgelöst). **Bei XMP-Zielen (Begleitdateien) gibt es keinen Bild-Hash: dort zählt jede Warnung als Fehler, auch bei eingeschaltetem Schalter** (Befund N2-5). Neue Warnungen, auch beim Lesen von W **nach** dem Schreiben (`ExifTool:Warning` Nachher ≠ Vorher), bleiben Fehler (Befund N-5).

### 5.2 Prüfung durch erneutes Lesen (Schritt 5), maßgeblich vor allem anderen

Gelesen wird **W** (nicht das Original), Ergebnis „Nachher“:
1. **Planwerte exakt:** für jede geplante Änderung (`MetadatenAenderung`, `tag`, `neu`) hat der Tag in „Nachher“ genau den Planwert (Texte NFC-gleich Byte für Byte; Listen als geordnete Liste; Zahlen wie in `MetadatenPlaner.gleich(alt:neu:art:liste:)` (dieselbe Funktion wie im Plan, damit „gleich“ überall dasselbe heißt); `neu == nil` ⇒ Tag fehlt). Zeichen, die ExifTool beim Lesen anders darstellt (`FNumber 2.8`, Datum), vergleicht der Plan schon gleich.
2. **Alle anderen Felder gleich „Vorher“**, ausgenommen die **Positivliste M9**:
   - Gruppe `System:*`, `File:*` (Größe, Zeiten, Name, Rechte), `ExifTool:*`, `SourceFile`;
   - `Composite:*` (abgeleitete Werte);
   - `File:CurrentIPTCDigest` bzw. `IPTCDigest`;
   - `IPTC:CodedCharacterSet`, `IPTC:EnvelopeRecordVersion`, `IPTC:ApplicationRecordVersion`, **nur wenn** in diesem Lauf IIM-Felder geschrieben wurden;
   - Schlüssel mit `Copy<N>` werden wie die Hauptschlüssel verglichen;
   - **Offset-Tags als geschlossene Namensliste, keine Suffix-Muster** (Prüfbefund M2-3: `FocalLength` und `ImageLength` enden auch auf `Length`): `StripOffsets`, `StripByteCounts`, `TileOffsets`, `TileByteCounts`, `ThumbnailOffset`, `ThumbnailLength`, `PreviewImageStart`, `PreviewImageLength`, `JpgFromRawStart`, `JpgFromRawLength`, `OtherImageStart`, `OtherImageLength`, und **nur** in den Gruppen `IFD0`, `IFD1`, `SubIFD`, `MakerNotes`. Sie dürfen sich ändern **nur zusammen mit gleichem Bild-Hash** (Hash dann auch in „Schnell“ Pflicht). Erweiterung der Liste nur nach Messung an echten Dateien (F7). Test `focalLengthAenderungIstFehler`.
   Eine zusätzliche Abweichung ⇒ fehlgeschlagen, mit der Liste der Schlüssel (nur Namen, keine Werte, im Bericht).
3. **Bild-Hash:** `ImageDataHash` vorher = nachher (JPEG, TIFF, PNG). Formate ohne Hash: Punkte 1 und 2 plus Größe. Stufe „Schnell“ (Abschnitt 8.5): kein Hash, **außer** bei Dateien mit vorbestehender Warnung oder verschobenen Offset-Tags (5.1, 5.2 Nr. 2).
4. **Größe:** W nicht kleiner als 90 % und nicht größer als Originalgröße + 10 MiB (Dateien unter 100 kB: nur „größer als 0“).
5. **Typ positiv (Befunde H-A, H-D):** `File:FileType` ist der **erwartete** Typ aus dem Plan (JPEG bleibt JPEG, TIFF bleibt TIFF, PNG bleibt PNG, Begleitdatei = `XMP`), **nicht** nur gleich „Vorher“ (bei einer neuen Datei gibt es kein Vorher). Bei Bilddateien zusätzlich `Composite:ImageSize` (Breite × Höhe) gleich Vorher. Neue Begleitdatei: Nachher enthält **nur** die geplanten Tags plus den XMP-Rahmen (`XMP-x:XMPToolkit`, `File:*`, `System:*`, `ExifTool:*`, `SourceFile`); jedes andere Feld ⇒ fehlgeschlagen.
6. **Warnungen im Lesen:** `ExifTool:Warning` Nachher darf nicht neu sein (5.1, N-5); der Vergleich gehört in die Rest-Felder, **nicht** in die Positivliste.

### 5.3 Messung vor dem Bau

Die Positivliste (M9) wird in 5a mit **drei bis fünf echten Scans von Lutz (nur lokal, Kopien, nichts im Repository)** gegengeprüft: Skript liest vorher/nachher und gibt **nur die Namen der abweichenden Schlüssel** aus. Neue harmlose Schlüssel kommen in die Positivliste, mit je einem Testfall aus **erfundenen** Daten (Frage F7).

### 5.4 ExifTool sieht nie einen Nutzerpfad

Der Prozess startet mit `currentDirectoryURL = A` und bekommt nur ASCII-Namen (`.ordnerwerk-tmp-<UUID>`, `….args`). Folgen: kein NFD/NFC-Problem bei Dateinamen auf SMB/exFAT (B2-1), kein Nutzerpfad in Prozesslisten, kein Pfad, der mit `-` beginnt. Das Lesen für „Vorher/Nachher“ bekommt dafür eine Überladung (`lesen(ordner:name:)`). **Laufzeitschutz zusätzlich zu Test T-A3** (Befund M-1): vor jedem Aufruf prüft `MetadatenSchreibAufruf`, dass der Name mit `.ordnerwerk-tmp-` beginnt, die Datei regulär in A liegt, `st_nlink == 1` hat und nicht die Inode des Originals trägt (2.4). Der Test T-A3 prüft die Argumentliste: kein Element enthält ein Zeichen außerhalb des Arbeitsordner-Namens, kein `-m`, `-o`, `-overwrite_original`, `-P`; **`-overwrite_original_in_place` ist erlaubt, aber nur mit einem Namen, der mit `.ordnerwerk-tmp-` beginnt** (Schutz davor, dass ein Programmierfehler es auf ein Original richtet).

---

## 6. Übergabe der Werte (Argumentdatei)

### 6.1 Format

`A/<W-Name>.args`, UTF-8, **NFC** (der Plan liefert NFC, die Schreibfunktion bereinigt nochmals und lehnt NFD-Reste ab), ein Argument je Zeile (LF), **keine** Zeile beginnt mit `#`, keine leeren Zeilen, kein Argument enthält Zeilenumbruch. Reihenfolge:
```
-sep
<U+001F>
-IPTC:CodedCharacterSet=UTF8        (nur wenn ein IIM-Feld geschrieben wird)
-<Tag>=<Wert>                        (Text/Zahl/Datum: ein Argument)
-<Tag>=<a><U+001F><b><U+001F><c>     (Liste: ein Argument, ersetzt die ganze Liste)
-<Tag>=                              (leeren)
```
`-sep U+001F` wirkt für alle Tags des Aufrufs und ist unschädlich für Textwerte (das Zeichen kann dort nicht vorkommen; ein Wert, der es enthält, wird vom Plan bereinigt und vom Schreibaufruf verweigert, Test `wertMitSteuerzeichen`, Befund N-4).

**Werte trimmen (Befund N-1):** ExifTool entfernt Leerzeichen am Anfang und Ende eines Werts aus der Argumentdatei (gemessen). Der Plan trimmt deshalb **selbst** (Leerzeichen, Tabulator) und die Prüfung „Planwert exakt“ vergleicht gegen den **getrimmten** Wert; die Vorschau zeigt den getrimmten. Ein Wert, der auf `\` endet, geht unverändert durch (gemessen), dazu Tests `wertGetrimmt`, `wertMitBackslash`, `wertMitLeerzeichenAmRand`.

### 6.2 Änderung an Block 4 (5a)

`MetadatenPlaner.aenderung` baut für Listen bisher `["-TAG="] + l.map { "-TAG+=\($0)" }`. Das **ersetzt nichts** (gemessen). Neu: eine Zeile `-TAG=` + Einträge mit U+001F verbunden; leere Liste = `-TAG=`. `MetadatenPlanDatei.argumentZeilen` setzt `-sep`/U+001F voran, sobald eine Listenzeile vorkommt. **Ursache der abweichenden früheren Aussage** („erst leeren, dann `+=` funktioniert“): siehe Messtabelle Zeile M3-a: im **selben** ExifTool-Lauf wirkt `-TAG=` nicht auf einen vorhandenen Bestand, wenn `+=` folgt; nur zwei getrennte Läufe, `-execute` dazwischen oder ein leerer Ausgangsbestand ergeben das „richtige“ Bild. Die Form `-sep` mit **einem** Argument hat diese Abhängigkeit nicht. Bestehende Tests in `MetadatenPlanTests`, die die alte Form prüfen, werden angepasst; **neuer Test** mit echtem ExifTool-Lauf (Alt-Liste `a, a, b`, Plan „Ersetzen mit N1, N2“ ⇒ Ergebnis exakt `N1, N2`, für IIM und XMP). Ein Eintrag, der U+001F enthält, kann nicht entstehen (Plan bereinigt); der Schreibaufruf prüft trotzdem und verweigert.

### 6.3 IIM mit geratenem Zeichensatz („Umkodieren erlauben“)

Hat die Datei IIM-Text mit Nicht-ASCII ohne `CodedCharacterSet` und Lutz hat das Umkodieren erlaubt, schreibt die Argumentdatei **statt** des einfachen UTF-8-Tags:
```
-charset
iptc=latin1
-tagsFromFile
<W-Name>                  (die Arbeitskopie vor dem Schreiben: lesen im selben Lauf; ExifTool erlaubt dasselbe als Quelle, **vor dem Bau messen**: Quelle = Ziel ist ein Sonderfall)
-IPTC:all
-IPTC:CodedCharacterSet=UTF8
… geplante Tags
```
Gemessen ist nur der Fall **andere Quelldatei** (eine Kopie von W im Arbeitsordner) und der Fall „`-IPTC:all=` + alle Werte aus der App neu setzen“; beides setzt die Latin-1-Werte richtig in UTF-8 um. **Festlegung für den Bau:** Schritt 3 legt dafür eine zweite Datei `W-Name.quelle` an (Kopie von W, `0600`, gleich aufgeräumt) und die Argumentdatei verwendet sie als `-tagsFromFile`. Test: Latin-1-IIM (erfunden: `Müller`, `Käse`, `Zoë`) ⇒ UTF-8-Bytes im Bild, Werte gleich, neue Stichworte dabei. Ohne Erlaubnis: Datei wird (wie im Plan) übersprungen.

### 6.4 Mehrzeilige Werte (Frage F1)

**Festlegung für 2.2.0 (Empfehlung): bleibt beim Leerzeichen** (Block 4: `zeilenumbruchErsetzt`, Warnung in der Vorschau). Gemessen ist der Weg bereit: Wert in `A/<W-Name>.wert<N>` (`0600`, ohne Umbruch am Ende), Zeile `-<Tag><=<W-Name>.wert<N>`; es braucht Änderungen am Plan (Werte mit Umbruch dürfen nicht bereinigt werden, Längengrenzen und Vorschau müssen Umbrüche kennen). Das wäre ein eigener kleiner Block („6a“) mit Messung in Programmen (wie Fotos und Lightroom einen Umbruch in IIM/EXIF/XMP zeigen: M6).

---

## 7. Vorabprüfungen (7: ergänzt 9.1 und 17.1 H5; alle vor Schritt 2, frisch, mit `lstat`)

Jede Prüfung liefert einen **Grund** (Text in fünf Sprachen), der in der Vorschau (soweit schon vor dem Lauf prüfbar) und im Bericht steht. Flags, Rechte oder Besitzer werden **nie** geändert, um doch zu schreiben.

| Nr | Prüfung | Verhalten |
|---|---|---|
| 1 | reguläre Datei, kein Symlink, keine Alias-Datei, `st_nlink == 1` | sonst „Verknüpfung“/„mehrfach verlinkt“ (E3). Block 4 prüft das schon im Plan; hier **erneut**, weil Zeit vergangen ist. |
| 2 | Identität gegen den Plan: Art, Größe, mtime ns, **ctime ns**, Inode, Volume-UUID, Elternordner `(dev, ino)` | Abweichung ⇒ „hat sich seit der Vorschau geändert“ (die Werte in der Vorschau wären sonst veraltet, insbesondere Listen). **Der Plan muss diese Identität je Datei mitbringen** (5a, additiv `MetadatenPlanDatei.identitaet`). |
| 3 | Schutzliste/Pakete: `CommanderSchutz.einstufenEintrag(pfad)`: `unantastbar`, `systembereich`, `paket`, `papierkorb`, `warnung` (Stufe C) | gesperrt, Grund „geschützter Ort“. `warnung` (z. B. `~/Library`, Mediatheken, `/Applications`) wird für das Schreiben **auch gesperrt** (kein Bild liegt dort aus gutem Grund); Pakete und Mediatheken (Fotos, Lightroom) bleiben gesperrt. Eintrag selbst zählt (kein Auflösen eines Links; es gibt keine Links, Nr. 1). |
| 4 | **Sperr-Flags:** `UF_IMMUTABLE`, `SF_IMMUTABLE`, `UF_APPEND`, `SF_RESTRICTED` am Ziel; `UF_IMMUTABLE` am Elternordner oder an A | „gesperrt (Schutzflag)“ (gemessen: `uchg` ⇒ `EPERM`). |
| 5 | **Schreibschutz ausdrücklich:** `access(Ziel, W_OK)` (Rechte **und** ACL; „deny write“ lässt den Austausch gelingen, also zählt es hier), `st_mode & 0200` | „schreibgeschützt“ (gemessen: `0444` hält den Austausch nicht auf, also wird dieser Wunsch von Lutz nur hier respektiert). Elternordner: `access(P, W_OK|X_OK)` (ACL „deny add_file“ gemessen ⇒ `EACCES`), sonst „Ordner nicht beschreibbar“. Für Begleitdateien genügt ein beschreibbarer Ordner (neue Datei) bzw. eine beschreibbare vorhandene `.xmp`. |
| 6 | Volume: nicht nur lesend, Dateisystemtyp in `{apfs, hfs, exfat, msdos, smbfs}`; **WebDAV, FTP, AFP, NFS und alle anderen gesperrt**; FAT/exFAT mit Hinweis „Zeitangaben auf 2 s genau, keine ACL“ | sonst „Laufwerk nicht unterstützt“. |
| 7 | Cloud-Platzhalter: `SF_DATALESS` (`nurInICloud`) | übersprungen „liegt nur in iCloud“ (E4 des Commanders: nie stillschweigend herunterladen; Schreiben lädt sonst die ganze Datei). Pfade unter `~/Library/CloudStorage` oder `Mobile Documents` zusätzlich Stufe-A1-Schutz (Nr. 3). |
| 8 | Dateiart nach Inhalt: `File:FileType` aus „Vorher“ (Schritt 3), Endung passt (`MetadatenAbbildung.endungPasst`); `BTF`/BigTIFF und alles außerhalb JPEG/TIFF/PNG (in Datei) bzw. XMP-Begleitdatei | übersprungen mit Grund; BigTIFF eigener Text „ExifTool schreibt BigTIFF nicht“ (gemessen). |
| 9 | Platz auf dem Volume des Ziels (Abschnitt 8.1) | zu wenig ⇒ übersprungen „zu wenig Platz“; bei Journal-Volume < 50 MB kein Start. |
| 10 | Doppelte Ziele im Plan: zwei Dateien mit gleichem Ziel (z. B. `IMG_1.NEF` und `IMG_1.JPG`, beide „nur Begleitdatei“ ⇒ beide `IMG_1.xmp`), gleiche Datei zweimal (gleiche `(dev, ino)`) | die zweite wird übersprungen „Begleitdatei-Name doppelt“ (**neu in 5a als Planregel**, schon in der Vorschau sichtbar). |
| 11 | Arbeitsordner: `.ordnerwerk-tmp` fehlt oder ist ein eigener `0700`-Ordner (Schritt 2.2; auf `smbfs`, `exfat`, `msdos` entfällt die Modusprüfung, M-4); `.ordnerwerk-sicherung` ebenso | sonst „Arbeitsordner nicht verwendbar“. |
| 12 | Namenslänge: `.ordnerwerk-tmp-<UUID>_exiftool_tmp` (66 Byte) und Sicherungsname (Originalname) passen in 255 Byte | sonst übersprungen. |
| 13 | **Besitzer:** `st_uid` des Ziels gleich `geteuid()`, wo das Volume `st_uid` liefert; bei **neuer** Begleitdatei zählt nur `access(P, W_OK|X_OK)` (die neue Datei gehört ohnehin dem Benutzer, Befund N2-4) | sonst „gehört einem anderen Benutzer“ (die App läuft nie als root und kann den Besitzer der Arbeitskopie nicht setzen, 6.1; Befund H-B). |
| 15 | **ACL-Sperren:** das Original (bzw. der Ordner P) hat einen ACL-Eintrag mit `deny` auf `delete`, `write`, `writesecurity`, `add_file` oder `delete_child` | sonst Austausch scheitert mit `EACCES` (gemessen); übersprungen „ACL verbietet Austausch“ (Befund M2-1). |
| 14 | **Begleitdatei vorhanden, bis 5d fertig ist:** existiert zum Ziel schon eine Begleitdatei (`Name.xmp`, `Name.<Endung>.xmp`, `Name.XMP`; auf Volumes mit Groß-/Kleinschreibung alle drei Formen) | **überspringen** „Begleitdatei vorhanden“ (Befund M-7: der Plan rechnet Listen aus den Werten der Bilddatei, ersetzte also die Stichworte einer Lightroom-`.xmp`). Fällt mit 5d (Plan liest die Begleitdatei, F6). **Gebaut in 5d (22.12.2026):** genau eine vorhandene Begleitdatei (je Inode, vier Namensformen mit `.xmp`/`.XMP`) ⇒ der Plan liest und aktualisiert sie; zwei verschiedene ⇒ „mehrdeutig“; keine gelesene Begleitdatei im Plan (Fallback) ⇒ weiter „Begleitdatei vorhanden“. |

Die Nummern 1 bis 8, 10, 13, 14 und 15 laufen schon im Plan (`MetadatenDateiMerkmale`/`MetadatenPlaner`) so weit möglich; **Nr. 2, 4, 5, 6, 7, 13, 14, 15 sind neu** und kommen in 5a ins Plan-Lesen, damit die Vorschau sie schon zeigt. Der Lauf **wiederholt** alle, weil sie veralten.

---

## 8. Sicherung, Platz, Netz, Zeit, Abbruch

### 8.1 Platz

Je Datei, direkt vor Schritt 2, auf dem Volume des Ziels (`freierPlatz`, konservativ ohne löschbaren Platz, Reserve = max(1 %, 100 MB)):
- Klon-Fall: Spitzenbedarf ≈ 2 × Größe (ExifTools temporäre Datei plus die zurückgeschriebenen Blöcke; der Klon selbst kostet anfangs nichts);
- Kopie-Fall: 3 × Größe (Arbeitskopie + ExifTool-Datei + Sicherungskopie);
- Begleitdatei: 1 MiB.
**Dauerhaft nach dem Lauf** (Befund M-1): Die Arbeitskopie teilt nach dem Schreiben keine Blöcke mehr mit dem Original; die Sicherung belegt auf APFS also den **vollen** Platz der Datei. Die Vorschau nennt deshalb „Sicherungen belegen nach dem Lauf rund X GB“ (Summe der Dateigrößen). `MetadatenPlan.zusatzPlatz` (heute `groesseInDatei × 2`) wird für Nicht-APFS auf 3 × angehoben. `ENOSPC` beendet den Lauf (kein Weitermachen mit kleineren Dateien).

### 8.2 Sicherung: Ort, Namen, Aufbewahrung (E1, E2)

`P/.ordnerwerk-sicherung/<Lauf>/<Name>` (neben der Datei, gleiches Volume, `0700`, Entscheidung E2). Auf APFS ist sie das **Original (Inode O)**: Erstelldatum, Finder-Tags, Quarantäne, ACL und Zeiten sind unverändert; auf anderen Volumes eine Kopie (Klon wo möglich, sonst `fcopyfile`).
- **Nie automatisch gelöscht.** Einstellungen → Metadaten → „Sicherungen“ zeigt die Summe aller Sicherungen (aus den Journalen: je Datei Pfad und Größe; die Zahl wird mit `lstat` geprüft), ab **20 GB** ein Hinweis; „Sicherungen löschen …“ legt sie nach Bestätigung **in den Papierkorb** (`CommanderPapierkorb.weglegen`, Volume ohne Papierkorb: Knopf gesperrt, Text sagt es). Die Sicherung ist im Finder unsichtbar (Punktordner); der Bericht bietet „Sicherung im Finder zeigen“ (öffnet das Verzeichnis).
- „Nur Metadaten sichern“ (E1): **nicht in diesem Block** (Frage F3).
- **Volume ohne Papierkorb** (Share): Kann `S-tmp`/S beim Verwerfen nicht weggelegt werden, **bleibt sie liegen**, wird gemeldet und in die Sicherungssumme gezählt (Befund N2-7).
- **Verschobener oder umbenannter Bildordner:** Die Journal-Pfade der Sicherung zeigen dann ins Leere; das Rückgängig sucht sie zusätzlich über Inode und Volume-UUID (wie `CommanderPapierkorb.suchen`), bevor es „Sicherung fehlt“ meldet (10.1).
- Hinweis N9 (Nextcloud/Spiegeln): synchronisierte Ordner sehen den Austausch als „geändert“ und evtl. kurz die Arbeitsdatei; **nicht gemessen** (Abschnitt 17), die Anleitung (Block 6) erwähnt es.

### 8.3 Zeitgrenze für das Schreiben (M4)

`Zeitgrenze = Grundzeit + Größe / Rate`; lokal: 30 s + Größe / 20 MB/s (gemessen 260 MB/s auf der internen SSD, also großzügig); Netz (`!volumeLokal`): 120 s + Größe / 2 MB/s. Einstellbar nicht, aber `ExifToolProzess.lauf` bekommt `fortschritt`: ein Rückruf alle 5 s prüft, ob `W` oder `W_exiftool_tmp` gewachsen ist; wächst eine der beiden, verlängert sich die Frist um 30 s (höchstens auf das Vierfache). Bei Ablauf: Prozess beenden, **Schritt X** (Arbeitskopie weg). Eine Verbindung, die nur hängt, wird so nach 2× der Grundzeit ohne Wachstum beendet.

### 8.4 Abbruch, ⌘Q, Ruhezustand

- **Abbrechen-Knopf** (und ⌘Q-Antwort „abbrechen und beenden“ über `CommanderLaufRegister`): wirkt zwischen zwei Dateien und **bis Schritt 9.1** (ExifTool-Prozess wird über den neuen `abbruch`-Rückruf von `ExifToolProzess.lauf` beendet, Arbeitskopie verworfen, Original unberührt). **Ab 9.1 nicht mehr:** die Datei wird bis zum Ende von Schritt 9 fertig, Knopf zeigt „wird nach dieser Datei wirksam“ (Commander 10.2). Der Rest bleibt `offen` im Journal; Bericht: „X geändert, Z nicht bearbeitet“.
- `CommanderAktivitaet` hält App Nap und Leerlaufschlaf fern; Ruhezustand durch Deckel zu: beim Aufwachen lesen/schreiben Fehler ⇒ Notbremse (Laufwerk weg), Journal sagt, wo.
- Zwei Läufe gleichzeitig sind durch die Aktionssperre ausgeschlossen (auch gegen Commander und Spiegeln).

### 8.5 Prüfstufen

*Gründlich* (Standard für lokale Volumes): Bild-Hash vorher/nachher, ganzer SHA-256 von W für das Rückgängig. *Schnell* (Standard für Netzlaufwerke, wählbar in den Einstellungen): kein Bild-Hash, SHA-256 nur über Anfang und Ende. Beide behalten Planwerte, Rest-Felder und Größe. In „Schnell“ bleibt der Bild-Hash **Pflicht** für Dateien mit vorbestehender Warnung oder verschobenen Offset-Tags (5.1, 5.2).

---

## 9. Journal und Wiederanlauf (H4)

### 9.1 Zeilen (`Commander.JournalZeile`, Datei `…/Ordnerwerk/Metadaten/Journal/<Lauf>.jsonl`, Aufbewahrung 50 Läufe oder 30 Tage, nie ein Journal ohne `ende` löschen)

| Zeile | Inhalt |
|---|---|
| `kopf` | Version, Aktion `metadaten`, Start, Plan-Hash, Anzahl, Volume(s), Betriebsarten |
| `absicht` `s=arbeit` (`fest`) | Nr, Ziel (Rohbytes), `stats.ziel` (Art, Größe, mtime, Inode, Gerät, UUID, Mountpunkt), `extra.ctime`, Pfade A/W/Args, Modus (`aendern`/`neu`), Sicherungsart |
| `fertig` `s=arbeit` (`lose`) | Kennung von W (Inode, Größe) |
| `absicht` `s=sicherung` (`fest`, nur Kopie-Betriebsart) | Pfade `S-tmp` und `S`, **keine Kennung**; **vor der Kopie** (Opus 5b/5c), damit der Wiederanlauf auch eine halbe S-tmp kennt und S nicht für Bestand ohne Austausch hält |
| `absicht` `s=sicherung.ausweich` (`fest`, nur Swap, bei `EEXIST`) | `pfade.sicherung` (Ziel im Ausweichordner `<Lauf>-2`), `pfade.ordner`; vor dem Verschieben (Opus 5b/5c) |
| `fertig` `s=sicherung` (`lose`) | Kennung von S |
| `absicht` `s=tausch` (`fest`) | Nr, `pfade.ziel`, `pfade.arbeit`, `pfade.sicherung`, `stats.ziel` (Original), `stats.arbeit` (W: Inode, Größe, mtime), `extra.hash` (SHA-256 oder Teil-Hash von W), `extra.modus` (`swap`/`ersetzen`/`neu`) |
| `fertig` `s=tausch` (`lose`) | `stat` des Ergebnisses am Zielnamen (**ctime nach dem Swap**, nicht die von W; Rückgängig prüft damit, Befund M-9), `pfade.sicherung` |
| `absicht` `s=tausch.rueck` (`fest`) | Rückkehr aus Zustand `Z4` (9.2): Zielname, W, O, Grund; **vor** dem Zurücktauschen, damit ein Absturz mittendrin nicht wie „getauscht“ aussieht (Befund M-5) |
| `fertig` `s=tausch.rueck` (`lose`) | Kennung des Zielnamens (wieder O) |
| `fehler` | Nr, **Code** (kein Text aus den Metadaten) |
| `ende` | `fertig` / `abgebrochen` / `fehler`, Zähler |
| `zurueckAbsicht`, `zurueckFertig` | wie Commander (`s` = `tausch.zurueck`, `rueck.neben`, `rueck.weglegen`, `rueck.einsetzen`; eigene Namen, **nicht** die des Commanders: dort bedeutet `ersetzt.1` „alte Fassung aus dem Papierkorb nach tmp“), Abschnitt 10 |

Pfade sind Rohbytes; Texte der Metadaten kommen **nie** ins Journal. Der **Metadaten-Schnappschuss** („alt“-Werte je Feld) liegt getrennt in `Metadaten/Protokoll/<Lauf>.json`, bleibt lokal, wird nie in Meldungen oder Fehlerberichte kopiert, und wird nur für Rückgängig Stufe 2 gebraucht (Frage F4: erst später).

### 9.2 Offener Lauf beim Start

Der Wiederanlauf liest beim App-Start (und beim Start eines neuen Laufs) die Journale ohne `ende`. **Nichts geschieht automatisch.** Die Oberfläche zeigt „Unterbrochener Metadaten-Lauf vom …“ mit Einordnung je Datei und den Angeboten.

### 9.3 Entscheidungstabelle (über die **Inode am Zielnamen**, nicht über Zeitstempel)

**Je Nr zählen nur die Zeilen ab der letzten `absicht arbeit`** (Opus 5b/5c): Der Lauf wiederholt eine Datei nach `swapUnbrauchbar` mit derselben Nr; ein `fehler` des ersten Versuchs darf einen Absturz im zweiten nicht verdecken (einfacher als eine neue Nr, die auch im Bericht und im Rückgängig vorkommt). **Abschließen** (`ende`) ist gesperrt bei `getauscht` (erst „Eintrag nachtragen“), bei einem Original unter dem Arbeitsnamen und bei fehlendem Laufwerk; bei „unklar“ mit einer Datei im Arbeitsordner, die weder Rest noch Original ist, nur nach ausdrücklicher Bestätigung (die Karte nennt, wo sie liegt). **Ein Journal, das sich nicht lesen lässt,** erscheint als Befund „beschädigt“ mit Abschluss-Knopf (`ende`; lässt es sich danach noch nicht lesen, wird es zu `….jsonl.unlesbar` umbenannt, nie gelöscht). Leere Ordner `.ordnerwerk-tmp` und `<Lauf>` werden auch ohne Reste aufgeräumt; „Original nicht auffindbar“ nennt Sicherungs- und Arbeitsordner als Suchort.

Je `absicht` ohne `fertig`/`fehler`; Pfade werden mit `CommanderIdentitaet.pruefe` (Volume-UUID zuerst, dann heutiges `st_dev`) aufgelöst; Volume nicht eingebunden ⇒ „Laufwerk nicht angeschlossen“, nichts tun. **Gilt für jede Betriebsart:** Hat das Ziel eine **dritte** Kennung (weder O noch die Inode von W; z. B. hat Nextcloud ersetzt oder Lutz die Datei ausgetauscht), ist die Einordnung **„unklar“**, es wird nichts angeboten außer „Reste in den Papierkorb“ (Befund M-5.1) und, wenn das Original noch unter dem Arbeitsnamen liegt, „Original in die Sicherung“ (Gegenprüfung 18.2; liegt es schon in der Sicherung, nennt die Karte den Ort und „Abschließen“ geht nach Bestätigung). **Was ein „Rest“ ist, entscheidet die Inode (Prüfbefund M2-2):** eine Datei im Arbeitsordner gilt nur dann als Rest, wenn ihre Inode **gleich der W-Inode im Journal und ungleich O** ist. **Eine Datei mit der Inode O ist nie ein Rest** (im Swap-Modus nach dem Swap ist sie das Original und die einzige Sicherung), sie wird nur gemeldet („Original liegt unter …“); Test `tauschDritteKennungOriginalBleibt`.

| Letzte `absicht` | Befund im Dateisystem | Einordnung | Angebote |
|---|---|---|---|
| `arbeit`, kein `tausch` | Ziel hat die Kennung aus dem Journal | **nicht begonnen** (nur Arbeitsreste) | Reste (W, `W_exiftool_tmp`, `.args`, `.quelle`) in den **Papierkorb**; A entfernen, wenn leer |
| `arbeit`, kein `tausch`, `sicherung` ohne `tausch` (Kopie-Betriebsart) | Ziel wie im Journal; `S-tmp` oder **S** liegt da | **nicht begonnen**, aber S ist eine vollständige Nutzerdatei | S und Reste in den **Papierkorb** (nie `unlink`; Befund M-5.3) |
| `arbeit`, kein `tausch` | Ziel fehlt oder hat andere Kennung | **unklar** (jemand hat die Datei angefasst) | nichts anbieten außer „Reste in den Papierkorb“ |
| `tausch` (swap) | Ziel hat Inode von W | **getauscht** (`Z4`); Original liegt noch unter W-Name in A oder schon in S | „Eintrag nachtragen“ (`fertig`), „Original in die Sicherung verschieben“ (liegt es noch in A), **„Zurücktauschen“** (nur wenn der Zielname noch auf W zeigt und der Name W die Inode O hat); A aufräumen erst danach. **Nie** „W entfernen“. |
| `tausch.rueck` ohne `fertig` | Zielname hat Inode O, unter W die neue Datei | **zurückgetauscht**, Aufräumen fehlt | Eintrag nachtragen, neue Datei (unter W) in den Papierkorb |
| `tausch.rueck` ohne `fertig` | Zielname hat Inode von W, O unter dem Namen W | **Zurücktauschen nicht erfolgt** | wie `tausch` (swap) getauscht |
| `tausch` (swap) | Ziel hat Inode O, W noch da | **nicht getauscht** | Reste in den Papierkorb |
| `tausch` (swap) | Ziel fehlt | gibt es nicht (Swap lässt nie einen Namen leer) ⇒ **unklar** | Hinweis |
| `tausch` (ersetzen) | Ziel hat Inode von W (oder bei Volumes ohne dauerhafte IDs: Größe und mtime wie W) | **getauscht**; Sicherung S vorhanden | Eintrag nachtragen |
| `tausch` (ersetzen) | Ziel hat Kennung des Originals | **nicht getauscht** | Reste, überflüssige Sicherungskopie S in den Papierkorb |
| `tausch` (neu) | Ziel hat Inode von W | getauscht | Eintrag nachtragen |
| `tausch` (neu) | Ziel fehlt, W da | nicht getauscht | Reste in den Papierkorb |
| alle | Kennungen von Ziel **und** W unter denselben Merkmalen (Volume ohne dauerhafte IDs, gleiche Größe und mtime) | **unklar**, kein Raten | Hinweis |

**Ziel ersetzt oder weg (Nachtrag 22.12.2026):** Ist der Sicherungsname belegt, geht das Original an einen freien Ausweichort `<Lauf>-2` usw. (nie überschreiben). Liegt das Original weder im Arbeitsordner noch in der Sicherung, sagt die Karte das, und „Abschließen“ braucht eine Bestätigung (`ende` mit Grund `originalBestaetigt`).

**Reste ohne `fertig s=arbeit`** (Kennung von W fehlt im Journal): `CommanderPapierkorb.weglegen(erwartet:)` braucht eine Kennung. Festlegung (Befund M-5.4): die **aktuelle** Kennung der Datei lesen und anzeigen; **nur** wenn die Datei in einem Ordner `.ordnerwerk-tmp` liegt, ihr Name Präfix + UUID (+ `.args`/`.quelle`/`_exiftool_tmp`) trägt und der Pfad im Journal steht, geht sie mit dieser frisch gelesenen Kennung in den Papierkorb; sonst bleibt sie liegen und wird nur gemeldet.

ExifTool-Reste heißen `<W-Name>_exiftool_tmp`; der Wiederanlauf erkennt sie am Suffix und am Arbeitsordner (`istZwischenname` allein reicht nicht). Reste früherer Läufe: **nur Papierkorb**, nie `unlink`. Keine Einordnung führt zu automatischem Zurücktauschen.

---

## 10. Rückgängig (M3)

### 10.1 Stufen

1. **Stufe 1 (Original zurück).** Voraussetzungen je Datei: das Journal zeigt `fertig s=tausch`; die Sicherung existiert (Kennung gleich der im Journal; auf APFS ist es das Original selbst). **Suche (Befund M-9):** zuerst am Journal-Pfad; fehlt sie dort (Bildordner verschoben oder umbenannt), über Inode und Volume-UUID im Journal-Volume; liegt sie **im Papierkorb** (Lutz hat „Sicherungen löschen“ ausgeführt), bietet das Rückgängig „aus dem Papierkorb zurückholen“ (`CommanderPapierkorb.suchen/zurueckholen`), bevor es „nicht mehr möglich“ meldet; **das Ziel ist noch genau die von uns geschriebene Datei** (Inode, Größe, mtime, ctime wo verlässlich, SHA-256 bzw. Teil-Hash aus dem Journal; Volume-UUID). Dann:
   - *swap möglich*: `absicht` (`zurueckAbsicht s=tausch.zurueck`), `renameatx_np(S, Ziel, RENAME_SWAP)`; danach liegt unsere geschriebene Datei an S; sie geht in den **Papierkorb** (`weglegen`, Volume ohne Papierkorb: bleibt in S liegen, Bericht sagt es); `zurueckFertig`.
   - *kein Swap*: Arbeitskopie W′ aus S (`zwischendateiKopieren`, Prüfung gegen die Journal-Kennung von S), Rechte/Erstelldatum/Zeiten/ACL **aus dem Ziel, das gerade in den Papierkorb geht** (nicht aus S: S wurde in 7 schon dem Original angeglichen, die Quarantäne-Zeit bleibt umgeschrieben), `fsync`/`F_FULLFSYNC`; Ziel noch einmal gegen die Journal-Kennung prüfen (H3); Ablauf wie Commander 10.10 „ersetzt“: (1) W′ neben dem Ziel, (2) Ziel in den **Papierkorb** (`weglegen`, mit `absicht`), (3) W′ auf den Zielnamen mit `RENAME_EXCL`. Kein Schritt überschreibt; zwischen (2) und (3) bleibt jede Fassung erhalten.
   - Hat sich das Ziel seitdem geändert ⇒ Stufe 2 oder 3.
2. **Stufe 2 (nur die geschriebenen Felder zurück)**, wenn die Datei sich geändert hat, die geschriebenen Felder aber noch **genau** unsere Werte haben: aus dem Schnappschuss ein Plan mit den alten Werten, **mit Vorschau und Bestätigung**, derselben Pipeline wie Schreiben. **Nicht im Kern von 2.2.0** (Frage F4).
3. **Stufe 3: überspringen** mit Grund „Datei wurde seitdem geändert“.

Neue Begleitdateien: Rückgängig = die Datei in den Papierkorb (Kennung gleich der im Journal **nach** dem Swap), wenn unverändert (Identität und Hash), sonst Stufe 3. Rückgängig für ein Begleit-Update hat eine Sicherung und läuft wie Stufe 1.

### 10.2 Identität nach dem Schreiben

Das Journal enthält je Datei `extra.hash`: **SHA-256 der ganzen geschriebenen Datei** auf lokalen Volumes (aus dem Seitencache von W gerade gelesen, Abschnitt 4 Schritt 6.4), auf Netzlaufwerken der **Teil-Hash** (erste und letzte 4 MiB plus Größe) und `identitaet=teil`. ctime gilt nur auf Volumes, für die es gemessen ist (Abschnitt 17, bis dahin: APFS/HFS+ ja, SMB nein). Fehlt die ctime, sagt der Bericht „schwächere Prüfung (Netzlaufwerk)“.

### 10.3 Reihenfolge und Journal

Rückgängig arbeitet streng rückwärts je Datei, schreibt `zurueckAbsicht`/`zurueckFertig` in **dasselbe** Journal (Commander 10.15 O6); ein Eintrag mit `zurueckFertig` wird nie zweimal zurückgenommen. Ein Absturz mitten im Rückgängig hält das Journal offen (`hatEnde` zählt offene `zurueckAbsicht`), der Wiederanlauf ordnet nach der Tabelle 10.4 ein.

### 10.4 Wiederanlauf mitten im Rückgängig (Befund M-5.5)

| Letzte `zurueckAbsicht` | Befund | Einordnung | Angebote |
|---|---|---|---|
| `tausch.zurueck` (Swap-Weg) | Zielname hat die Inode der Sicherung S (Original), unsere Datei liegt noch unter S oder schon im Papierkorb | **zurückgetauscht** | Eintrag nachtragen; unsere Datei (unter S) in den Papierkorb |
| `tausch.zurueck` (Swap-Weg) | Zielname hat noch unsere Inode | **nicht begonnen** | nichts tun, Rückgängig kann wiederholt werden |
| `rueck.weglegen` (Kopie-Weg, Ziel in den Papierkorb) | Zielname fehlt, W′ liegt neben dem Ziel, unsere Datei im Papierkorb | **Fenster zwischen Schritt (2) und (3)** | „W′ auf den Zielnamen setzen“ (`RENAME_EXCL`) oder „aus dem Papierkorb zurückholen“; **nie** beides automatisch |
| `rueck.weglegen` | Zielname hat noch unsere Inode, W′ da | nicht begonnen | W′ in den Papierkorb |
| `rueck.weglegen`, `rueck.neben`, `tausch.zurueck` | Zielname hat eine **dritte** Kennung (weder unsere noch die der Sicherung) | **unklar** | Hinweis, nichts anbieten |

---

### 10.5 Nachtrag: Wiederanlauf, seltene Fälle (23.12.2026)

- Unsere Datei liegt am Ziel und das Original ist nirgends: Abschließen nur nach Bestätigung.
- Austausch nie geschehen und Datei fremd ersetzt: Die Karte nennt die bearbeitete Fassung. Fehlt die Datei ganz, wird diese Fassung nicht zum Weglegen angeboten.
- Nicht lesbare Orte werden genannt statt „nicht gefunden“. Ist der Arbeitsordner nicht lesbar und kann das Original dort liegen, ist „Abschließen“ gesperrt.
- Ausweichorte bis `<Lauf>-999`; ein nicht lesbarer Name gilt nicht als frei. Das Ziel einer früheren Verschiebung wird mit der damaligen Volume-Kennung aufgelöst.

### 10.6 Nachtrag: Rückgängig auf Volumes ohne Papierkorb (SMB u. a.)

Bisher: `.nein(.keinPapierkorb)`. Neu (Wunsch Lutz, 22.12.2026): Die geschriebene Fassung geht statt in den Papierkorb in einen **Ablageordner** neben der Datei. Nie gelöscht. Nach Opus-Prüfung (2 hoch, 4 mittel, 3 niedrig):

- **Wann:** `papierkorb != .ja && !nurLesen`. Schreibgeschützte Volumes bleiben gesperrt. Gilt nur für Rückgängig und seinen Wiederanlauf.
- **Ort:** `<Bildordner>/.ordnerwerk-sicherung/<Lauf>-zurueck/<Name>` (`<Lauf>` = Laufordner der Sicherung, bei neuer Begleitdatei eine UUID). „Belegt“ heißt: der **Dateiname** dort ist vergeben; dann `-zurueck-2` … `-20`. Alle belegt ⇒ Schritt scheitert. Ein vorhandener Ordner wird nur benutzt, wenn er ein echter Ordner und kein Link ist. Ordner mit 0700.
- **Schritt:** exklusiv umbenennen (bzw. prüfen-dann), Identität unmittelbar davor geprüft. Nach einem Fehler **Ziel und Ablage** lesen: „nichts geschehen“ nur, wenn am Ziel unsere Datei liegt und die Ablage leer ist, sonst stoppen.
- **Restrisiko:** Ohne `RENAME_EXCL` liegt zwischen Prüfung und Umbenennen ein winziges Fenster, in dem eine gleichzeitig von einem anderen Rechner angelegte Datei gleichen Namens ersetzt würde. Das Schreiben ersetzt auf solchen Volumes heute schon per einfachem Umbenennen; wird angenommen.
- **Journal:** `pfade["ablage"]` steht vor dem Verschieben in der Absicht `rueck.weglegen`; maßgeblich für den Wiederanlauf ist die letzte solche Absicht (über `ortVon` aufgelöst). Ist der Ort im letzten Moment belegt (EEXIST), scheitert der Schritt und kann wiederholt werden. Die Zwischendatei `W′` ist eine Kopie der Sicherung und wird beim Wegräumen ohne eigene Protokollzeile abgelegt. `rueck.einsetzen` bleibt vor `fertig rueck.weglegen`.
- **Sicherungssuche:** `sicherungSuchen` überspringt Ablageordner (`-zurueck`, `-zurueck-N`).
- **Gleich aussehende Dateien** (ohne dauerhafte IDs): „`W′` liegt am Ziel“ gilt nur, wenn `W′` nicht mehr am Nebennamen liegt.
- **Neu eingebundene Freigabe:** Ohne Volume-UUID speichert die Kennung zusätzlich die Quelle des Einhängens (`f_mntfromname` ohne Benutzername, Feld `freigabe`). Weicht `st_dev` ab, entscheidet diese Quelle am selben Pfad; sonst weiter „unklar“.
- **Aufräumen:** Leere Ablageordner nach Fehlschlag und Zurückholen entfernen, danach die Wurzel.
- **Swap-Weg** ohne Papierkorb: unverändert, unsere Fassung bleibt in der Sicherung; der Wiederanlauf lässt sie dort ebenfalls.
- **Texte:** Vorschau, Bericht, Stopp-Hinweise und Wiederanlauf-Knöpfe sagen „in den Sicherungsordner“ mit Pfad statt „Papierkorb“. Die Ablage zählt nicht in die Summe der Sicherungen (bekannte Grenze).

## 11. Bestätigung und Oberfläche (Finder-Stil, native SwiftUI)

1. **Token:** `MetadatenPlan.Bestaetigung` bekommt Inhalt (Umbau, Abschnitt 2: heute `struct Bestaetigung { fileprivate init() {} }` ohne Feld): **Plan-Hash** (Hash über je Datei Pfad-Rohbytes, Identität, Argumentzeilen, Betriebsart, Optionen) und `zuAendern`; entsteht nur über `bestaetigen(angezeigteAnzahl:)` (heute vorhanden). Die Ausführung rechnet den Hash neu und verweigert bei Abweichung; das Token ist **einmalig** (nach Beginn verbraucht). Ändert Lutz nach der Bestätigung Optionen, ist es ungültig.
2. **Bestätigungsblatt** (nach „Vorschau“, nie vorher): Zahl der zu ändernden Dateien, Gesamtgröße, Volume („Laufwerk: … , Netzwerk“), Anzahl Begleitdateien, Anzahl Warnungen, Satz „Das Original bleibt als Sicherung in `.ordnerwerk-sicherung` neben der Datei und belegt danach rund X GB. Sicherungen werden nie automatisch gelöscht.“ und, wenn zutreffend, „Dateien mit vorhandener Begleitdatei werden übersprungen“ Knöpfe **„Abbrechen“** und **„Schreiben“**; **Enter wählt „Abbrechen“, sobald die Vorschau Warnungen hat**, bei sauberer Vorschau „Schreiben“ (nicht rot, Rückgängig vorhanden). Enter/Leertaste werden in den ersten **400 ms** und bei Tastenwiederholung ignoriert (Commander 10.9).
3. **Fortschritt:** „Datei n von N“, aktueller Name, Balken, Knopf „Abbrechen“ (Text wechselt zu „wird nach dieser Datei wirksam“), ⌘Q-Rückfrage über `CommanderLaufRegister`.
4. **Bericht:** Tabelle Datei · Ergebnis (geändert, unverändert, übersprungen mit Grund, fehlgeschlagen mit Grund), Zähler oben, Hinweis „Quarantäne-Zeitstempel erneuert (n)“, „Attribute nicht gesetzt (n)“, Hinweis auf Fotos (ignoriert Begleitdateien). **Keine** Aussage „auf Platte geprüft“. Knöpfe: „Rückgängig …“ (ganzer Lauf, mit Vorschau der betroffenen Dateien), „Sicherung im Finder zeigen“.
5. Einstellungen → Metadaten: Änderungsdatum *aktualisieren* (Standard)/*beibehalten* (mit Warnung), Prüfstufe, „Immer nur Begleitdatei“, Sicherungen (Summe, ab 20 GB Hinweis, Löschen in den Papierkorb).
6. Alle Texte in fünf Sprachen; ExifTool-Meldungen bleiben Englisch („Meldung von ExifTool“).

---

## 12. Tests

Jeder Teilblock ist erst fertig, wenn seine Tests grün sind. Tests arbeiten in temporären Ordnern, räumen `uchg` und ACL immer auf (`chflags nouchg`, `chmod -N`), erzeugen alle Bilder zur Laufzeit mit erfundenen Werten („Testkamera A“, „Müller“, „Łódź“), und löschen alles am Ende (Plattenplatz!). Echtes ExifTool aus `Vendor/exiftool` für „Mess“-Tests; die Pipeline-Tests nutzen zusätzlich ein **Test-Werkzeug** (`MetadatenWerkzeug`-Doppel, liefert eingestellte Ausgaben und Wirkungen) und das Kill-Punkt-Dateisystem (`TestDS` aus `CommanderSTestHilfe`, erweitert um die neuen Methoden).

### 12.1 Muss-Tests aus 13.2 Block 5 (Hauptentwurf) und 17.5

| Muss-Test | Test (Teilblock) |
|---|---|
| Bild-Hash gleich | `hashGleichJPEGTIFFPNG`, 16 Bit, mehrseitig (5a, Mess) |
| alle anderen Felder gleich, Positivliste | `restFelderGleichBisAufPositivliste`, `zusaetzlicherSchluesselIstFehler` (5a) |
| Original bis zum Austausch unverändert, auch bei Abbruch | `originalByteGleichBisAustausch` (Hash, Inode, xattr, ctime vor/nach, bei Abbruch an jeder Stelle bis 9.1) (5b) |
| fehlgeschlagene Datei hinterlässt keine Zwischendatei | `keineReste` je Fehlerart (5b) |
| Journal-Wiederanlauf | `WiederanlaufTabelle` (jede Zeile aus 9.3) (5c) |
| Rückgängig aller Stufen | `rueckgaengigSwap`, `rueckgaengigKopie`, `rueckgaengigGeaendert→Stufe3`, (Stufe 2 nach F4) (5e) |
| Erstelldatum, Tags, Etiketten, Quarantäne bleiben | `attributeNachAustausch` (Klon: Quarantäne byte-gleich; Kopie: Flags `0083` gleich, Zeitstempel neu, dokumentiert) (5b) |
| Zeitstempel je Einstellung | `zeitAktualisieren`, `zeitBeibehalten` (mtime ns, Erstelldatum bleibt) (5b) |
| schreibgeschützt, `uchg`, zu wenig Platz, Datei verändert → übersprungen mit Grund | `vorabpruefung.*` (5a/5b) |
| Begleitdatei ergänzt statt ersetzt | `begleitdateiFremdeBleiben` (5d) |
| Notbremse | `dreiFehlerHintereinander`, `ENOSPC`, `journalNichtSchreibbar` (5b) |
| kein `_original`, kein `-overwrite_original` | **T-A3** `argumentliste` (Abschnitt 5.4), `keinOriginalImOrdner` (5a) |
| IIM mit `CodedCharacterSet=UTF8` | `iimUTF8`, `iimLatin1Umkodieren`, `iimOhneTagWennKeinFeld` (PNG-Fall M9) (5a) |
| 17.5 (1) Warnung ⇒ fehlgeschlagen | `warnungIstFehler` (ungültig, zu lang, unbekannt, Format kennt Tag nicht) (5a) |
| (2) Datei zwischen Schreiben und Austausch geändert | `geaendertZwischenSchreibenUndAustausch` (Hook im Test-Werkzeug) (5b) |
| (3) `F_FULLFSYNC` vor `rename` | `syncReihenfolge` über die Schnittstelle (W, S, Journal, dann Austausch, dann Ordner) (5b) |
| (4) Symlink, Hardlink, Alias | `verknuepfungUebersprungen` (5a) |
| (5) `0700`, Präfix, `unlink`-Bedingungen, Papierkorb für Reste | `arbeitsordnerRechte`, `unlinkNurEigene`, `resteInPapierkorb` (5b/5c) |
| (6) Wiederanlauf an jedem Punkt | `killPunkt.*` (Abschnitt 12.3) (5c) |
| (7) Rückgängig bei „beibehalten“ und Sicherung auf anderem Volume | `rueckgaengigBeibehalten`, `rueckgaengigAndersVolumeImage` (5e) |
| (8) Zeitgrenze, beendeter Prozess | `zeitgrenzeBeendetProzess`, `fortschrittVerlaengert` (5a) |
| (9) IIM-Kürzung an Zeichengrenze | bereits Block 4; plus Mess-Test mit ExifTool (5a) |
| (10) Prüfung (c) gegen Positivliste | siehe oben |
| (11) ACL „deny delete“ → übersprungen, Zwischendatei weg | `aclDenyDeleteAmOriginal` (5b) |
| (12) `-o` mit vorhandenem Ziel | entfällt als Pipeline-Test (kein `-o` mehr); bleibt als Mess-Test, dass ExifTool nie ein Nutzerziel bekommt (T-A3) |
| (13) private Datei `0600` | `privateDateiNieOffen` (Original `0600` ⇒ Ergebnis `0600`; W ist nie weiter offen als das Original, auch nicht kurzzeitig: Klon und Kopie starten mit `0600`, `fchmod` auf den Modus des Originals erst in 6.1) (5b) |
| (14) NFD-Namen, Sonderzeichen | `pfadNFDLeerzeichen` (ExifTool sieht nur ASCII-Namen) (5b) |

### 12.2 Tests je Befund

| Befund | Test |
|---|---|
| H1 `fsync` | `syncReihenfolge` (oben), Bericht ohne „auf Platte geprüft“ (Textprüfung) |
| H2 Warnungen | `warnungIstFehler`, `zusammenfassungsZeile`, `exit1NothingToDo`, `stdoutZusaetzlicheZeile`, **T-A4** `ohneMOption` |
| H3 Zeitfenster | `geaendertZwischenSchreibenUndAustausch`, `geaendertImSwapFenster` (Swap mit anschließender Prüfung, Zurücktauschen) |
| H4 Journal/Wiederanlauf | `killPunkt.*`, `journalNichtSchreibbarKeinAustausch`, `absichtVorAustausch` (fest, `F_FULLFSYNC`), Wiederanlauf entscheidet über die Inode |
| H5 Symlink/Hardlink | `symlinkHardlinkAliasUebersprungen` |
| H6 `0700`, Rechte | `arbeitsordner0700`, `aclErstVorDemAustausch` |
| M1 Sicherung nicht abschaltbar, kein Weg „ohne Sicherung“ | `sicherungImmerVorhanden`, `platzfehlerUebersprungenNieOhneSicherung` |
| M2 Sicherung nach der Prüfung, am Volume der Datei | `sicherungNebenDerDatei`, `swapSicherungIstOriginalInode` |
| M3 Rückgängig-Identität | `rueckgaengigIdentitaetCtimeInodeHash`, `rueckgaengigZwischendatei` |
| M4 Zeitgrenze nach Größe | `zeitgrenzeFormel`, `fortschrittVerlaengert` |
| M5 Wiederverwendung | Commander-Tests laufen im Diff-Check mit (nichts Bestehendes rot) |
| M6 Alpha-3 | bereits Block 4 |
| M7 Listen | `listeErsetzen` (Mess-Test, echtes ExifTool; Alt `a, a, b`, Neu `N1, N2` ⇒ exakt), `listeMitSonderzeichen` (`Rodinal 1+50`, `-minus`, `@at`, `=eq`, Anführungszeichen, `, `, `\|`), `listeLeeren` |
| M8 IIM-Kürzung | Block 4 + Mess-Test |
| M9 Positivliste | `positivlisteJPEG/TIFF/PNG` |
| M10 Lesen vieler Dateien | Block 2 |

### 12.2a Tests je Prüfbefund (Opus-Prüfung Runde 1)

| Befund | Test (Teilblock) |
|---|---|
| H-A | `neueBegleitdateiIstXMP` (Minimal-Paket ⇒ `FileType XMP`; 0 Byte ⇒ EXV als Gegenprobe im Mess-Test), `begleitdateiRahmenNurPlanfelder` (5b) |
| H-B | `rechteBleiben` (0644, 0664, 0600, 0640; Klon und Kopie; auch Gruppe), `fremderBesitzerUebersprungen`, `fchmodFehlerVerwirftDatei` (5b) |
| H-C | `fehlerNachSwapVerliertNichts` (Fehlerinjektion an genau diesem `umbenennen`: `EACCES`, `ENOSPC`, `EEXIST`, `EXDEV`), `verwerfenNachSwapVerboten`, `zurueckgetauschtKillPunkt` (Absturz vor/nach `absicht tausch.rueck` und nach dem Rück-Swap), `zurueckSwapScheitertAuchLaufStoppt` (5b) |
| H-D | `typPositivJPEGTIFFPNGXMP`, `bildGroesseGleich`, `neueDateiNurPlanfelder` (5a/5b) |
| M-1 | `hartlinkAlsArbeitsnameAbgelehnt`, `argumentlisteNurPraefixNamen` (T-A3), `sicherungBelegtPlatzNachLauf` (Plan nennt X GB) (5a/5b) |
| M-2 | `vorbestehendeWarnungNurMitHash` (Schalter aus ⇒ jede Warnung Fehler), `offsetTagsNurMitHash`, `focalLengthAenderungIstFehler`, `exiftoolWarningNeuIstFehler` (5a) |
| M-3 | `abbruchBeendetProzess`, `fortschrittVerlaengertFrist` (5a) |
| M-4 | `smbOrdnerOhne0700` (Test-Volume-Doppel) (5b) |
| M-5 | `tauschDritteKennungUnklar`, `kopieSicherungOhneTauschImPapierkorb`, `resteOhneKennungNurMitFrischerKennung`, `rueckgaengigWiederanlauf.*` (Tabelle 10.4) (5c/5e) |
| M-6 | `wrapperDelegiertAlleMethoden` (jeder Typ, der `CommanderDateisystem` erfüllt, im Quelltext und in den Tests; keine Standardimplementierung), `sperreIstDieDesCommanders`, `bestaetigungNurUeberBestaetigen`, `planTraegtRohbytes` (5a) |
| M-7 | `begleitdateiVorhandenWirdUebersprungen` (alle drei Namensformen) (5a), danach `begleitdateiFremdeBleiben` (5d) |
| M-8 | `aenderungOhneGroesseOderZeitLiegtInSicherung` (Restrisiko: Datei in S enthält die Änderung) (5b) |
| M-9 | `rueckgaengigSicherungVerschoben` (Inode-Suche), `rueckgaengigSicherungImPapierkorb` (zurückholen), `rueckgaengigCtimeNachSwap` (5e) |
| N-1/N-4 | `wertGetrimmt`, `wertMitBackslash`, `wertMitLeerzeichenAmRand`, `wertMitSteuerzeichen` (5a) |
| Mess-Test | `ctimeNachKlonUnveraendert`, `listeErsetzenMitAltliste` (mit Alt `a, a, b`: ein Lauf `=` + `+=` ergibt Alt + Neu = **Gegenprobe**, `-sep` ersetzt) (5a) |

### 12.3 Kill-Punkt-Tests

Die Pipeline ruft **jede verändernde Operation** über `CommanderDateisystem` bzw. die neuen Methoden (`tauschen`, Attribute, `zeitenSetzen`) auf. Das Test-Dateisystem lässt nacheinander **vor und nach jedem Aufruf** `SimulierterAbsturz` werfen (Betriebsarten `swap`, `ersetzen`, `neu`, Klon-/Kopie-Fall). Nach jedem Punkt gilt die **Invariante:** *der Inhalt des Originals existiert mindestens einmal (am Zielnamen, als Arbeits-/Sicherungsdatei oder im Papierkorb) und das Original wird nirgends durch eine unvollständige Datei ersetzt*; der Wiederanlauf ordnet den Zustand nach Tabelle 9.3 richtig ein und bietet nur das Erlaubte an. Zusätzlich je ein Absturz **im ExifTool-Lauf** (Prozess getötet; Rest `_exiftool_tmp`), **vor und nach `absicht s=sicherung`**, **vor und nach `absicht s=tausch.rueck`** und je ein **injizierter Fehler** (statt Absturz) an jedem `umbenennen` nach dem Swap (H-C).

### 12.4 Messungen, die vor oder in 5a nachzuholen sind

(a) Quelle = Ziel bei `-tagsFromFile` (6.3) oder die Zwei-Datei-Lösung festschreiben; (b) `F_FULLFSYNC`-Dauer und Gesamtlauf mit 2000 kleinen Dateien (Abschätzung der Dauer für Lutz); (c) ctime auf SMB (nach Rename, nach Schreiben; siehe auch (g)); (d) Quarantäne auf Klon vs. Kopie unter einer **signierten** Ordnerwerk-Fassung (gemessen wurde mit ad-hoc-Werkzeugen, das Verhalten des Kernels hängt aber nicht an der Signatur, erwartet gleich); (e) Positivliste an echten Scans (F7); (f) Wegwerf-Disk-Images: HFS+ und exFAT für die Kopie-Betriebsart (die Fähigkeiten sind gemessen, die Pipeline darauf noch nicht); (g) **SMB (Test-Share)**: Modusbits des Arbeitsordners, ctime nach Rename, `renameat` über eine offene Datei (Synology/Samba); (h) exFAT: `._`-Dateien beim Austausch.

---

## 13. Was sich in bestehendem Code ändert (Sammelliste für 5a)

- `MetadatenPlan.swift`: Listenform (6.2), Identität je Datei, Plan-Hash und Token mit Inhalt, Doppelte-Ziele-Regel, Vorabprüfungen 2/4/5/6/7 aus Abschnitt 7, Begleitdatei-Basiswerte (5d), `zusatzPlatz` je Volume.
- `ExifToolProzess.swift`: Arbeitsordner (cwd), `fortschritt`- und **`abbruch`-Rückruf**, neu planbare Zeitwache (alles mit Standardwerten); neue Funktion für die Schreib-Auswertung.
- `MetadatenPlan.swift` zusätzlich: `MetadatenPlaner.gleich(…)` von `private` auf `internal`; `Bestaetigung` mit `planHash` (Umbau); Rohbytes-Pfad je Plan-Datei; Werte getrimmt (6.1).
- Alle Typen, die `CommanderDateisystem` erfüllen (Quelltext **und** Tests), erhalten die neuen Pflichtmethoden; Commander-Verhalten bleibt unverändert, die Commander-Tests laufen im Diff-Check mit.
- `CommanderJournal.swift` (additiv `extra`), `CommanderVolume.swift` (additiv `renameSwap`, `klonen`), `CommanderDateisystem.swift` (additiv `tauschen`, `attributeUebertragen(zeiten:)`, `erstelldatumSetzen`, `zeitenSetzen`), `CommanderSTestHilfe.swift` (Test-Doppel `TestDS`, Kill-Punkte und Fehlerinjektion je Methode), `AktionsSperre.swift` unverändert (Aufruf mit `Commander.Journal.standardOrdner`).
- `OrdnerwerkApp.swift`: nur Anmeldung beim `CommanderLaufRegister` (keine Änderung der Logik).
- Hauptentwurf: Abschnitt 18.z „Block 5 gebaut“ nach dem Bau; **jetzt** in Abschnitt 9 ein Verweis auf diesen Entwurf und in 17.1 H2/H6 ein Hinweis auf die geänderte Betriebsart (Nachtrag nach Opus-Prüfung, nicht vorher).

---

## 14. Grenzen (bewusst nicht Teil von Block 5)

Kein Schreiben in MakerNotes, GPS, Seriennummern; kein BigTIFF, HEIC, WebP, PSD, PDF, Video; keine Symlinks/Hardlinks/Aliasse; kein „Ohne Sicherung ersetzen“; kein automatisches Löschen von Sicherungen; keine Finder-Tags als Stichwörter; keine Synchronisation mit Fotos/Lightroom; Mehrzeilige Werte, Tabelle für Einzelwerte und Titelmuster (Block 6).

---

## 15. Teilblöcke, Risiko, Prüfer

| Teilblock | Inhalt | Risiko | Prüfung |
|---|---|---|---|
| **5a Fundament ohne Nutzerdatei** | Plan-Änderungen (Listenform, Identität, Token, Doppelziele, Vorabprüfungen); Schreibaufruf (Argumentdatei, Prozess mit cwd, Auswertung stdout/stderr, Zeitgrenze mit Fortschritt); Prüfung (Vorher/Nachher, Positivliste, Hash); Mess-Tests; Messungen 12.4 (a), (b), (e) | mittel–hoch | Opus-Entwurfsprüfung vorab; Diff-Prüfung gemeinsam nach 5b |
| **5b Austausch, Journal, Sicherung** | Arbeitsordner, Arbeitskopie (Klon/Kopie), Rechte/Attribute (6.1), Sicherung (Swap/Kopie), Zustandsautomat und Austausch (Z0 bis Z6), Journal-Zeilen, fsync-Reihenfolge, Aktionssperre, Notbremse, Abbruch, neue Begleitdatei (Betriebsart `neu`); **Kill-Punkt- und Fehlerinjektions-Tests der ganzen Kette samt Entscheidungstabelle 9.3 als Test** (die Invariante „Original existiert mindestens einmal“ gilt ab dem ersten Austausch); **schreibt zum ersten Mal Nutzerdateien, aber nur hinter dem Schalter `schreibenFreigegeben` (aus; nur Tests und ein Entwickler-Schalter), bis 5c grün ist** | **hoch** | gemeinsam mit 5c: **Opus `/code-review high` Zwischenprüfung** (Frage F2) |
| **5c Wiederanlauf** | `MetadatenWiederanlauf` (Tabelle 9.3 als Code, Oberfläche), Angebote (Reste in Papierkorb, nachtragen, Original in Sicherung verschieben, zurücktauschen), Start-Hinweis „Unterbrochener Lauf“, Sperre eines neuen Laufs bei offenem Befund; **`schreibenFreigegeben` ist eine Konstante im Quelltext, die erst mit einem eigenen, geprüften Commit nach der Opus-Zwischenprüfung auf `true` geht** (Prüfbefund N2-2); die Sperre sitzt in `MetadatenLauf.start` (unterste Schicht, nicht in der Oberfläche), Test `schreibenFreigegebenAusImRelease`, bis die Freigabe beschlossen ist | hoch | Opus-Zwischenprüfung zusammen mit 5b, dann Fable (mit Block) |
| **5d Begleitdatei** | Plan liest vorhandene `.xmp` (Basiswerte für „alt“ und Listen), Update-Betriebsart `aendern` auf `.xmp`, Fremdeinträge bleiben, alle drei Namensformen, RAW-Vorschau mit Hinweis Fotos. **Bis 5d fertig ist, wird ein Ziel mit vorhandener Begleitdatei übersprungen (7 Nr. 14); eine Veröffentlichung vor 5d ist ausgeschlossen** | mittel–hoch | Fable (mit Block) |
| **5e Rückgängig** | Stufe 1 (Swap und Kopie), Stufe 3, Begleitdateien; Stufe 2 nach F4 | hoch | Fable (mit Block) |
| **5f Oberfläche** | Bestätigungsblatt, Fortschritt, Bericht, ⌘Q, Einstellungen (Zeitstempel, Prüfstufe, Immer-Begleitdatei, Sicherungen), fünf Sprachen, Tastenregeln | mittel | Opus-Prüfung der Oberfläche leicht; Fable am Ende gesamt |

**Reihenfolge:** 5a → 5b → 5c → **Opus-Zwischenprüfung über 5b und 5c zusammen** → 5d → 5e → 5f → **Fable über den Gesamtdiff 5a bis 5f** (einmal je Block, wie von Lutz am 10.11.2026 festgelegt). Zweite Fable-Runde nur bei Befunden mit Risiko mittel oder höher. Fable prüft insbesondere: Austauschreihenfolge und Sicherung auf allen Volumes, Swap-Rückkehr bei Änderung im Fenster, Rückgängig, Umkodieren des IIM-Blocks, Stellen, an denen Metadaten-Texte in Journal, Protokoll und Meldungen gelangen, Prozessstart (keine Shell, kein Nutzerpfad als Argument), Wiederanlauf. Gibt es im Konto kein Fable: Opus `/code-review max`.
**Veröffentlichung:** erst nach Fable, **den Messungen an echten Scans (F7, harte Voraussetzung, Befund M-2)** und den manuellen Prüfungen aus 12.4 (c), (f), (g) sowie einem Handtest mit einem echten Scan (Kopie). Version **2.2.0** (Lutz setzt sie), Tag und Update-Signatur wie in `CLAUDE.md`.

---

## 16. Fragen an Lutz (jede mit Empfehlung)

**Entschieden von Lutz am 22.12.2026: alle Empfehlungen F1 bis F7 übernommen, Block 5 wird gebaut (Teilblöcke 5a bis 5f, Reihenfolge Abschnitt 15).** Zu F7: Die echten Scans stellt Lutz bereit, bevor 5a die Positivliste misst; bis dahin gilt „Schalter für vorbestehende Warnungen aus“, jede Warnung ist ein Fehler. Die Fragen folgen samt Empfehlung als Begründung.

**F1. Mehrzeilige Werte (Beschreibung mit Zeilenumbruch).** Der Weg `-TAG<=Datei` funktioniert (gemessen). Soll er schon in 2.2.0 hinein, oder bleiben Umbrüche vorerst Leerzeichen (wie in Block 4, mit Warnung in der Vorschau)?
*Empfehlung:* **bei Leerzeichen bleiben** und mehrzeilig als eigenen kleinen Block danach bauen; der Plan, die Längengrenzen und die Vorschau müssten dafür geändert werden, und wie Fotos und Lightroom Umbrüche in EXIF/IIM zeigen, ist nicht gemessen.

**F2. Opus-Zwischenprüfung nach 5b und 5c zusammen?** 5b ist der Teil, der zum ersten Mal Originale austauscht, und die Datenverlust-Invariante ist erst mit dem Wiederanlauf (5c) prüfbar; spätere Teile bauen darauf. Eine zusätzliche Opus-Runde (`/code-review high`) vor 5d kostet eine Sitzung, fängt Fehler im Fundament früh (wie von Commander E3 diskutiert, dort verneint).
*Empfehlung:* **ja, über 5b und 5c zusammen** (hier schreibt der Baustein erstmals in Nutzerdateien, und die Fable-Prüfung kommt erst am Ende; Opus-Prüfung Runde 1 stimmt zu).

**F3. „Nur Metadaten sichern“ (Ausnahme E1).** Wenn der Platz für die Sicherung fehlt, wird die Datei **übersprungen** (Standard, nie ohne Sicherung). Soll es zusätzlich die Wahl „Ohne Original-Sicherung, nur alte Metadaten merken“ geben (je Lauf bestätigt, nie Standard)?
*Empfehlung:* **nicht bauen.** Auf APFS kostet die Sicherung **während** des Laufs keinen Platz (das Original selbst), danach belegt sie ihn dauerhaft (8.1), auf dem NAS genügt „freier Platz auf dem NAS“; die Option widerspricht dem Grundsatz „nichts geht verloren“ und wird kaum gebraucht.

**F4. Rückgängig Stufe 2 (nur die geschriebenen Felder zurückschreiben), wenn die Datei seitdem verändert wurde.** In 2.2.0 nur Stufe 1 (Original zurück, wenn die Datei noch unsere ist) und Stufe 3 (überspringen, mit Grund)?
*Empfehlung:* **ja, Stufe 2 später** (eigener Teilblock nach dem Release 2.2.0): Sie braucht den Schnappschuss mit Metadaten-Texten und noch einmal Vorschau und Bestätigung; Stufe 1 deckt „gleich nach dem Lauf rückgängig“.

**F5. Prüfstufe auf dem NAS.** *Gründlich* (Bild-Hash vorher/nachher, liest die Datei zusätzlich zweimal) als Standard für lokale Laufwerke, *Schnell* (kein Bild-Hash) als Standard für Netzlaufwerke, in den Einstellungen änderbar?
*Empfehlung:* **ja, so**. Der Hash fängt Fehler in den Bilddaten; bei 5 GB über SMB kostet er Minuten, die übrigen Prüfungen (Felder, Größe, Planwerte) bleiben auch in *Schnell*. **Auflage:** Bei Dateien mit vorbestehender Warnung oder verschobenen Offset-Tags ist der Hash auch in *Schnell* Pflicht (5.1).

**F6. Begleitdatei-Basiswerte.** Liegt schon eine `Name.xmp` neben dem RAW (z. B. von Lightroom), liest der Plan die **Begleitdatei** (für „alt → neu“ und für Listen), sonst die Werte aus der Bilddatei. Ist das richtig?
*Empfehlung:* **ja**; sonst würde „Stichworte hinzufügen“ Einträge aus der RAW-Datei in die Begleitdatei kopieren, die Lightroom dort bewusst nicht hat. **Bis 5d fertig ist:** ein Ziel mit vorhandener Begleitdatei wird übersprungen (7 Nr. 14).

**F7. Echte Scans für die Messung.** Für die Positivliste (Abschnitt 5.3) und die erste Prüfung brauche ich **drei bis fünf echte Scans von Lutz als Kopien** (TIFF aus dem Scanner, ein JPEG, falls vorhanden ein DNG/RAW), nur lokal in einem Wegwerf-Ordner, nichts davon ins Repository, ausgegeben werden nur die **Namen** der Felder, die sich ändern, nie Werte. Darf der Bau (5a) damit messen? Alternativ messe ich nur an erfundenen Bildern, und jede Datei, bei der ExifTool irgendeine Warnung ausgibt oder ein unbekanntes Feld sich ändert, wird **übersprungen** (sicher, aber evtl. mehr „fehlgeschlagen“ bei echten Scans).
*Empfehlung:* **ja, Kopien bereitstellen** (ein Handtest vor dem Release ist ohnehin nötig). **Hart nötig für die Veröffentlichung, nicht nur für bessere Messung** (Prüfung Runde 1, M-2). Wichtig dabei: auch Dateien mit **bereits vorhandenen ExifTool-Warnungen** (Scanner-TIFF, ältere Kamera-JPEG), weil dort die meisten Fehlalarme entstehen.

---

## 17. Was gemessen wurde und was nicht

**Gemessen** (ExifTool 13.69, APFS-Wegwerf-Ordner, erfundene Bilder): alle Zeilen in Abschnitt 1 außer den unten genannten; zusätzlich **Fähigkeiten** (`ATTR_VOL_CAPABILITIES`: Swap, `RENAME_EXCL`, Klon, dauerhafte IDs, ACL, xattr, `F_FULLFSYNC`) auf **APFS, HFS+ (Image), exFAT (Image)** und, **nur lesend**, auf eingehängten **SMB**-Freigaben (auf diesen wurde nichts geschrieben); `renamex_np`-Swap, `clonefile`, `setxattr`, `setattrlist(CRTIME)`, `F_FULLFSYNC` auf APFS, HFS+, exFAT. Die Wegwerf-Images und Dateien sind entfernt. **Zusätzlich in Prüfrunde 1 gemessen** (Opus-Sitzung und Wiederholung hier, erfundene Bilder, danach entfernt): leere Arbeitskopie ⇒ `FileType EXV`, Minimal-XMP-Paket ⇒ `XMP` (H-A); Listen-Verhalten in sieben Aufbauten (M3-a); `ctime` nach `clonefile` unverändert; Trimmen von Randleerzeichen und Backslash am Wertende (N-1).

**Nicht gemessen** (und warum es das Ergebnis betreffen kann):
1. **SMB/NAS überhaupt** (nur Fähigkeiten gelesen): ctime-Verhalten, `rename`-Atomarität des Servers, `fcopyfile` mit Attributen, Dauer von `F_FULLFSYNC`, Zeitgrenzen-Formel 8.3, Verhalten bei Verbindungsabbruch. Die Formeln sind Schätzungen; 5b misst vor dem Bau der Netz-Betriebsart auf einem Test-Share.
2. **exFAT/HFS+ als Pipeline** (Kopie-Betriebsart): nur Fähigkeiten gemessen. exFAT speichert erweiterte Attribute laut Kernel als `._`-Dateien; das Verhalten beim Austausch ist nicht geprüft.
3. **Echte Kamera- und Scanner-Dateien** (MakerNotes, Vorschaubilder, ICC, Mehrseiten, große Dateien >1 GB): die Positivliste M9, ExifTool-Warnungen und Zeiten stammen von winzigen erfundenen Bildern (und einer 288-MB-Graudatei). F7.
4. **Programme, die die Felder lesen** (Fotos, Lightroom, Capture One, Finder): M6 und M5 (Jahr-only) bleiben offen; sie betreffen nicht die Pipeline, sondern die Feldwahl (Hauptentwurf 5/6).
5. **Nextcloud-Client und Spiegeln** mit den versteckten Ordnern `.ordnerwerk-tmp` und `.ordnerwerk-sicherung` (N9).
6. **Signierte App:** gemessen wurde mit Werkzeugen ohne Signatur. Das Quarantäne-Verhalten (`setxattr` schreibt um) und Klon/ACL sind Kernel-Verhalten; ein Test mit der gebauten App steht in 12.4 (d).
7. **`ExifTool -tagsFromFile` mit Quelle = Ziel** für das Umkodieren (6.3): nur die Zwei-Datei-Variante ist gemessen.
8. **iCloud-Platzhalter** (`SF_DATALESS`) und `SF_RESTRICTED`: nur Logik (Flags), kein echtes Objekt.
9. **Last:** 2000 Dateien Gesamtlauf (Dauer, Journalgröße); Messung 12.4 (b).
10. **Modusbits und `st_uid` auf SMB/exFAT** (Prüfbefund M-4): die Festlegung „`0700`-Prüfung entfällt dort“ beruht auf der Erwartung, nicht auf einer Messung; Messung 12.4 (g).
11. **Warnungen und Offset-Tags echter Dateien** (M-2): Schalter für vorbestehende Warnungen bleibt aus, bis F7 gemessen ist.
12. **Verhalten der Fremdprogramme** auf `Name.xmp` neben RAW (Lightroom, Capture One) und auf eine EXV-Fehldatei: nicht nötig, weil EXV nun ausgeschlossen ist (H-A).

---

## 18. Ergebnis der Opus-Prüfung Runde 1 (22.12.2026): Befund → Fundstelle

Alle Korrekturen stehen im Text oben; diese Tabelle dient dem Nachprüfen. Runde 2 prüft, ob die Fundstellen die Befunde wirklich schließen.

| Befund | Risiko | Fundstelle | Kern der Korrektur |
|---|---|---|---|
| H-A Begleitdatei im falschen Format | hoch | 0 Nr. 5, 1 (XMP-a), 4 Schritt 2.3 und 3, 5.2 Nr. 5, 12.2a | Minimal-XMP-Paket statt 0 Byte (gemessen), `FileType` positiv `XMP` |
| H-B Rechte/Besitzer beim Klon | hoch | 0 Nr. 2, 1 (M4-a), 2, 4 Schritt 6.1/6.3 und 7, 7 Nr. 13, 12.2a | `fchmod`/`fchown` ausdrücklich, fremder Besitzer ⇒ überspringen, `fchmod`-Fehler verwirft |
| H-C Fehler nach dem Swap | hoch | 0 Nr. 9, 4 Zustandstabelle, 9.2, X, 9.1 (`tausch.rueck`), 9.3, 12.2a, 12.3 | Zustandsautomat; nach dem Swap nie Verwerfen, nur verschieben, zurücktauschen oder stoppen |
| H-D Typprüfung positiv | hoch | 5.2 Nr. 5, 4 Schritt 3, 12.2a | erwarteter Typ aus dem Plan, `ImageSize`, neue Datei nur Planfelder |
| M-1 `-overwrite_original_in_place` | mittel | 4 Schritt 2.4, 5.4, 8.1, 12.2a | Entscheidung bleibt; Laufzeitschutz (`nlink`, Präfix, Inode), Platz nach dem Lauf |
| M-2 Positivliste/echte Dateien | mittel | 5.1, 5.2, 8.5, F5, F7 | Schalter für vorbestehende Warnungen (aus), Offset-Tags nur mit Hash, F7 hart |
| M-3 `ExifToolProzess` Abbruch | mittel | 2, 8.4, 13 | `abbruch`-Rückruf, neu planbare Wache |
| M-4 SMB-Modi | mittel | 4 Schritt 2.2, 7 Nr. 11, 12.4 (g) | `0700`-Prüfung entfällt auf `smbfs`/`exfat`/`msdos` |
| M-5 Wiederanlauf-Lücken | mittel | 9.1, 9.3, 10.4 | `s=sicherung`, `tausch.rueck`, dritte Kennung ⇒ unklar, Reste ohne Kennung, Rückgängig-Tabelle |
| M-6 Wiederverwendung gegen den Code | mittel | 2, 13, 12.2a | `gleich` sichtbar, `Bestaetigung` Umbau, Rohbytes im Plan, keine Standardimplementierung, `umgebung:`, Sperre mit Commander-Ordner |
| M-7 Begleitdatei vor 5d | mittel | 7 Nr. 14, 15, F6 | vorhandene Begleitdatei ⇒ überspringen bis 5d; drei Namensformen |
| M-8 Mikrofenster beim Swap | mittel | 9.2 (Restrisiko), 12.2a | im Bericht genannt, Änderung bleibt in S, Rückgängig sichert sie |
| M-9 Rückgängig | mittel | 10.1, 10.2, 8.2, 9.1 | Inode-Suche, Papierkorb zurückholen, ctime nach dem Swap |
| N-1…N-7 | niedrig | 6.1, 4 Schritt 9.3, 5.2 Nr. 6, 12.2a | Trimmen, `F_FULLFSYNC` P und Sicherungsordner, `ExifTool:Warning` vergleichen, Steuerzeichen-Test |
| Teilblöcke | – | 15 | 5b hinter Schalter bis 5c grün; Opus-Zwischenprüfung über 5b+5c; 5d vor jedem Release |
| **Runde 2:** M2-1 ACL zu früh | mittel | 4 Schritt 6.1, 7, 8b, 7 Nr. 15 | ACL erst unmittelbar vor 9.1, vorher `chmod -N` beim Verwerfen, ACL-Sperren überspringen |
| Runde 2: M2-2 Original als „Rest“ | mittel | 9.3 | Rest = W-Inode ≠ O; Datei mit Inode O nie Rest |
| Runde 2: M2-3 Offset-Muster | mittel | 5.2 | geschlossene Namensliste, nur in IFD0/IFD1/SubIFD/MakerNotes |
| Runde 2: N2-1 bis N2-8 | niedrig | 2.3, 5.1, 15 (Schalter), 10.4, 7 Nr. 13, 9.1, 9.2, 8.2 | konkretes XMP-Paket, Schalter als Quelltext-Konstante, eigene Schrittnamen, Rückfall auf Kopie, ohne Papierkorb, kein `fehler` bei Stopp |
| **Opus 5b/5c (22.12.2026):** Fremdersetzung vor dem Swap | mittel | 4 Zustandstabelle, 9.2 (Rück-Swap-Bedingung `kw.inode == O` gelockert auf „reguläre Datei ungleich W“) | zurücktauschen statt `tausch.unerwartet`; Test `fremdErsetzungVorDemSwap` |
| Opus 5b/5c: Erfolg des `rename` ohne dauerhafte IDs | mittel | 9.2 (ersetzen, neu), Z3-Verwerfen | Verschwinden des Namens W statt Größe und mtime; Test `ohneDauerhafteIDs` |
| Opus 5b/5c: S-tmp ohne Absicht | mittel | 4 Schritt 7, 9.1 | `absicht s=sicherung` vor der Kopie, Größenheuristik gestrichen; Test `absturzMittenImKopieren` |
| Opus 5b/5c: Wiederholung mit derselben Nr | mittel | 9.3 | nur Zeilen ab der letzten `absicht arbeit`; Test `absturzImZweitenVersuch` |
| Opus 5b/5c: Abschließen zu offen | mittel | 9.3 | gesperrt bei getauscht, bestätigungspflichtig bei fremden Dateien; Tests `abschlussGetauscht`, `abschlussFremdeDatei` |
| Opus 5b/5c: Tests der Pipeline | mittel | 12 | Invariante (Original außerhalb des Papierkorbs), Injektionen (zweites Verschieben, Fehler nach Ausführung, `<Lauf>-2`, ACL in 8b, Gruppe), `abbruchBis91` erzwingt Abbruch |
| Opus 5b/5c: niedrig 7 bis 12 | niedrig | 4 Schritt 3 und 8b, 9.1, 9.3, 6.1 | Sync nach 8b, Typ-Positivliste, `sicherung.ausweich` im Journal, unlesbare Journale, leere Ordner und Suchort, Begleitdatei mindestens `0600` |
| Listen (Auftrag Lutz Nr. 3) | – | 1 (M3-a), 6.2 | Ursache der abweichenden früheren Aussage gemessen und benannt |

### 18.1 Gesamtprüfung Block 5 (22.12.2026, Sonnet) und ihre Behebung

| Befund | Risiko | Behebung | Test |
|---|---|---|---|
| 1 ⌘Q-Register hängt, wenn das Blatt während Rückgängig schließt | mittel | `register.ende()` über das erfasste Register unabhängig von `self` (Schreiben und Rückgängig); `interactiveDismissDisabled` auch bei `rueck == .laeuft` | `registerNachGeschlossenemBlatt` |
| 2 `try?` verschluckt simulierte Abstürze | mittel | alle verändernden `try?` (Wiederanlauf, Rückgängig, Datei, Lauf) über `weich` (`SimulierterAbsturz` geht durch, andere Fehler wie bisher konservativ) | `schreibenKeinVerschlucken`, `wiederanlaufKeinVerschlucken` (Absturz an jedem Dateisystemaufruf; Journalaufrufe sind kein Kill-Punkt des Test-Dateisystems) |
| 3 Sicherungssuche ohne dauerhafte IDs | niedrig | ohne dauerhafte IDs nur im Sicherungsordner mit gleichem Namen; Arbeits- und Bildordner zählen nicht | `sicherungOhneIDsNurSicherungsordner` |
| 4 Gruppe scheitert, Gruppen-/Welt-Bits ≠ 0 | niedrig | **Verwerfen** (Fehler statt Zählen): Das Ergebnis wäre sonst für eine andere Gruppe geöffnet; Modus wird vorher auf den Besitzerteil gekürzt, damit auch ein zählender Aufrufer nie weiter öffnet. Ohne solche Bits ändert die Gruppe nichts | `gruppenFehler` |
| 5 Lauf-Optionen nicht im `planHash` | niedrig | Optionen beim Aufbau des Blatts eingefroren (`laufOptionen`); spätere Änderungen der Einstellungen wirken erst auf ein neues Blatt | `optionenEingefroren` |
| 9 Neue Begleitdatei, andere Namensform entstanden | niedrig | vor dem Austausch alle Namensformen prüfen; sonst überspringen (`begleitdateiVorhanden`) | `andereNamensform` |

**Gesamtprüfung Block 5, Befunde 6–8 bewusst belassen:** (6) `MetadatenWiederanlauf.fuehreAus` und `MetadatenSicherungen.inPapierkorb` hängen nicht am Schalter: Wiederherstellung muss immer möglich bleiben, und in Release kann kein Journal entstehen. (7) Der NSEvent-Monitor im Bestätigungsblatt verschluckt Enter und Leertaste app-weit, solange das Blatt offen ist; Mausklicks in den ersten 400 ms sind wie beim Commander (10.9) nicht gesperrt. (8) Schlägt `journal.fest(ende)` fehl, bleibt das Journal offen und erscheint als unterbrochen: konservativ.

### 18.2 Gegenprüfung Block 5 (22.12.2026, Opus-Unteragenten) und ihre Behebung

| Befund | Risiko | Behebung |
|---|---|---|
| Gruppenfehler verwarf auch `0644`-Dateien (Lauf stoppte nach drei) | mittel | verworfen nur, wenn Gruppen- und Welt-Rechte sich unterscheiden (ersetzt die Regel aus 18.1 Zeile 4) |
| Listen über 1000 Einträge (Lightroom-Masken): Datei scheiterte; gelesen wurde nur bis 1000 | mittel | genau diese Schreibwarnung erlaubt; bei Kürzung wird mit `-m` neu gelesen (Plan und Prüfung) |
| Identität erst nach dem Lesen: veralteter Stand konnte zurückgeschrieben werden | mittel | Identität vor dem Lesen (Bild und Begleitdatei) |
| Ersetzen ohne Swap: Original überschrieben ohne Prüfung der Sicherungskopie | hoch (SMB, HFS+, exFAT) | Kopie muss unmittelbar vorher da, dieselbe und gleich groß sein; Ziel noch das Original; Sicherungsordner vorher synchronisiert |
| SMB: gescheitertes `rename` kann das Ziel entfernt haben, W wurde gelöscht | hoch (SMB) | ist das Ziel nicht mehr das Original: Lauf stoppt, nichts wird verworfen |
| Wiederanlauf nannte das Original nicht und ließ abschließen | mittel | nach begonnenem Austausch wird der Ort genannt; unter dem Arbeitsnamen sperrt das Original „Abschließen“ (mit Angebot „in die Sicherung“), in der Sicherung genügt eine Bestätigung (zweite Runde); bearbeitete Datei wird nie „zurückgetauscht“; heutiger Ort bei umbenanntem Laufwerk (auch Start-Prüfung) |
| Halbe Journalzeile machte alle folgenden unlesbar | mittel | vor dem Anhängen abgeschnitten |
| Rückgängig (Swap) legte eine während der Prüfung geänderte Datei weg | mittel | zurücktauschen, „seitdem geändert“; Wiederanlauf nennt fremde Datei unter dem Sicherungsnamen |
| Rückgängig (Kopie): kurz leerer Zielname ohne offenen Journalschritt | mittel | Absicht „einsetzen“ vor dem Abschluss von „weglegen“ |
| „Rückgängig“ nach Abbruch/Teilfehler verschwunden | mittel | bleibt angeboten |
| Bericht fragte je Datei das Laufwerk im Haupt-Thread ab | mittel | nur beim Klick, im Hintergrund |

**Aus dem ersten Handversuch (22.12.2026):** Dateien mit IPTC-Prüfsumme (`Photoshop:IPTCDigest`) scheiterten beim Schreiben von IPTC-Feldern an der neuen Warnung „IPTCDigest is not current“. War die Prüfsumme vorher passend, wird sie jetzt nachgeführt; eine veraltete bleibt. Hat die Datei eine Prüfsumme, aber noch gar kein IPTC (häufig bei Photoshop), wird sie beim ersten IPTC-Block ebenfalls mitgeschrieben (Opus-Prüfung, Risiko mittel; vorher scheiterte jede solche Datei).

**Offen (braucht Entscheidung oder Messung):** SMB ohne Laufwerks-UUID ist nach neuem Einhängen „nicht eindeutig“ (nur die Orte werden jetzt genannt); hierarchische Schlagwörter (`lr:hierarchicalSubject`) bleiben beim Entfernen stehen; „nur Begleitdatei“ bei einem JPEG nimmt die `.xmp` des RAW-Partners; darktable-Begleitdateien (leere Listen) nicht gemessen.
