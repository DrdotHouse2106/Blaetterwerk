# Blätterwerk

Native iPhone-App (SwiftUI) für den eigenen [Kavita](https://www.kavitareader.com)-Server. Liest Webtoons, Mangas, Comics, Zeitschriften, PDFs und EPUB-Bücher, mit Lesestand-Abgleich und Offline-Modus.

[English version](README.en.md)

## Funktionen

- **Anmeldung** an einem Kavita-Server mit Benutzer und Passwort oder mit dem persönlichen Auth-Key. Mehrere Konten bzw. Server sind möglich.
- **Demo ohne Server:** „Ohne Server ausprobieren“ auf der Anmeldeseite startet eine Demo mit Beispielen für jeden Leser (Comic, Manga, Buch, Zeitschrift als PDF). Die Inhalte erzeugt die App selbst (`Kavita/DemoServer.swift`), es gibt dabei keine Netzzugriffe außer der Büchersuche und den Bestsellern bei Apple. Gedacht für Apples App-Prüfung und zum Ausprobieren.
- **Startseite:** Weiterlesen, zuletzt hinzugefügt, Zufallsfunde, eine Leiste je Bibliothek, Bibliotheken.
- **Privat:** Bibliotheken lassen sich als privat markieren. Sie erscheinen dann nur im Bereich „Privat“ hinter Face ID bzw. Gerätecode, nicht auf der Startseite, in der Suche oder der Offline-Liste. Mitteilungen dazu kommen ohne Titel.
- **Bibliothek:** Cover im Raster, Suche, Sortierung (Name, hinzugefügt, neuestes Kapitel, zuletzt gelesen), Filter (ungelesen, angefangen, gelesen).
- **Reihe:** Bände, Kapitel und Specials mit Lesestand, als gelesen/ungelesen markieren. Reihen, die nur aus Einzelheften bestehen (Zeitungen, Zeitschriften), zeigen „Ausgaben“, neueste zuerst; Datum oder Nummer kommen aus dem Titel („… TT.MM.JJJJ“, „… MM.JJJJ“, „… MM-MM.JJJJ“, „… Nr. N-JJJJ“).
- **Bücher stöbern:** Unter *Suche → Bücher stöbern* zeigt die App die Bestseller von Apple Books, gesamt oder je Genre. „Neu“ zeigt daraus nur Bücher der letzten 60 Tage (eine eigene Liste der Neuerscheinungen bietet Apple nicht an). Das Herz merkt direkt aus der Liste.
- **Bücher finden und merken:** Fehlt etwas in der eigenen Bibliothek, sucht die App im öffentlichen Katalog von Apple Books, mit Titelbild, Beschreibung und Link zum Kauf. Bände einer Reihe stehen als ein Eintrag in der Liste, dahinter die Bände in ihrer Reihenfolge; Manga und Light Novel getrennt. Bietet der eigene Mitteilungsdienst einen Katalog (`GET /blaetterwerk/manga?q=…`), zeigt dieselbe Suche auch dessen Manga- und Light-Novel-Reihen; dort lässt sich einer Reihe folgen oder ein einzelner Band anfordern. Mit dem Herz kommt ein Buch auf die Wunschliste. Sie liegt auf dem Gerät und lässt sich auf Wunsch an den eigenen Mitteilungsdienst senden, als Einkaufsliste für alle auf dem Server (`POST /blaetterwerk/wuensche`). Taucht das Buch in Kavita auf, kommt eine Mitteilung.
- **Leser** passend zum Inhalt, pro Bibliothek und pro Reihe umstellbar:
  - **Webtoon:** endlos von oben nach unten, ohne Ränder und Lücken; die nächsten Bilder werden vorgeladen.
  - **Manga:** seitenweise von rechts nach links, im Querformat Doppelseiten.
  - **Comic/Magazin:** seitenweise von links nach rechts, Doppelseiten, Zoom (Pinch oder Doppeltippen).
  - **PDF:** mit PDFKit, Zoom, Doppelseite im Querformat, Inhaltsverzeichnis (wenn vorhanden).
  - **Ausfüllen (PDF):** Kreuzworträtsel, Sudokus usw. direkt im Heft lösen, mit Stift (Finger oder Apple Pencil), Radierer, Tastatur (auf ein Kästchen tippen und Buchstaben oder Zahl eingeben), drei Farben und Rückgängig. Die Eintragungen werden pro Heft auf dem Gerät gespeichert, auch offline. Kavita kann Notizen in PDFs nicht speichern, deshalb gibt es keinen Abgleich mit dem Web oder anderen Geräten. Tipp: erst auf das Rätsel zoomen, dann „Ausfüllen“ wählen.
  - **EPUB:** Schrift, Größe, Zeilenabstand, Hell/Sepia/Dunkel, Inhaltsverzeichnis.
  - Die Leisten sind ausgeblendet. Tippen in die Mitte blendet sie ein, Tippen links oder rechts blättert.
- **Lesestand** wird in beide Richtungen mit Kavita abgeglichen: Die App startet dort, wo das Web aufgehört hat, und umgekehrt.
- **Offline:** einzelne Kapitel, Bände oder ganze Reihen laden (lange auf ein Kapitel drücken oder das Menü der Reihe nutzen). Der belegte Speicher wird angezeigt, Gelesenes lässt sich automatisch löschen. Offline gelesener Fortschritt wird beim nächsten Netzkontakt nachgetragen.
- **Protokoll zur Fehlersuche:** Unter *Einstellungen → Fehlersuche* lässt sich teilen oder an den eigenen Mitteilungsdienst senden (`POST /blaetterwerk/protokoll`), was die App wann geladen hat und wie lange es dauerte.
- **Mitteilungen bei neuen Ausgaben (optional):** Braucht einen eigenen Mitteilungsdienst im Heimnetz, der Apple-Push an die App schickt. Jeder wählt selbst: Glocke in der Reihe antippen oder die Reihe in Kavita auf „Möchte ich lesen“ setzen. Erscheint dort eine neue Ausgabe, kommt eine Mitteilung, und Antippen öffnet die Ausgabe. Einrichten unter *Einstellungen → Mitteilungen*: Adresse des Dienstes eintragen (z. B. `http://server:8787`) und „Neue Ausgaben melden“ einschalten. Schnittstelle: `POST /blaetterwerk/geraet` mit `{"token", "privat"}`. Beim ersten Mal schickt die App den Auth-Key (Kopfzeile `x-api-key`) und bekommt ein Gerätegeheimnis zurück. Danach schickt sie nur noch dieses Geheimnis (`x-geraet`), und zwar nur, wenn sich etwas ändert. Den Auth-Key sendet sie wieder beim Einschalten, bei einem Kontowechsel oder einer neuen Adresse.
- **Sicherheit:** Der EPUB-Leser führt kein JavaScript aus Büchern aus und lädt nichts außer vom eigenen Server. Ob eine Mitteilung in den privaten Bereich führt, entscheidet die eigene Liste der App. Im App-Umschalter liegt über privaten Inhalten eine Abdeckung, auch über dem Leser.
- Oberfläche auf Deutsch, Englisch ist vorbereitet. Hell- und Dunkelmodus.

Webtoon-Bibliotheken haben in Kavita keinen eigenen Typ. Bibliotheken mit „Webtoon“ im Namen öffnen deshalb automatisch im vertikalen Leser. Unter *Einstellungen → Leser je Bibliothek* lässt sich das für jede Bibliothek festlegen.
- **Entwicklung unterstützen:** freiwilliges Danke per In-App-Kauf (einmalig in drei Stufen oder monatlich), ohne Gegenleistung. Siehe [DATENSCHUTZ.md](DATENSCHUTZ.md).

## Einrichtung in der App

1. Server-Adresse eingeben, z. B. `https://kavita.example.org` oder im Heimnetz `http://192.168.1.10:5000`.
2. Mit Benutzer und Passwort anmelden oder den Auth-Key eintragen (Kavita: *Einstellungen → Auth Keys*).
3. Das Passwort wird nicht gespeichert. Die App merkt sich nur den Auth-Key, und zwar im iOS-Schlüsselbund.

Die App spricht nur die normale Kavita-API an und ändert am Server nichts außer dem eigenen Lesestand. Welche Bibliotheken ein Konto sieht, regelt Kavita. Getestet gegen **Kavita 0.9.1.4**.

## Aufbau

| Pfad | Inhalt |
|---|---|
| `project.yml` | Projektbeschreibung für [XcodeGen](https://github.com/yonaskolb/XcodeGen); die `.xcodeproj` wird daraus erzeugt und liegt nicht im Repo |
| `Blaetterwerk/Kavita/` | API-Client und Datenmodelle |
| `Blaetterwerk/Konto/` | Konten, Schlüsselbund |
| `Blaetterwerk/Ansichten/` | Startseite, Bibliothek, Reihe, Suche, Offline, Einstellungen |
| `Blaetterwerk/Leser/` | Webtoon-, Seiten-, PDF- und EPUB-Leser |
| `Blaetterwerk/Offline/` | Downloads und Lesestand-Warteschlange |
| `werkzeuge/app-symbol.py` | erzeugt das App-Symbol |

Mindestversion: iOS 17. Bundle-ID: `de.drdothouse.Blaetterwerk`.

## Bauen über GitHub Actions

Gebaut wird auf einem macOS-Runner, ein eigener Mac ist nicht nötig (Workflow `.github/workflows/ios.yml`):

- **Jeder Push auf `main` und jeder Pull Request:** Projekt erzeugen, bauen und Unit-Tests im Simulator ausführen.
- **Tag `v*` (z. B. `v0.2.0`) oder manueller Start** (*Actions → iOS → Run workflow*): archivieren und zu TestFlight hochladen. Der Testjob läuft dabei nicht, weil GitHub für jeden Job einen eigenen Mac zuteilen muss. Getestet wird bei jedem Push. Die Versionsnummer kommt aus dem Tag, die Build-Nummer ist die Laufnummer des Workflows.

Lokal auf einem Mac: `brew install xcodegen && xcodegen generate`, dann `Blaetterwerk.xcodeproj` öffnen.

## TestFlight einrichten (einmalig)

1. **App anlegen:** App Store Connect → *Apps* → **+** → *Neue App*, Plattform iOS, Bundle-ID `de.drdothouse.Blaetterwerk`. Ist die Bundle-ID noch nicht auswählbar, vorher unter developer.apple.com → *Certificates, IDs & Profiles → Identifiers* anlegen (keine besonderen Capabilities nötig). Ist der Name vergeben, einen Zusatz wählen, z. B. „Blätterwerk für Kavita“.
2. **API-Schlüssel:** App Store Connect → *Benutzer und Zugriff → Integrationen → App Store Connect API* → Schlüssel mit Rolle **Admin** erzeugen. Die Rolle Admin ist nötig, weil Apple beim Export in der Cloud signiert. Die `.p8`-Datei lässt sich nur einmal herunterladen.
3. **GitHub-Secrets** im Repo unter *Settings → Secrets and variables → Actions* anlegen:

| Secret | Inhalt | Wo zu finden |
|---|---|---|
| `APPLE_TEAM_ID` | Team-ID (10 Zeichen) | developer.apple.com → *Membership* |
| `ASC_KEY_ID` | Schlüssel-ID | App Store Connect → Integrationen, Spalte „Schlüssel-ID“ |
| `ASC_ISSUER_ID` | Issuer-ID (UUID) | App Store Connect → Integrationen, oberhalb der Liste |
| `ASC_KEY_P8` | gesamter Inhalt der `.p8`-Datei, inklusive BEGIN- und END-Zeile | heruntergeladene Datei `AuthKey_XXXX.p8` |

4. Tag setzen (`git tag v0.1.0 && git push --tags`) oder den Workflow manuell starten.
5. In App Store Connect unter *TestFlight* interne Tester bzw. eine Gruppe hinzufügen. Nach der Verarbeitung (5–30 Min.) kommt der Build in der TestFlight-App an.

Es landen keine Zertifikate oder Profile im Repo. Archiviert wird unsigniert, signiert wird beim Export über den API-Schlüssel.

## Probleme und Lösungen

| Problem | Lösung |
|---|---|
| „Benutzername oder Passwort falsch“, obwohl es im Web klappt | Adresse prüfen (mit `http://` oder `https://`, Port). Hinter einem Reverse-Proxy die Adresse ohne `/api` angeben. |
| Im Heimnetz keine Verbindung | Beim ersten Start fragt iOS nach dem Zugriff auf das lokale Netzwerk. Falls abgelehnt: *Einstellungen → Datenschutz → Lokales Netzwerk → Blätterwerk* einschalten. |
| Cover oder Seiten laden nicht, Listen schon | Der Auth-Key wurde in Kavita erneuert oder gelöscht: in der App abmelden und neu anmelden. |
| EPUB-Bilder fehlen hinter dem Reverse-Proxy | Die App biegt Buch-Links auf die eingegebene Adresse um. Wenn das nicht reicht, prüfen, ob der Proxy `/api/book/…` durchlässt. |
| Keine Mitteilungen | In iOS *Einstellungen → Mitteilungen → Blätterwerk* erlauben. In der App unter *Einstellungen → Mitteilungen* muss „Angemeldet als …“ stehen, sonst im Heimnetz aus- und wieder einschalten. Im Protokoll des Mitteilungsdienstes nachsehen. |
| Webtoon öffnet im Seiten-Leser | *Einstellungen → Leser je Bibliothek* auf „Webtoon“ stellen oder in der Reihe über das Menü (⋯) umstellen. |
| TestFlight-Lauf: „Secret … fehlt“ | Secrets wie oben anlegen; die Namen müssen genau stimmen. |
| TestFlight-Lauf: Fehler beim Export „No profiles / Cloud signing“ | Der API-Schlüssel braucht die Rolle Admin, und die App muss in App Store Connect angelegt sein. |
| Lauf „cancelled“ ohne Schritte, Hinweis „not acquired by Runner … capacity constraints“ | GitHub hatte keinen freien Mac. *Re-run failed jobs* oder später erneut starten. |
| TestFlight-Lauf: „bundle version must be higher“ | Workflow erneut starten; die Build-Nummer steigt mit jeder Ausführung. |
| Downloads brechen ab, wenn die App im Hintergrund ist | Geladen wird nur, solange die App offen ist. Die App öffnen, dann geht der Download weiter, oder ihn neu starten. |

## Lizenz

MIT, siehe [LICENSE](LICENSE). Kavita selbst steht unter GPL-3.0. Diese App nutzt nur dessen öffentliche API.
