# Mitgeliefertes rsync

Die App liefert **rsync 3.5.2** mit (`Contents/Resources/rsync`, universell arm64 + x86_64).

- **Quelle:** <https://download.samba.org/pub/rsync/rsync-3.5.2.tar.gz> (Projektseite: <https://rsync.samba.org>)
- **Quellarchiv in diesem Ordner:** `rsync-3.5.2.tar.gz` (unverändert) mit Signatur `rsync-3.5.2.tar.gz.asc`
- **SHA-256 des Archivs:** `a10d591825251e070f74c98df3daad195def4ed81b4a2de16169026aea33f6c8`
- **Signatur:** Zen Dodd, Schlüssel `C0E1 0545 0570 4F75 7D92 5AB2 6A64 E8AA 2EFB CF5D` (laut rsync.samba.org Signierschlüssel seit 3.5.1); das Skript prüft die Unterschlüssel-Kennung `8EDF88F4731A1E8B45D67FBE6909546B2C52EC2D`.
- **Lizenz:** GPL-3.0, Text in `COPYING`. Der Quelltext ist unverändert; es gibt keine eigenen Patches.
- **Nachbauen:** `Tools/build-rsync.sh` (baut zweimal, fügt mit `lipo` zusammen, signiert ad-hoc, prüft, dass nur Systembibliotheken eingebunden sind). Konfiguration: `--disable-openssl --disable-xxhash --disable-zstd --disable-lz4 --disable-idn`.
- `rsync.sha256` ist die Prüfsumme der gebauten Datei (die ad-hoc signierte Datei in diesem Ordner; die Kopie im App-Paket wird beim App-Bau erneut signiert und kann deshalb abweichen).

**Quelltext-Angebot (GPL-3.0):** Der vollständige Quelltext des mitgelieferten rsync liegt in diesem Ordner. Wer die App ohne den Ordner erhalten hat, kann ihn bei info(at)lurohome.de anfordern oder von der oben genannten Adresse laden.

**Auf neue Versionen prüfen:** `Tools/pruefe-rsync-update.sh` (Exit 10 = neues Release). Ein wöchentlicher geplanter Task („Spiegelwerk: neues rsync-Release?“, montags 9 Uhr, nur wenn die Claude-App offen ist) ruft es auf. Aktualisieren: in `Tools/build-rsync.sh` `VERSION` und `SHA256` ändern, Skript laufen lassen (prüft Signatur), `Tests/MitgeliefertesRsyncTests.swift` (`erwarteteVersion`) anpassen, Tests, Opus-Prüfung, Patch-Version der App.
