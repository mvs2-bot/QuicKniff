# 🎲 QuicKniff

Der schnelle digitale Kniff-Block für 1–6 Spieler, direkt im Browser.

## Funktionen

- **Spielzettel:** Feld antippen, Punkte auswählen oder streichen; ausgefüllte Felder lassen sich jederzeit ändern
- **Automatische Summen:** Zwischensumme, Bonus (+35 ab 63 Punkten im oberen Block), Gesamtpunkte
- **Zusatz-Kniff:** je +50 Punkte, sobald ein Kniff eingetragen ist
- **Vor dem Spiel:** echte oder digitale Würfel, Namen, Startspieler und auf Wunsch eine Farbe je Spieler; alles auch später änderbar
- **Spieler:** hinzufügen, umbenennen, einfärben, entfernen
- **Würfel in der App:** großer Würfelknopf unten in Daumennähe, bis zu drei Würfe mit kryptografischem Zufall, Würfel liegen lassen, die App zeigt die Punkte je freiem Feld; weiterer Kniff bringt +50 und zählt als Joker
- **Live-Würfel:** beim Zusammenspielen würfelt der Server, alle sehen in der Kopfzeile die Würfel dessen, der dran ist, antippen zeigt sie groß
- **Würfel-Statistik** nach der Partie (auch in der Bestenliste): Glücks- und Pechwurf, Glück in Punkten je Spieler, Augenschnitt, wie oft welche Zahl fiel
- **Bestenliste:** abgeschlossene Spiele werden gemerkt (Siege, Rekord, Schnitt, letzte Spiele), einzelne Spiele löschbar
- **Am Zug:** Punkt markiert, wer dran ist
- **Spielende:** Siegerpodest mit Krone und Konfetti; Ergebnis teilen als Text oder Bild, beim Bild frei wählbar: Kopfzeile, Datum, Podium, Spielblock (kompakt oder mit Zwischensummen)
- **Reihenfolge:** festlegen, wer startet und wer danach kommt, auch auslosen oder mischen; beim neuen Spiel wird direkt danach gefragt
- **Kompakt und Details:** Knopf rechts oben, auf jedem Gerät; ohne eigene Wahl Handy kompakt, iPad und Rechner Details. Kompakt passt immer auf einen Bildschirm, Details am Handy zum Scrollen
- **Akzentfarbe:** neun Farben, Knopf rechts oben, gilt je Gerät
- **Details:** Info-Leiste (wer ist dran, Runde, Stand, Felder, Abstand zum Bonus je Spieler), Zwischensummen und getönter Spalte des Spielers, der dran ist; quer stehen oberer und unterer Block nebeneinander
- **Handy quer:** beide Blöcke nebeneinander, der ganze Zettel passt auf einen Bildschirm
- **Zusammen spielen:** jeder am eigenen Gerät, ohne Konto. Einer eröffnet, die anderen scannen den QR-Code (Kamera-App oder „QR-Code scannen“ in QuicKniff), öffnen den Link oder tippen den fünfstelligen Code ein (bis zu sechs Spieler, auch Mitspieler ohne Gerät). Jeder füllt nur seine Spalte, die Einträge der anderen erscheinen sofort; ohne Netz geht es weiter, Einträge werden nachgeschickt. Danach Revanche, fertige Partien landen auf allen Geräten in der Bestenliste. Die eigene Partie auf dem Gerät bleibt daneben unberührt
- **Ohne Internet zusammen spielen:** alle im selben WLAN oder im Hotspot eines Handys, auch ganz ohne Empfang. Eröffner und Mitspieler scannen gegenseitig je einen QR-Code, danach sprechen die Geräte direkt miteinander (WebRTC, ohne Server). Schließt jemand die App, genügt „Verbinden“ und neu scannen, der Zettel bleibt. Jedes Gerät muss QuicKniff einmal mit Internet geöffnet haben; die Kamera-Erlaubnis ist nötig, auch damit der Browser die Adresse im WLAN herausgibt
- **Netz weg mitten in der Partie:** statt zu warten, auf dem eigenen Gerät weiterwürfeln; der Eintrag wird nachgeschickt
- **Sichern:** Spielstand bleibt im Local Storage; Export und Import als JSON-Datei
- **Hell/Dunkel-Modus:** gemeinsame Einstellung mit dem Dashboard (`overall-theme`)
- **PWA:** installierbar (Icons für iPhone und Android) und offline nutzbar; beim ersten Besuch ein Hinweis zum Installieren (Testen mit `?install=1`)

## Aufbau

- `index.html`: die komplette App (HTML, CSS, JS)
- `sw.js`: Service Worker; bei neuen oder umbenannten Dateien die Cache-Version erhöhen
- `shared/qrcode.js`: QR-Code für den Warteraum ([qrcode-generator](https://github.com/kazuhikoarase/qrcode-generator) 2.0.4, MIT), wird erst dort geladen
- `shared/jsqr.js`: liest den QR-Code aus dem Kamerabild ([jsQR](https://github.com/cozmo/jsQR) 1.4.0, Apache-2.0), lädt erst beim Scannen; das Bild verlässt das Gerät nicht
- `shared/nah.js`: Partien ohne Internet: Verbindung, Codes und die Spielregeln, die sonst die Datenbank prüft
- `datenbank/`: Tabellen und Funktionen für gemeinsame Partien, `./datenbank/test.sh` prüft sie lokal
- `.github/workflows/datenbank-wach.yml`: tägliche Probepartie, weil Supabase ungenutzte Gratis-Projekte pausiert
- `/shared/ios-nav.js`: gemeinsame Navigation, zentral aus dem Repo `mvs2-bot.github.io` geladen
- `icon.svg`, `icon-maskable.svg`, `icons/`: App-Icon im gemeinsamen Stil (Akzent Ziegelrot `#a63a32`)

## Daten beim gemeinsamen Spielen

Supabase-Projekt „ohne-login“, völlig getrennt von der Datenbank der Apps mit Login: diese Seite kennt deren Adresse nicht.

Nur wer „Zusammen“ nutzt, sendet etwas: Vorname, Punkte, Farbe und Reihenfolge liegen dann auf dem Server und werden spätestens rund 24 Stunden
nach dem letzten Eintrag gelöscht (nicht gestartete Spiele nach 2 Stunden). Kein Konto, kein Standort. Wer den Code kennt, kann mitspielen, solange noch nichts eingetragen ist.
Bei „Ohne Internet“ geht nichts auf einen Server: Der Stand liegt nur auf den beteiligten Geräten.

Teil des Dashboards [mvs2-bot.github.io](https://mvs2-bot.github.io/).

## Android-App (APK)

`android/twa-manifest.json` beschreibt die App (Trusted Web Activity: die Webseite läuft in Chrome, ohne Browserleiste).
Der Workflow `.github/workflows/android-apk.yml` baut sie mit Bubblewrap und legt die APK als Release ab:
[QuicKniff.apk](https://github.com/mvs2-bot/QuicKniff/releases/latest/download/QuicKniff.apk).
Neu bauen: Actions → „Android-APK bauen“ → „Run workflow“. Für gleichbleibende Signatur die Secrets
`ANDROID_KEYSTORE_BASE64` und `ANDROID_KEYSTORE_PASSWORD` setzen (Details im Workflow).
