# CLAUDE.md – QuicKniff

Digitaler Kniff-Block (Würfelspiel-Punkteblock) für 1–6 Spieler unter `/QuicKniff/` auf GitHub Pages, zusätzlich als Android-App (TWA, `android/`, `.well-known/assetlinks.json` im Dashboard-Repo).
Kein Build, kein npm, kein Login: reines HTML/CSS/JS, Spielstand im `localStorage`.
Sprache in UI, Kommentaren und Commits: Deutsch. Ausführliche Beschreibung: `README.md`.

## Arbeitsweise
- **Git: immer direkt auf `main`** (vorher `git pull --rebase`), keine Feature-Branches, keine Pull Requests, nie Force-Push.
- Nicht das ganze Repo einlesen: per `grep -n` gezielt die betroffene Stelle öffnen.
- Vor dem Push selbst prüfen: JS-Syntax (`node --check`, Inline-Skripte), IDs/Referenzen, Hell + Dunkel, alle drei Anzeigearten.
- **Bei Änderungen an gecachten Dateien die Version in `sw.js` hochzählen** (Konstante `CACHE = 'quickniff-vN'`, neue Datei in `ASSETS`).
- Bei Änderung an Architektur oder Dateistruktur diese Datei im selben Commit anpassen (max. 150 Zeilen).
- Keine Secrets. Keine Schlüssel oder privaten Daten im Repo.

## Dateien
| Datei | Inhalt |
| --- | --- |
| `index.html` | komplette App: CSS (`<style>`), Markup, Spiellogik |
| `sw.js` | Service Worker (Offline) |
| `android/` | Android-App-Projekt (TWA) – nur bei App-Änderungen anfassen |
| `/shared/ios-nav.js` | zentral aus `mvs2-bot.github.io/shared/` geladen (keine Kopie mehr, im SW-Cache); nur dort ändern |
| `manifest.json`, `icon.svg`, `icon-maskable.svg`, `icons/` | PWA |

## Hinweise
- Würfel in der App (`openDice`, `rollPoints`): laufender Wurf in `state.roll` (Teil des Spielstands, von `normalize()` geprüft), Zufall nur über `w6()` (`crypto`).
- Startspieler: `state.start` (Spieler-ID oder null = erste Spalte), Zugfolge nur über `playOrder()`/`turnId()`. Dialog „Reihenfolge“ arbeitet auf einem Entwurf (`newDraft`, `moveSeat`). Spielstand-Schlüssel und Format abwärtskompatibel halten, Einträge dürfen bei Updates nie verloren gehen.
- Der Zettel besteht aus zwei Blöcken `.blk` (Handy hoch: `display: contents`); Zeilen `.tr.x` (zweiter Kopf, Zwischensummen, Zähler) sind nur in größeren Ansichten sichtbar.
- Ansicht `<html data-ansicht="kompakt|detail">` (`quickniff-ansicht`, ohne Wahl nach Größe) und Akzent `<html data-farbe>` (`quickniff-farbe`, Liste `COLORS`, Werte `[data-farbe="…"]` hell + dunkel): beide setzt auch das Skript im `<head>`. CSS trennt Größe (Media Queries) und Ansicht (`[data-ansicht="detail"]`).
- Bestenliste in `localStorage['quickniff-history-v1']` (max. 200 Spiele, immer durch `normalizeHistory()` lesen), Eintrag über `recordGame()`; auch in Export/Import enthalten.
- Der Block soll ohne Scrollen in eine Bildschirmhöhe passen (Regeln `max-height: 700px` und Querformat); Zellen deshalb 38 px hoch, die ganze Zeilenbreite ist Trefferfläche.

## Design
- Apple-Designsprache wie das mvs2-Dashboard: Systemschrift, Karten auf Grau, Linien-Symbole statt Emojis, Theme in `localStorage['overall-theme']`.
- Neue Farben nur als CSS-Variable (hell **und** dunkel), nicht hart im Markup. `prefers-reduced-motion` beachten.

## Anzeigearten (Handy · Tablet · Desktop)
- Umsetzung hier: Handy hoch eine Spalte. Handy quer (Höhe ≤ 500 px) beide Blöcke nebeneinander. Details = Info-Leiste `.info` + Zwischensummen, Kompakt = nur der Zettel. Ab 768 px beides in einer Bildschirmhöhe (`.screen`), hoch ein Block (max. 1000 px), quer zwei Blöcke nebeneinander (max. 1320 px, ab 1600 px 1500 px); Hover nur mit Maus, Touch-Block vor `max-width: 380px`.
- Verbindlich für jede Änderung: `mvs2-bot.github.io/docs/ANZEIGEARTEN.md`. Handy < 768 px · Tablet = iPad Pro hoch und quer (Touch) · Desktop = MacBook (wenig Höhe) und QHD-Monitor (viel Breite, Inhalt begrenzen).
- Layout nach Breite (`768` / `1024` / `1600 px`), Bedienung nach Eingabe: `(pointer: coarse)` → Tippflächen ≥ 44 px, nichts nur per Hover; Hover-Effekte nur bei `(hover: hover) and (pointer: fine)`.
- Vor dem Push alle drei prüfen (Playwright): 390×844 · 834×1194 und 1194×834 mit Touch (iPad Pro 11″) · 1470×830 und 2560×1440.
