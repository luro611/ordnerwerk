# 7-Zip (7zz)

- Version 26.06, offizielles Mac-Archiv `7z2606-mac.tar.xz` von https://github.com/ip7z/7zip/releases/tag/26.06 (geladen am 10.12.2026).
- SHA-256 des Archivs: `b6f17920b4240940461dac8ef4009891881ac44d2a5ead625ede2ec8472185dd`
- Nur **arm64** (Apple Silicon). Auf Intel-Macs bleibt ZIP mit Passwort aus, siehe `Komprimieren.siebenZip()`.
- Lizenz: GNU LGPL, Teile unRAR-Beschränkung und BSD (`License.txt`). Die App ruft `7zz` nur als eigenes Programm auf und linkt nichts.
- Wird in `Ordnerwerk/project.yml` ins Paket kopiert und von `Tools/release.sh` signiert. Nur für ZIP mit Passwort (AES-256).
