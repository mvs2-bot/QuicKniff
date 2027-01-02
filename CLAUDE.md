# CLAUDE.md – QuicKniff

Digitaler Kniff-Block (Würfelspiel-Punkteblock) für 1–6 Spieler unter `/QuicKniff/` auf GitHub Pages, zusätzlich als Android-App (TWA, `android/`, `.well-known/assetlinks.json` im Dashboard-Repo).
Kein Build, kein npm, kein Login: reines HTML/CSS/JS, Spielstand im `localStorage`. Nur „Zusammen spielen“ nutzt Supabase (ohne Konto).
Sprache in UI, Kommentaren und Commits: Deutsch. Ausführliche Beschreibung: `README.md`.

## Arbeitsweise
- **Git: immer direkt auf `main`** (vorher `git pull --rebase`), keine Feature-Branches, keine Pull Requests, nie Force-Push.
- Nicht das ganze Repo einlesen: per `grep -n` gezielt die betroffene Stelle öffnen.
- Vor dem Push selbst prüfen: JS-Syntax (`node --check`, Inline-Skripte), IDs/Referenzen, Hell + Dunkel, alle drei Anzeigearten.
- **Bei Änderungen an gecachten Dateien die Version in `sw.js` hochzählen** (Konstante `CACHE = 'quickniff-vN'`, neue Datei in `ASSETS`).
- Bei Änderung an Architektur oder Dateistruktur diese Datei im selben Commit anpassen (max. 150 Zeilen).
- Hängt Code von einer noch nicht eingespielten Migration ab: erst nach Stefans „eingespielt“ pushen.
- Keine Secrets. Nur URL + öffentlicher Publishable Key im Code; niemals `service_role`/secret Key.

## Dateien
| Datei | Inhalt |
| --- | --- |
| `index.html` | komplette App: CSS (`<style>`), Markup, Spiellogik |
| `shared/qrcode.js` | QR-Code (qrcode-generator 2.0.4, MIT, verkleinert), lädt erst im Warteraum |
| `shared/jsqr.js` | liest QR-Codes aus dem Kamerabild (jsQR 1.4.0, Apache-2.0, verkleinert), lädt erst in `openScan()` |
| `shared/nah.js` | Offline-Partie `QKNah`: WebRTC-Codes und `api()` = Regeln der Datenbank in JS, lädt erst bei Bedarf (`loadNah()`), läuft auch in Node |
| `datenbank/` | SQL für das Supabase-Projekt „ohne-login“, `test.sh` + `test/` (Nachbau und Prüfungen), `live.mjs` (Probepartie gegen die echte Datenbank) |
| `.github/workflows/datenbank-wach.yml` | täglich eine Probepartie: hält das Gratis-Projekt „ohne-login“ wach und meldet Ausfälle |
| `sw.js` | Service Worker (Offline) |
| `android/` | Android-App-Projekt (TWA) – nur bei App-Änderungen anfassen |
| `/shared/ios-nav.js` | zentral aus `mvs2-bot.github.io/shared/` geladen (keine Kopie mehr, im SW-Cache); nur dort ändern |
| `manifest.json`, `icon.svg`, `icon-maskable.svg`, `icons/` | PWA |

## Hinweise
- Würfel in der App (`openDice`, `rollDice`): laufender Wurf in `state.roll` (von `normalize()` geprüft), Zufall nur über `w6()` (`crypto`) bzw. in der gemeinsamen Partie vom Server.
- Würfelknopf `#rollBtn` (`paintRoll()`, nur bei `state.dice==='app'`): unten fest in Daumennähe, Handy quer rechts; `html.rolls` nimmt dem Zettel dafür `--roll` Höhe. Der erste Wurf fällt gleich beim Antippen (`tapRoll()`, gegen Doppeltipp gesperrt). `#diceBtn` oben nur noch in älteren Partien ohne Würfelart.
- Würfe als Text: `51234/a6234`, liegen gelassene als Buchstabe (a = 1 … f = 6), laufend in `state.roll.r`, fertige Züge in `player.turns` (`kniff:51234/a6234`, auch in der Bestenliste). Nur über `closeTurn()`/`reopenTurn()` ändern, immer durch `isRoll`/`okTurns` lesen. Statistik `openStats()`/`diceStats()`: Glück = bester Punktwert minus Erwartungswert über alle möglichen Würfe.
- Startspieler: `state.start` (Spieler-ID oder null = erste Spalte), Zugfolge nur über `playOrder()`/`turnId()`. Dialog „Reihenfolge“ arbeitet auf einem Entwurf (`newDraft`, `moveSeat`). Spielstand-Schlüssel und Format abwärtskompatibel halten, Einträge dürfen bei Updates nie verloren gehen.
- Der Zettel besteht aus zwei Blöcken `.blk` (Handy hoch: `display: contents`); Zeilen `.tr.x` (zweiter Kopf, Zwischensummen, Zähler) sind nur in größeren Ansichten sichtbar.
- Ansicht `<html data-ansicht="kompakt|detail">` (`quickniff-ansicht`, ohne Wahl nach Größe) und Akzent `<html data-farbe>` (`quickniff-farbe`, Liste `COLORS`, Werte `[data-farbe="…"]` hell + dunkel): beide setzt auch das Skript im `<head>`. CSS trennt Größe (Media Queries) und Ansicht (`[data-ansicht="detail"]`).
- Vor dem Spiel: `openNewGame()` (Entwurf mit `setup`, gemalt von `paintSeats()`), beim allerersten Besuch von selbst (`state.setup`). `state.dice` = `'echt'` (Würfelknopf weg) oder `'app'`, fehlt es (ältere Partien), bleibt der Knopf da (`appDice()`).
- Spielerfarbe `player.color` (Liste `COLORS`, `null` = keine): nur über `tint(p)` = `data-farbe` an Spalte, Karte oder Zeile, tauscht dort `--p1`. Auswahl `swatches()` + `active.pick`.
- Ergebnis: `stage(P, show)` = Podest (auch in der Bestenliste, ohne Konfetti), `openShare()`; Bild zeichnet `drawResult()` auf Canvas mit den Farben aus dem CSS, Optionen in `quickniff-teilen` (`detail` = Zwischensummen). Die Datei muss vor dem Antippen fertig sein (iPhone).
- Kamera: jedes `openModal()`/`closeModal()` schaltet sie über `stopCam()` ab.
- Bestenliste in `localStorage['quickniff-history-v1']` (max. 200 Spiele, immer durch `normalizeHistory()` lesen), Eintrag über `recordGame()`; auch in Export/Import enthalten.
- Der Block soll ohne Scrollen in eine Bildschirmhöhe passen (Regeln `max-height: 700px` und Querformat); Zellen deshalb 38 px hoch, die ganze Zeilenbreite ist Trefferfläche.

## Zusammen spielen (Abschnitt „Zusammen spielen“ am Ende von `index.html`)
- **Supabase-Projekt „ohne-login“, nie „core“** (Stefan, 29.12.2026: „core“ ist für Apps mit Login, „ohne-login“ für Apps ohne Konto, vielleicht später weitere). Alles hier trägt das Präfix `quickniff_`. Schema in `datenbank/<YYYYMMDDHHMMSS>_<name>.sql` (eingespielte Dateien nie ändern, neue anlegen), Prüfung `./datenbank/test.sh` (nicht als root). Tabellen ohne jeden Direktzugriff, nur die Funktionen `quickniff_create/join/state/set/host/rename/leave/color/roll`. Aufruf per `fetch` (`call()`), Fehler als `{ error }` → `NET_ERR`.
- `net` = gemeinsame Partie (`localStorage['quickniff-zusammen-v1']`, enthält den geheimen Geräteschlüssel, nie anzeigen, loggen oder exportieren). Läuft sie (`playing()`), zeigt `state` ihren Zettel; die eigene Partie bleibt unverändert unter `quickniff-state-v1` und kommt mit `dropNet()` zurück.
- Schreiben nur über `mine(p)` (eigene Spalte, beim Eröffner auch Mitspieler ohne Gerät), immer die ganze Spalte. `info[id].base` = Stand laut Server; Abweichung = noch nicht übertragen, `sync()` schickt nach. `take()` übernimmt Serverstand, ohne Eigenes zu überschreiben.
- Live-Kanal (supabase-js 2.45.4 mit SRI, lädt erst bei Bedarf) meldet nur „neuer Stand“; ohne ihn fragt `tick()` alle 3–5 s nach. Namen anderer immer durch `esc()`.
- `net.plus` = Datenbank liefert Farben und Würfelart (Migration 20261229190000); ohne sie sind beide Bedienteile ausgeblendet.
- `net.rolls` = Server würfelt (Migration 20261229210000, `quickniff_roll`); ohne sie würfelt das Gerät und nichts wird gezeigt. `p_n` = wievielter Wurf, daher würfelt ein zweiter Versuch nach verlorener Antwort nicht neu. `turnRoll()` leitet `state.roll` aus `net.info[id].roll` ab, `paintLive()` malt die Kopfzeile, `followDice()` das Fenster der Zuschauer; was liegen bleibt, geht als Broadcast `halten` (nur Anzeige).
- Wer ging (`gone()`), bleibt blass stehen, zählt aber nicht mehr: für Zugfolge, Ergebnis und Bestenliste `present()` statt `state.players` nehmen.
- Ohne Verbindung (`OFFLINE`): „Auf diesem Gerät würfeln“ setzt `info[pid].own`, der Zug bleibt dann lokal (`undoOwn()` räumt auf) und fehlt in der Statistik des Servers.
- **Offline-Partie** (`net.lan`, Abschnitt „Ohne Internet“): Das Gerät des Eröffners hält den Stand in `net.srv` (samt Schlüsseln aller, nie anzeigen, loggen oder exportieren) und rechnet mit `QKNah.api`; `call()` geht an `serve()` (Eröffner) oder `far()` (Gast) statt an Supabase, alles andere bleibt gleich. Verbinden: Angebot `#nah=QK1…` als QR, Antwort `QA1…` zurückscannen; keine STUN-Server, keine Anfrage ins Internet. `withCam()` ist Pflicht, sonst liefert der Browser keine echten WLAN-Adressen. Nach dem Neuladen wird neu gescannt; geht der Eröffner, endet die Partie für alle.
- Regel in der Datenbank geändert → auch `QKNah.api`, geprüft von `datenbank/test/gleich.cjs` (läuft in `test.sh` mit).
- Links: `#spiel=<CODE>`, `#nah=<Angebot>`. Kein Hinweis-Toast für Einträge anderer (verdeckt die Summenzeile), das Feld leuchtet kurz auf.

## Design
- Apple-Designsprache wie das mvs2-Dashboard: Systemschrift, Karten auf Grau, Linien-Symbole statt Emojis, Theme in `localStorage['overall-theme']`.
- Neue Farben nur als CSS-Variable (hell **und** dunkel), nicht hart im Markup. `prefers-reduced-motion` beachten.

## Anzeigearten (Handy · Tablet · Desktop)
- Umsetzung hier: Handy hoch eine Spalte. Handy quer (Höhe ≤ 500 px) beide Blöcke nebeneinander. Details = Info-Leiste `.info` + Zwischensummen, Kompakt = nur der Zettel. Ab 768 px beides in einer Bildschirmhöhe (`.screen`), hoch ein Block (max. 1000 px), quer zwei Blöcke nebeneinander (max. 1320 px, ab 1600 px 1500 px); Hover nur mit Maus, Touch-Block vor `max-width: 380px`.
- Verbindlich für jede Änderung: `mvs2-bot.github.io/docs/ANZEIGEARTEN.md`. Handy < 768 px · Tablet = iPad Pro hoch und quer (Touch) · Desktop = MacBook (wenig Höhe) und QHD-Monitor (viel Breite, Inhalt begrenzen).
- Layout nach Breite (`768` / `1024` / `1600 px`), Bedienung nach Eingabe: `(pointer: coarse)` → Tippflächen ≥ 44 px, nichts nur per Hover; Hover-Effekte nur bei `(hover: hover) and (pointer: fine)`.
- Vor dem Push alle drei prüfen (Playwright): 390×844 · 834×1194 und 1194×834 mit Touch (iPad Pro 11″) · 1470×830 und 2560×1440.
