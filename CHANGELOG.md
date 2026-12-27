# Changelog

All notable changes. Format: [Semantic Versioning](https://semver.org). The text of each release section is shown to users in the in-app update dialog.

## [5.36.2] - 2026-12-27
- Fixed: the label `airguard` on a **sensor** now only chooses which sensors count for its room. Before, a single labelled sensor emptied the device lists of all rooms. A label on a light, plug, heater or blind still limits the device lists.
- DE: Behoben: Das Label `airguard` an einem **Sensor** wählt jetzt nur noch aus, welche Sensoren für seinen Raum zählen. Bisher leerte ein einziger Sensor mit Label die Gerätelisten aller Räume. Ein Label an Lampe, Steckdose, Heizung oder Rollo begrenzt die Gerätelisten weiterhin.

## [5.36.1] - 2026-12-27
- Fixed: **the inside of a device no longer counts as room temperature**, for example the case of an electricity meter or the core of a humidifier. If you want such a sensor to count anyway, give it the label `airguard` in Home Assistant.
- Fixed: the average values of Luftwächter itself no longer appear as a room.
- Fixed: a room whose air sensor is offline is now grey, not red because of the temperature alone.
- Improved: if Luftwächter is installed in Home Assistant, the widget shows the same numbers as there.
- Fixed: the name at the top is no longer cut off next to the two faces.
- DE: Behoben: **Das Innere eines Geräts zählt nicht mehr als Raumtemperatur**, zum Beispiel das Gehäuse eines Stromzählers oder der Kern eines Befeuchters. Soll so ein Sensor trotzdem zählen, gib ihm in Home Assistant das Label `airguard`.
- DE: Behoben: Die Durchschnittswerte von Luftwächter selbst erscheinen nicht mehr als Raum.
- DE: Behoben: Ein Raum, dessen Luftsensor offline ist, ist jetzt grau und nicht mehr allein wegen der Temperatur rot.
- DE: Verbessert: Ist Luftwächter in Home Assistant installiert, zeigt das Widget dieselben Zahlen wie dort.
- DE: Behoben: Der Name oben ist neben den beiden Gesichtern nicht mehr abgeschnitten.

## [5.36.0] - 2026-12-27
- New: **the widget waits while Home Assistant restarts.** It says "Home Assistant is starting" and keeps the last good values, instead of giving advice from half the data. It continues by itself as soon as everything is back.
- Fixed: after a restart the widget could jump to another room because yours was not back yet.
- Fixed: without weather data the widget no longer shows the old weather.
- DE: Neu: **Das Widget wartet, während Home Assistant neu startet.** Es sagt „Home Assistant startet gerade“ und behält die letzten guten Werte, statt aus halben Daten zu raten. Sobald alles wieder da ist, geht es von selbst weiter.
- DE: Behoben: Nach einem Neustart konnte das Widget in einen anderen Raum springen, weil deiner noch nicht wieder da war.
- DE: Behoben: Ohne Wetterdaten zeigt das Widget nicht mehr das alte Wetter.

## [5.35.0] - 2026-12-27
- New: **the look of the guardian family.** The widget now has the colours, faces and fonts of Luftwächter, Blattwächter and Wasserwächter in Home Assistant.
- New: **two small faces at the top right** show how things stand at Blattwächter (plants) and Wasserwächter (watering), if they are installed in your Home Assistant. A yellow or red dot means: have a look. A click opens the guardian in the browser.
- Improved: **plain words.** When a room is too warm, too cold, too dry or too humid, the widget no longer says "All good" but, for example, "Temperature too high: 24.9 °C".
- Improved: if Luftwächter is installed in Home Assistant, the ratings follow the limits you set there. If you picked a sensor for a room in the widget, its own limits stay.
- Fixed: a saved picture of the widget is no longer stretched, and the card about news no longer shows asterisks.
- Improved: line icons instead of emoji in the device panel, and a new help section about the other guardians.
- DE: Neu: **das Aussehen der Wächter-Familie.** Das Widget hat jetzt die Farben, Gesichter und Schriften von Luftwächter, Blattwächter und Wasserwächter in Home Assistant.
- DE: Neu: **zwei kleine Gesichter oben rechts** zeigen, wie es bei Blattwächter (Pflanzen) und Wasserwächter (Gießen) steht, wenn sie in deinem Home Assistant installiert sind. Ein gelber oder roter Punkt heißt: Schau mal nach. Ein Klick öffnet den Wächter im Browser.
- DE: Verbessert: **klare Worte.** Ist ein Raum zu warm, zu kalt, zu trocken oder zu feucht, steht da nicht mehr „Alles in Ordnung“, sondern zum Beispiel „Temperatur zu hoch: 24,9 °C“.
- DE: Verbessert: Ist Luftwächter in Home Assistant installiert, folgen die Bewertungen den Grenzen, die du dort eingestellt hast. Hast du im Widget für einen Raum einen Sensor gewählt, bleiben dort die eigenen Grenzen.
- DE: Behoben: Ein gespeichertes Bild vom Widget ist nicht mehr verzerrt, und die Karte mit den Neuigkeiten zeigt keine Sternchen mehr.
- DE: Verbessert: Linien-Symbole statt Emoji in der Geräte-Fläche und ein neuer Hilfe-Abschnitt über die anderen Wächter.

## [5.34.0] - 2026-11-28
- New: **the mascot is alive.** The face in the main ring breathes very gently (about 3 %) and gives a small cheer when a room's air turns good again (from medium or poor). Switching rooms or starting the widget never triggers a cheer.
- DE: Neu: **das Maskottchen lebt.** Das Gesicht im Hauptring atmet ganz sanft (etwa 3 %) und freut sich kurz, wenn die Luft eines Raums wieder gut wird (von mittel oder schlecht). Raumwechsel und Start lösen keinen Jubel aus.
- Improved: **Reduce motion** and the emoji faces turn the breathing and the cheer off; the setting is the same as before, nothing new to configure.
- DE: Verbessert: **Weniger Bewegung** und die Emoji-Gesichter schalten Atmen und Jubel aus; die Einstellung ist dieselbe wie bisher, es gibt nichts Neues einzustellen.
- Improved: two new self-tests (breathing on and off, cheer only for better air in the same room); the help and the GitHub page mention it.
- DE: Verbessert: zwei neue Selbsttests (Atmen an und aus, Jubel nur bei besserer Luft im selben Raum); Hilfe und GitHub-Seite nennen es.

## [5.33.0] - 2026-11-27
- New: **the Luftwächter mascot.** The face in the main ring (good, medium, poor, no data), the tray icon and the window / taskbar / Alt+Tab icon now show the mascot instead of emoji. The tray icon keeps a small dot in the level colour.
- DE: Neu: **das Luftwächter-Maskottchen.** Das Gesicht im Hauptring (gut, mittel, schlecht, keine Daten), das Symbol im Infobereich und das Fenster-, Taskleisten- und Alt+Tab-Symbol zeigen jetzt das Maskottchen statt Emoji. Das Infobereich-Symbol behält einen kleinen Punkt in der Farbe der Stufe.
- New: right-click → *Emoji faces instead of the mascot* (or key **M**) switches back to the emoji faces and the coloured tray circle. The choice is part of *Back up settings…* and *Reset settings…*.
- DE: Neu: Rechtsklick → *Emoji statt Maskottchen* (oder Taste **M**) schaltet auf die Emoji-Gesichter und den farbigen Kreis im Infobereich zurück. Die Wahl gehört zu *Einstellungen sichern…* und *Einstellungen zurücksetzen…*.
- Improved: screen readers announce the face as "Luftwächter mascot: <level>"; if an image cannot be decoded the emoji is shown instead.
- DE: Verbessert: Screenreader lesen das Gesicht als "Luftwächter-Maskottchen: <Stufe>" vor; lässt sich ein Bild nicht lesen, erscheint das Emoji.
- Improved: three new self-tests (faces, tray icon, key and backup); the help and the GitHub page list the new key. The GitHub page shows the mascot and has a new banner.
- DE: Verbessert: drei neue Selbsttests (Gesichter, Infobereich-Symbol, Taste und Sicherung); Hilfe und GitHub-Seite nennen die neue Taste. Die GitHub-Seite zeigt das Maskottchen und hat ein neues Banner.

## [5.32.0] - 2026-11-27
- New: **shapes next to the colours.** Right-click → *Shapes next to the colours* (or key **Y**) adds ✓ ! ✕ to the rating, in the tooltips and in copied text, so the widget can be read without telling green from red. Off by default.
- New: **Reduce motion** turns off the fades and the pulsing. Off by default.
- New: the window title (taskbar hover, Alt+Tab) starts with a face for the whole house: 🙂 😐 😷.
- New: key **H** hides the widget in the tray, **N** keeps it quiet until tomorrow morning, **R** refreshes (like F5) and **?** opens the help (like F1).
- New: the *Last alerts…* menu entry shows how many alerts are listed, and *Clear the alert list* empties them.
- New: **Reset settings…** (Advanced) restores the defaults after saving a backup to `settings-before-reset.json`. Connection, rooms and history stay.
- New: shapes, reduce motion and the quiet hours are part of *Back up settings…* and *Restore settings…*.
- New: command line switch `-ShowVersion` prints the version and exits.
- Improved: *Copy diagnostics* shows how long the widget has been running, the last good update and the new display options; it warns when quiet hours start and end at the same hour.
- Improved: the in-app help lists the new keys.
- Improved: GitHub page: keyboard table, accessibility paragraph, settings reference and alert guide cover the new options; the contributing guide explains the checks on Linux and macOS.
- Improved: the bug report form asks for the Windows version, how it was installed and whether the demo shows the problem, and has a checklist; the feature form asks which area it concerns.
- Improved: a stale-issue bot closes questions that stay unanswered; release notes link to the full list of changes since the last version.
- Improved: the quality checks now also verify that `CITATION.cff` has the current version, that `-ShowVersion` works, that every letter key of the keyboard handler is in the README table and that every saved setting is documented. Nine more self-tests cover the new features.
- DE: Neu: **Formen neben den Farben.** Rechtsklick → *Formen neben den Farben* (oder Taste **Y**) setzt ✓ ! ✕ vor die Bewertung, auch in Tooltips und kopiertem Text, damit man das Widget ohne Rot-Grün-Unterscheidung lesen kann. Standardmäßig aus.
- DE: Neu: **Weniger Bewegung** schaltet Überblendungen und Pulsieren aus. Standardmäßig aus.
- DE: Neu: Der Fenstertitel (Taskleiste, Alt+Tab) beginnt mit einem Gesicht für das ganze Haus: 🙂 😐 😷.
- DE: Neu: Taste **H** blendet das Widget im Infobereich aus, **N** hält es bis morgen früh still, **R** aktualisiert (wie F5) und **?** öffnet die Hilfe (wie F1).
- DE: Neu: Der Menüpunkt *Letzte Hinweise…* zeigt, wie viele Hinweise gelistet sind, und *Hinweisliste leeren* leert sie.
- DE: Neu: **Einstellungen zurücksetzen…** (Erweitert) stellt die Standardwerte nach einer Sicherung in `settings-before-reset.json` wieder her. Verbindung, Räume und Verlauf bleiben.
- DE: Neu: Formen, weniger Bewegung und Ruhezeit gehören zu *Einstellungen sichern…* und *Einstellungen wiederherstellen…*.
- DE: Neu: Der Kommandozeilen-Schalter `-ShowVersion` gibt die Version aus und beendet sich.
- DE: Verbessert: *Diagnose kopieren* zeigt, wie lange das Widget läuft, das letzte gute Update und die neuen Anzeigeoptionen; sie warnt, wenn Ruhezeit-Beginn und -Ende dieselbe Stunde sind.
- DE: Verbessert: Die Hilfe im Widget nennt die neuen Tasten.
- DE: Verbessert: GitHub-Seite: Tastentabelle, Absatz zur Barrierefreiheit, Einstellungsreferenz und Hinweis-Anleitung decken die neuen Optionen ab; die Mitwirken-Anleitung erklärt die Prüfungen unter Linux und macOS.
- DE: Verbessert: Das Fehlerformular fragt nach Windows-Version, Installationsweg und ob die Demo das Problem zeigt und hat eine Checkliste; das Ideen-Formular fragt nach dem Bereich.
- DE: Verbessert: Ein Bot schließt unbeantwortete Fragen; die Versionshinweise verlinken auf alle Änderungen seit der letzten Version.
- DE: Verbessert: Die Qualitätsprüfungen kontrollieren jetzt auch, ob `CITATION.cff` die aktuelle Version hat, ob `-ShowVersion` funktioniert, ob jede Buchstabentaste der Tastaturbehandlung in der README-Tabelle steht und ob jede gespeicherte Einstellung dokumentiert ist. Neun weitere Selbsttests decken die neuen Funktionen ab.

## [5.31.0] - 2026-11-27
- New: **one source of truth.** If the Luftwächter integration is installed in Home Assistant, the widget shows the integration's advice (including the close-window, rain and reminder logic) so desktop and phone never disagree. Without the integration, or with `"useIntegration": false` in the settings file, the widget uses its own built-in logic as before.
- DE: Neu: **eine gemeinsame Quelle.** Ist die Luftwächter-Integration in Home Assistant installiert, zeigt das Widget deren Rat (mit Fenster-schließen-, Regen- und Erinnerungslogik), damit Desktop und Handy nie widersprüchlich sind. Ohne die Integration oder mit `"useIntegration": false` in der Einstellungsdatei nutzt das Widget wie bisher seine eigene Logik.

## [5.30.0] - 2026-11-27
- New: **rain sensor.** If Home Assistant has a binary sensor whose name ends in rain or Regen (for example *Solar Rain Sensor #2 Rain*), the widget uses it. With rain, an open window with good air says "Please close the window", and a closed room that needs fresh air says "Do not ventilate yet, it is raining" (unless the air is already stale). Without a rain sensor everything works as before, using the weather.
- DE: Neu: **Regensensor.** Hat Home Assistant einen Binärsensor, dessen Name auf rain oder Regen endet (zum Beispiel *Solar Rain Sensor #2 Rain*), nutzt das Widget ihn. Bei Regen meldet ein offenes Fenster mit guter Luft „Bitte Fenster schließen“, und ein geschlossener Raum, der frische Luft braucht, meldet „Jetzt noch nicht lüften, es regnet“ (außer die Luft ist schon verbraucht). Ohne Regensensor bleibt alles wie bisher über das Wetter.

## [5.29.0] - 2026-11-27
- New: **smarter "close the window" advice.** A window that is open while the air is good again (CO₂ below 1000 ppm) now says "Please close the window" once it has been open 5 minutes or more and it is below 10 °C outside, or as soon as it rains. The text shows how long the window has been open.
- Window contacts are found more reliably: device class window or opening, and door contacts whose name says window or Fenster.
- Nothing is switched automatically; only the advice changes.
- DE: Neu: **klügerer Rat „Fenster schließen“.** Ein offenes Fenster bei wieder guter Luft (CO₂ unter 1000 ppm) meldet jetzt „Bitte Fenster schließen“, wenn es seit 5 Minuten oder länger offen ist und draußen weniger als 10 °C sind, oder sobald es regnet. Der Text zeigt, wie lange das Fenster offen ist.
- DE: Fensterkontakte werden besser erkannt: Geräteklasse Fenster oder Öffnung sowie Türkontakte, deren Name Fenster oder window enthält.
- DE: Es wird nichts automatisch geschaltet; es ändert sich nur der Rat.

## [5.28.0] - 2026-11-26
- New: an optional **Buy me a coffee** link in the About box and the right-click menu, a *Sponsor* button on the GitHub page and a "Support the project" section in the README. The widget never asks, never pops up and sends nothing.
- DE: Neu: ein freiwilliger **Kaffee-Link** im „Über“-Fenster und im Rechtsklick-Menü, ein *Sponsor*-Button auf der GitHub-Seite und der Abschnitt „Support the project“ in der README. Das Widget fragt nie nach, blendet nichts ein und sendet nichts.

## [5.27.0] - 2026-11-26
- New: **Quiet hours** are adjustable (right-click → *Quiet hours*: 22–7, 23–6, 21–8, 20–9 or off). Before they were fixed at 22:00–07:00.
- New: key **A** and Advanced → **Last alerts…** list the last 15 window advice changes, also those that came during quiet time.
- New: Advanced → **Send a test alert** plays the sound and shows a balloon, so you can check that alerts reach you.
- Improved: the sound that ends a ventilation run also respects quiet hours.
- Improved: quiet hours are saved, included in *Back up settings…* and shown in the diagnostics.
- Repaired: a damaged `config.json` is kept as `config.json.bad` instead of being silently ignored.
- Improved: the log's first line now names the PowerShell version, which helps with problem reports.
- Improved: GitHub page with an *Alerts and quiet hours* section, a new troubleshooting row and FAQ answer, key **A** in the keyboard table and the new guide `docs/ALERTS.md`; `docs/SETTINGS.md` lists the new settings.
- Improved: four more self-tests (quiet hours across midnight, preset steps, alert list limit, saved quiet settings).
- DE: Neu: **Ruhezeit** ist einstellbar (Rechtsklick → *Ruhezeit*: 22–7, 23–6, 21–8, 20–9 oder aus). Vorher fest 22:00–07:00.
- DE: Neu: Taste **A** und Erweitert → **Letzte Hinweise…** listen die letzten 15 Lüftungshinweise, auch die aus der Ruhezeit.
- DE: Neu: Erweitert → **Testhinweis senden** spielt den Ton und zeigt eine Sprechblase, so lässt sich prüfen, ob Hinweise ankommen.
- DE: Verbessert: Der Ton am Ende eines Lüftungslaufs beachtet jetzt ebenfalls die Ruhezeit.
- DE: Verbessert: Die Ruhezeit wird gespeichert, in *Einstellungen sichern…* mitgenommen und in der Diagnose genannt.
- DE: Repariert: Eine beschädigte `config.json` wird als `config.json.bad` aufgehoben statt stillschweigend ignoriert.
- DE: Verbessert: Die erste Protokollzeile nennt jetzt die PowerShell-Version, das hilft bei Problemmeldungen.
- DE: Verbessert: GitHub-Seite mit Abschnitt *Hinweise und Ruhezeit*, neuer Fehlerhilfe-Zeile und FAQ-Antwort, Taste **A** in der Tastentabelle und neuer Anleitung `docs/ALERTS.md`; `docs/SETTINGS.md` nennt die neuen Einstellungen.
- DE: Verbessert: Vier weitere Selbsttests (Ruhezeit über Mitternacht, Voreinstellungs-Schritte, Listenlimit, gespeicherte Ruhezeit).

## [5.26.0] - 2026-11-26
- New: keys **W** (weather row open / closed) and **E** (save history as CSV). The help lists them.
- New: **Snap to screen edges** can be switched off, and **Start hidden in the tray** lets the widget start quietly next to the clock.
- New: the tray menu has **Transparency** and **Lock position**.
- New: **Report a problem…** (Advanced) copies the diagnostics and opens the GitHub form, so a report always comes with the facts.
- Repaired: settings are saved safely (written to a temporary file first), so a crash or power cut can no longer leave half a file.
- Repaired: a damaged settings file is kept as `state.json.bad` and the widget starts fresh instead of silently ignoring it.
- Repaired: the log is kept as `protokoll.txt.old` when it grows past 100 KB instead of being deleted, so the cause of a problem is not lost.
- Improved: "Copy diagnostics" reports the new window options and the size of the settings and log files.
- Improved: GitHub page with three new troubleshooting rows, three new FAQ answers, a keyboard table with the new keys and a link to the new settings reference (`docs/SETTINGS.md`).
- Improved: `.editorconfig`, a clearer issue chooser (FAQ and security links) and a longer contributing checklist.
- Improved: four more self-tests (safe save, damaged file, log rotation, new options saved).
- DE: Neu: Tasten **W** (Wetterzeile auf / zu) und **E** (Verlauf als CSV speichern). Die Hilfe nennt sie.
- DE: Neu: **An Bildschirmrändern einrasten** lässt sich ausschalten, und **Beim Start im Infobereich bleiben** startet das Widget leise neben der Uhr.
- DE: Neu: Das Symbol-Menü im Infobereich hat **Durchsichtigkeit** und **Position sperren**.
- DE: Neu: **Problem melden…** (Erweitert) kopiert die Diagnose und öffnet das GitHub-Formular, damit jede Meldung die Fakten enthält.
- DE: Repariert: Einstellungen werden sicher gespeichert (erst in eine temporäre Datei), ein Absturz oder Stromausfall hinterlässt keine halbe Datei mehr.
- DE: Repariert: Eine beschädigte Einstellungsdatei wird als `state.json.bad` aufgehoben, das Widget startet frisch, statt sie stillschweigend zu ignorieren.
- DE: Repariert: Das Protokoll wird ab 100 KB als `protokoll.txt.old` aufgehoben statt gelöscht, die Ursache eines Problems geht nicht verloren.
- DE: Verbessert: „Diagnose kopieren“ nennt die neuen Fenster-Optionen und die Größe der Einstellungs- und Protokolldatei.
- DE: Verbessert: GitHub-Seite mit drei neuen Fehlersuche-Zeilen, drei neuen FAQ-Antworten, den neuen Tasten und einem Link zur Einstellungs-Referenz (`docs/SETTINGS.md`).
- DE: Verbessert: `.editorconfig`, übersichtlichere Ticket-Auswahl (FAQ- und Sicherheits-Links) und längere Checkliste für Mitwirkende.
- DE: Verbessert: Vier weitere Selbsttests (sicheres Speichern, beschädigte Datei, Protokoll-Wechsel, neue Optionen gespeichert).

## [5.25.0] - 2026-11-26
- New: **Fully opaque on hover**: a see-through widget turns solid while the mouse is over it (on by default, switch in the right-click menu).
- New: **Back up settings…** and **Restore settings…** (Advanced) save and load your look as a small file in Documents. Only known options with valid values are accepted; the Home Assistant token is never included.
- New: key **P** keeps the widget on top (or not). The help lists it.
- Improved: "Copy diagnostics" also reports the window options (transparency, lock, taskbar, hover).
- Improved: GitHub page with a command-line table, a "Verify your download" section and updated window options.
- Improved: SECURITY page explains what a settings backup contains.
- Improved: two more self-tests (settings backup and restore including bad files, opaque on hover).
- DE: Neu: **Bei Mausberührung voll deckend**: ein durchsichtiges Widget wird fest, solange die Maus darüber ist (standardmäßig an, im Rechtsklick-Menü schaltbar).
- DE: Neu: **Einstellungen sichern…** und **Einstellungen wiederherstellen…** (Erweitert) speichern und laden dein Aussehen als kleine Datei in „Dokumente“. Es werden nur bekannte Optionen mit gültigen Werten angenommen; das Home-Assistant-Token ist nie enthalten.
- DE: Neu: Taste **P** hält das Widget im Vordergrund (oder nicht). Die Hilfe nennt sie.
- DE: Verbessert: „Diagnose kopieren“ nennt auch die Fenster-Optionen (Durchsichtigkeit, Sperre, Taskleiste, Mausberührung).
- DE: Verbessert: GitHub-Seite mit Befehlszeilen-Tabelle, Abschnitt „Download prüfen“ und aktualisierten Fenster-Optionen.
- DE: Verbessert: Die Sicherheitsseite erklärt, was eine Einstellungs-Sicherung enthält.
- DE: Verbessert: Zwei weitere Selbsttests (Sichern und Wiederherstellen inkl. fehlerhafter Dateien, voll deckend bei Mausberührung).

## [5.24.0] - 2026-11-25
- New: **Transparency** (right-click or key O): 100, 85 or 70 %. Your choice is remembered.
- New: **Lock position** so the widget cannot be dragged by accident.
- New: **Show in the taskbar** can be switched off (the tray icon stays).
- New: **Start with Windows** in Advanced adds or removes the autostart shortcut.
- Improved: the picture and fade animations respect your transparency.
- Improved: GitHub page with a "Window options" section, a table of where settings are stored and a diagram of how the pieces connect.
- Improved: the help lists the new key O.
- Improved: three more self-tests (transparency steps, taskbar and lock, autostart toggle).
- DE: Neu: **Durchsichtigkeit** (Rechtsklick oder Taste O): 100, 85 oder 70 %. Die Wahl wird gemerkt.
- DE: Neu: **Position sperren**, damit das Widget nicht versehentlich verschoben wird.
- DE: Neu: **In der Taskleiste anzeigen** lässt sich ausschalten (das Symbol im Infobereich bleibt).
- DE: Neu: **Mit Windows starten** unter Erweitert legt die Autostart-Verknüpfung an oder entfernt sie.
- DE: Verbessert: Bild und Einblend-Animation beachten deine Durchsichtigkeit.
- DE: Verbessert: GitHub-Seite mit Abschnitt „Fenster-Optionen“, Tabelle, wo Einstellungen liegen, und einem Schaubild der Bestandteile.
- DE: Verbessert: Die Hilfe nennt die neue Taste O.
- DE: Verbessert: Drei weitere Selbsttests (Durchsichtigkeit, Taskleiste und Sperre, Autostart).

## [5.23.0] - 2026-11-25
- New: keys L (switch language), U (check for updates) and Home / End (first / last room). The help lists them.
- New: when the widget shows "Offline", hover the text for what to check first (Home Assistant running? PC on the home network?) and how to get help.
- New: "Copy diagnostics" also lists config warnings (for example a refresh time outside the allowed range or an address without http://) and the last error, with web addresses replaced by "<address>".
- Improved: GitHub page with a keyboard shortcut table, system requirements and a list of what is in the download.
- Improved: "Cite this repository" on GitHub (`CITATION.cff`).
- Improved: the build checks fail when a menu text is defined but never used, so dead menu entries cannot pile up.
- Improved: three more self-tests (config warnings, scrubbed last error, offline hint).
- DE: Neu: Tasten L (Sprache wechseln), U (nach Updates suchen) und Pos1 / Ende (erster / letzter Raum). Die Hilfe nennt sie.
- DE: Neu: Zeigt das Widget „Offline“, steht beim Darüberfahren, was zuerst zu prüfen ist (läuft Home Assistant? ist der PC im Heimnetz?) und wie man Hilfe bekommt.
- DE: Neu: „Diagnose kopieren“ nennt auch Konfigurations-Warnungen (z. B. eine Aktualisierungszeit außerhalb des erlaubten Bereichs oder eine Adresse ohne http://) und den letzten Fehler; Webadressen werden durch „<address>“ ersetzt.
- DE: Verbessert: GitHub-Seite mit Tastenkürzel-Tabelle, Systemanforderungen und einer Liste, was im Download steckt.
- DE: Verbessert: „Diese Software zitieren“ auf GitHub (`CITATION.cff`).
- DE: Verbessert: Die Prüfungen schlagen fehl, wenn ein Menütext definiert, aber nie benutzt wird. Tote Menüeinträge sammeln sich so nicht an.
- DE: Verbessert: Drei weitere Selbsttests (Konfigurations-Warnungen, bereinigter letzter Fehler, Offline-Hinweis).

## [5.22.2] - 2026-11-25
- Fixed: the version line at the bottom of the widget showed an old date (22.11.2026). It now shows the date of the release, and the build checks make sure it can never be out of date again.
- DE: Behoben: Die Versionszeile unten im Widget zeigte ein altes Datum (22.11.2026). Sie zeigt jetzt das Datum der Version, und die Prüfungen stellen sicher, dass es nie wieder veraltet ist.

## [5.22.1] - 2026-11-25
- Fixed: "Save a picture of the widget" and "Copy a picture of the widget" cut off the right and bottom part when the widget was shown larger than the smallest size. The picture now always shows the whole widget, sharp at twice the size.
- DE: Behoben: „Bild vom Widget speichern“ und „Bild vom Widget kopieren“ schnitten rechts und unten ab, wenn das Widget größer als die kleinste Größe war. Das Bild zeigt jetzt immer das ganze Widget, scharf in doppelter Größe.

## [5.22.0] - 2026-11-25
- New: right-click → "Save a picture of the widget (PNG)" saves a sharp, double-size picture to your Pictures folder and shows it in Explorer. Handy for showing the air to family or in a bug report.
- New: right-click → "Copy a picture of the widget" puts the same picture on the clipboard, ready to paste into a chat or mail.
- New: right-click → "About Luftwächter…" shows the version, licence, project page and what data the widget uses (only your Home Assistant and the GitHub update check, no telemetry).
- New: keys G (open Home Assistant), Ctrl+Shift+S (save picture) and Ctrl+Shift+D (copy diagnostics). The help lists them.
- Improved: the GitHub page has a Privacy section and a FAQ (second PC, offline use, what leaves your PC, uninstall), in English and German.
- Improved: SECURITY.md explains how downloads are verified and what the widget sends where.
- Improved: the GitHub checks run with read-only permissions and cancel older runs when you push again, and they verify that no self-test name is used twice.
- Improved: three more self-tests (About text, picture file is a real PNG, picture on the clipboard).
- DE: Neu: Rechtsklick → „Bild vom Widget speichern (PNG)“ legt ein scharfes Bild in doppelter Größe in „Bilder“ ab und zeigt es im Explorer. Praktisch, um die Luft der Familie oder in einem Fehlerbericht zu zeigen.
- DE: Neu: Rechtsklick → „Bild vom Widget kopieren“ legt dasselbe Bild in die Zwischenablage, bereit zum Einfügen in Chat oder Mail.
- DE: Neu: Rechtsklick → „Über Luftwächter…“ zeigt Version, Lizenz, Projektseite und welche Daten das Widget nutzt (nur dein Home Assistant und die GitHub-Update-Prüfung, keine Telemetrie).
- DE: Neu: Tasten G (Home Assistant öffnen), Strg+Umschalt+S (Bild speichern) und Strg+Umschalt+D (Diagnose kopieren). Die Hilfe nennt sie.
- DE: Verbessert: Die GitHub-Seite hat einen Datenschutz-Abschnitt und eine FAQ (zweiter PC, Betrieb ohne Netz, was den PC verlässt, Deinstallation), auf Deutsch und Englisch.
- DE: Verbessert: SECURITY.md erklärt, wie Downloads geprüft werden und was das Widget wohin sendet.
- DE: Verbessert: Die GitHub-Prüfungen laufen mit reinen Leserechten, brechen ältere Läufe bei neuem Push ab und prüfen, dass kein Selbsttest-Name doppelt vorkommt.
- DE: Verbessert: Drei weitere Selbsttests (Über-Text, Bilddatei ist ein echtes PNG, Bild in der Zwischenablage).

## [5.21.0] - 2026-11-25
- New: right-click → "What's new? (release notes)" opens the notes of your version on GitHub.
- New: right-click → "Report a problem or suggest an idea (GitHub)" opens the issue form.
- New: right-click → More → "Open the data folder" opens the folder with your settings and log in Explorer.
- New: the tray icon menu has "Open Home Assistant" (when connected).
- Improved: "Copy diagnostics" also lists the time zone, autostart, whether Home Assistant is set up, tray and quiet time, so most problems can be understood from one paste.
- Improved: bug reports and feature requests are now GitHub forms with the right questions (version, connection mode, diagnostics), so reports arrive complete.
- Improved: the repository keeps the right line endings automatically (Windows scripts stay CRLF, even when edited on another system).
- Improved: the build checks also look for broken links between the documents, and the checks can be started by hand on GitHub.
- Improved: a "Quick start in 3 steps" and contents list at the top of the README, a SUPPORT page that says where to ask what, and an updated contributing guide.
- Improved: two more self-tests cover the new menu items and the richer diagnostics.
- DE: Neu: Rechtsklick → „Was ist neu? (Versionshinweise)“ öffnet die Hinweise deiner Version auf GitHub.
- DE: Neu: Rechtsklick → „Problem melden oder Idee vorschlagen (GitHub)“ öffnet das Meldeformular.
- DE: Neu: Rechtsklick → Erweitert → „Datenordner öffnen“ zeigt den Ordner mit Einstellungen und Protokoll im Explorer.
- DE: Neu: Das Tray-Menü hat „Home Assistant öffnen“ (wenn verbunden).
- DE: Verbessert: „Diagnose kopieren“ nennt jetzt auch Zeitzone, Autostart, ob Home Assistant eingerichtet ist, Tray und Ruhezeit. So lassen sich die meisten Probleme aus einem Einfügen verstehen.
- DE: Verbessert: Fehlermeldungen und Wünsche sind jetzt GitHub-Formulare mit den richtigen Fragen (Version, Verbindung, Diagnose). Meldungen kommen so vollständig an.
- DE: Verbessert: Das Repository behält die richtigen Zeilenenden automatisch (Windows-Skripte bleiben CRLF, auch wenn sie auf einem anderen System bearbeitet werden).
- DE: Verbessert: Die Prüfungen suchen auch kaputte Verweise zwischen den Dokumenten und lassen sich auf GitHub von Hand starten.
- DE: Verbessert: „Schnellstart in 3 Schritten“ und Inhaltsverzeichnis oben in der README, eine SUPPORT-Seite, die sagt, wo man was fragt, und ein aktualisierter Leitfaden zum Mitmachen.
- DE: Verbessert: Zwei weitere Selbsttests decken die neuen Menüpunkte und die ausführlichere Diagnose ab.

## [5.20.0] - 2026-11-25
- New: right-click → More → "Open Home Assistant in the browser" and "Open the Luftwächter panel in Home Assistant" (only shown when you are connected to Home Assistant). The panel is the full-size view from the Luftwächter integration.
- New: right-click → More → "Copy diagnostics (for support)" copies the version, Windows and PowerShell version, mode, room count and the last 20 log lines, so a bug report needs one paste. It never includes your token or your Home Assistant address. Glance over the log lines before posting them publicly.
- Improved: the More submenu is grouped so the Home Assistant entries sit together at the top.
- Improved: the build checks are stricter (every text in the menu has a German and an English version, line endings, German release notes) and two new tests cover the new menu items, so mistakes are caught before a release.
- Improved: release pages now say how to install and how to verify the download with the checksum file. The GitHub page got a "which one do I need" table, badges and a troubleshooting section, and links to the Home Assistant integration.
- DE: Neu: Rechtsklick → Erweitert → „Home Assistant im Browser öffnen“ und „Luftwächter-Ansicht in Home Assistant öffnen“ (nur sichtbar, wenn du mit Home Assistant verbunden bist). Die Ansicht ist die Vollbild-Seite der Luftwächter-Integration.
- DE: Neu: Rechtsklick → Erweitert → „Diagnose kopieren (für Support)“ kopiert Version, Windows- und PowerShell-Version, Modus, Raumanzahl und die letzten 20 Protokollzeilen. So genügt bei einem Fehlerbericht ein Einfügen. Dein Token und deine Home-Assistant-Adresse sind nie enthalten. Schau die Protokollzeilen vor dem öffentlichen Posten kurz an.
- DE: Verbessert: Das Untermenü ist gruppiert, die Home-Assistant-Einträge stehen zusammen oben.
- DE: Verbessert: Die Prüfungen vor einer Version sind strenger (jeder Menütext hat Deutsch und Englisch, Zeilenenden, deutsche Versionshinweise) und zwei neue Tests decken die neuen Menüpunkte ab, damit Fehler vor dem Release auffallen.
- DE: Verbessert: Die Release-Seite erklärt jetzt Installation und Prüfsummen-Kontrolle. Die GitHub-Seite hat eine „Was brauche ich?“-Tabelle, Abzeichen und eine Hilfe bei Problemen und verweist auf die Home-Assistant-Integration.

## [5.19.0] - 2026-11-24
- New: the help now explains each of the four readings (CO₂, fine dust, temperature, humidity): what it is, which limits the widget uses, common causes of poor values and what helps.
- New: help sections fold open and closed with a click on the heading, plus "Expand all" and "Collapse all". The long list is now easy to scan.
- New: each reading's heading in the help shows the current value and rating, e.g. "CO₂ (carbon dioxide) · now 820 ppm (good)".
- New: right-click a value tile and the help opens directly at its explanation.
- Fixed: chart lines, chart captions and tile tooltips now match the limits the widget really uses (fine dust line at 20 instead of 15, humidity 30 to 60 %, CO₂ fair up to 1500, temperature 17 to 23 °C). Some of these were wrong since 5.16.
- DE: Neu: Die Hilfe erklärt jetzt jeden der vier Messwerte (CO₂, Feinstaub, Temperatur, Luftfeuchte): was er ist, welche Grenzen das Widget nutzt, häufige Ursachen für schlechte Werte und was hilft.
- DE: Neu: Hilfe-Abschnitte klappen per Klick auf die Überschrift auf und zu, dazu „Alle aufklappen“ und „Alle zuklappen“. Die lange Liste ist jetzt übersichtlich.
- DE: Neu: Die Überschrift jedes Messwerts in der Hilfe zeigt den aktuellen Wert und die Bewertung, z. B. „CO₂ (Kohlendioxid) · jetzt 820 ppm (Gut)“.
- DE: Neu: Rechtsklick auf eine Wert-Kachel öffnet die Hilfe direkt bei ihrer Erklärung.
- DE: Behoben: Kurven-Linien, Kurven-Beschriftungen und Kachel-Hinweise passen jetzt zu den Grenzen, die das Widget wirklich nutzt (Feinstaub-Linie bei 20 statt 15, Luftfeuchte 30 bis 60 %, CO₂ mittel bis 1500, Temperatur 17 bis 23 °C). Einige waren seit 5.16 falsch.

## [5.18.0] - 2026-11-24
- New: the size picker is now a clear button row. The current size is highlighted and each choice is a bigger target to click.
- New: buttons, value tiles and room buttons glow softly when the mouse is over them, so you see what you can click.
- New: switching rooms and bringing the widget back fades in smoothly instead of jumping.
- Improved: the right-click menu is sorted into groups (view, alerts, data, window, help). Rarely used items moved into "More".
- Improved: tooltips for the size choices, the time, and the open/close buttons of the device panel and help.
- DE: Neu: Die Größenwahl ist jetzt eine klare Knopfreihe. Die aktuelle Größe ist hervorgehoben und jede Auswahl ist ein größeres Ziel zum Anklicken.
- DE: Neu: Knöpfe, Wert-Kacheln und Raum-Knöpfe leuchten sanft, wenn die Maus darüber ist. So siehst du, was du anklicken kannst.
- DE: Neu: Beim Raumwechsel und beim Zurückholen des Widgets blendet es weich ein, statt zu springen.
- DE: Verbessert: Das Rechtsklick-Menü ist in Gruppen sortiert (Ansicht, Hinweise, Daten, Fenster, Hilfe). Selten genutzte Punkte stehen unter „Erweitert“.
- DE: Verbessert: Hinweistexte für die Größenwahl, die Uhrzeit und die Schließen-Knöpfe von Geräte-Fenster und Hilfe.

## [5.17.1] - 2026-11-24
- Fixed: the tray icon tooltip could be too long for Windows when another room had worse air, so the tray icon stopped updating. The text is now shortened to fit. This also fixes the problem that came with 5.16.0.
- DE: Behoben: Der Hinweis am Symbol in der Taskleiste konnte für Windows zu lang werden, wenn ein anderer Raum schlechtere Luft hatte, und das Symbol wurde nicht mehr aktualisiert. Der Text wird jetzt passend gekürzt. Das behebt auch das Problem, das mit 5.16.0 kam.
- Everything from 5.17.0 below is included in this release.
- DE: Alles aus 5.17.0 weiter unten ist in diesem Release enthalten.

## [5.17.0] - 2026-11-24
- New: hover a room button to see its CO₂ value and rating without switching to it.
- New: the window title (taskbar, Alt+Tab) shows the state of the whole house, e.g. "2 of 5 rooms poor".
- New: keys 1 to 9 jump straight to that room.
- New: "Copy all rooms" in the menu, or Ctrl+Shift+C, copies a one-line-per-room overview for a message.
- Improved: screen readers such as Narrator now read the room, rating and advice, and the room buttons by name.
- DE: Neu: Fährst du über einen Raum-Knopf, siehst du CO₂-Wert und Bewertung, ohne den Raum zu wechseln.
- DE: Neu: Der Fenstertitel (Taskleiste, Alt+Tab) zeigt den Zustand des ganzen Hauses, z. B. „2 von 5 Räumen schlecht“.
- DE: Neu: Die Tasten 1 bis 9 springen direkt zum jeweiligen Raum.
- DE: Neu: „Alle Räume kopieren“ im Menü oder Strg+Umschalt+C kopiert eine Übersicht mit einer Zeile pro Raum für eine Nachricht.
- DE: Verbessert: Bildschirmleser wie der Sprachausgabe-Assistent lesen Raum, Bewertung und Rat vor, und die Raum-Knöpfe mit Namen.

## [5.16.0] - 2026-11-24
- New: move the mouse over the curve and the line shows the time and value of that point, e.g. "07:40 · 169 µg".
- New: the daily summary of dust, temperature and humidity now names the times of the lowest and highest value.
- New: the tray icon tooltip also names the room with the worst air when it is worse than the one you are looking at.
- Improved: the four value tiles explain on hover what counts as good, fair or bad.
- Improved: the widget polls three times slower while it is minimized, which saves battery and network, and refreshes at once when you bring it back.
- DE: Neu: Fährst du mit der Maus über die Kurve, zeigt eine Linie Uhrzeit und Wert dieses Punkts, z. B. „07:40 · 169 µg“.
- DE: Neu: Die Tagesübersicht für Feinstaub, Temperatur und Luftfeuchte nennt jetzt auch die Uhrzeit des niedrigsten und des höchsten Werts.
- DE: Neu: Der Hinweis am Symbol in der Taskleiste nennt auch den Raum mit der schlechtesten Luft, wenn er schlechter ist als der, den du gerade ansiehst.
- DE: Verbessert: Die vier Wert-Kacheln erklären beim Darüberfahren, was gut, mittel oder schlecht ist.
- DE: Verbessert: Solange das Widget minimiert ist, fragt es dreimal seltener ab. Das spart Akku und Netz. Beim Zurückholen aktualisiert es sofort.

## [5.15.0] - 2026-11-23
- New: "Quiet until tomorrow morning" in the menu and the tray icon menu. Mutes alerts until 07:00.
- New: quiet time is remembered. If you restart the widget or the PC, it stays quiet until the set time.
- New: more shortcuts. Ctrl+C copies the readings, Q switches quiet time on/off, T switches the theme, F1 opens help.
- Fixed: if a screen is unplugged or the resolution changes, the widget no longer ends up off-screen. It moves back by itself.
- Fixed: the tray icon turns grey and says "offline" when the connection is lost, instead of showing the last colour.
- DE: Neu: „Ruhe bis morgen früh“ im Menü und im Menü am Taskleisten-Symbol. Schaltet Hinweise bis 7:00 Uhr stumm.
- DE: Neu: Die Ruhezeit wird gemerkt. Nach einem Neustart von Widget oder PC bleibt es bis zur eingestellten Zeit ruhig.
- DE: Neu: Mehr Tastenkürzel. Strg+C kopiert die Werte, Q schaltet Ruhe an/aus, T wechselt das Design, F1 öffnet die Hilfe.
- DE: Behoben: Wird ein Bildschirm abgesteckt oder die Auflösung geändert, landet das Widget nicht mehr außerhalb des Bildes. Es holt sich selbst zurück.
- DE: Behoben: Das Symbol in der Taskleiste wird bei Verbindungsverlust grau und zeigt „offline“, statt die letzte Farbe zu behalten.

## [5.14.0] - 2026-11-23
- New: weekly score. Next to today's score the simple view shows how good the air was over the last 7 days, e.g. "week: 85 %".
- New: scroll the mouse wheel over the room buttons to switch rooms.
- New: right-click, "Copy readings" puts the current room's values and advice on the clipboard, ready to paste into a message.
- New: the tray icon menu has "Refresh now" and "Quiet for 1 hour", and its texts follow the widget language.
- Fixed: edge snapping now works on every monitor, also with display scaling, not only on the main screen.
- DE: Neu: Wochennote. Neben der Tagesnote zeigt die einfache Ansicht, wie gut die Luft in den letzten 7 Tagen war, z. B. „Woche: 85 %“.
- DE: Neu: Mit dem Mausrad über den Raum-Knöpfen wechselst du den Raum.
- DE: Neu: Rechtsklick → „Werte kopieren“ legt die Werte und den Rat des Raums in die Zwischenablage, fertig zum Einfügen in eine Nachricht.
- DE: Neu: Das Menü am Symbol in der Taskleiste hat „Jetzt aktualisieren“ und „Ruhe für 1 Stunde“ und folgt der Sprache des Widgets.
- DE: Behoben: Das Einrasten an den Rändern klappt jetzt auf jedem Bildschirm, auch mit Skalierung, nicht nur auf dem Hauptbildschirm.

## [5.13.0] - 2026-11-22
- New: keyboard. Click the widget once, then ← / → switches rooms, D switches simple/details, + / − resizes, F5 refreshes, Esc closes help and the device panel.
- New: the widget snaps to the screen edges when you move it close to them.
- New: while quiet time is on, the header shows "🔕 Quiet until 23:30", so you know alerts are muted.
- Improved: without a connection the widget says when the last values came in, e.g. "Last values from 22:31 (6 min ago)".
- Improved: "What's new" and the update window now show German notes in the German view.
- Quality: every push now starts the widget on Windows with demo data and checks every view automatically.
- DE: Neu: Tastatur. Einmal ins Widget klicken, dann: ← / → anderer Raum, D einfache Ansicht oder Details, + / − Größe, F5 aktualisieren, Esc schließt Hilfe und Geräte-Fenster.
- DE: Neu: Das Widget rastet beim Verschieben an den Bildschirmrändern ein.
- DE: Neu: Während der Ruhezeit steht oben „🔕 Ruhe bis 23:30“, damit du weißt, dass Hinweise stumm sind.
- DE: Besser: Ohne Verbindung zeigt das Widget, wann die letzten Werte kamen, z. B. „Letzte Werte von 22:31 (vor 6 Min)“.
- DE: Besser: „Neu in dieser Version“ und das Update-Fenster zeigen die Hinweise jetzt auf Deutsch.
- DE: Qualität: Bei jeder Änderung startet GitHub das Widget automatisch unter Windows und prüft alle Ansichten.

## [5.12.0] - 2026-11-22
- New: after an update, a small card at the top shows what is new in this version, so you never have to look it up. It shows once and goes away with "Got it".

## [5.11.0] - 2026-11-22
- New: export. Right-click, "Save history as CSV" writes the last 7 days (CO₂, fine dust, temperature, humidity, every 10 minutes, all rooms) to a CSV file in your Documents folder and shows it in Explorer. It opens directly in Excel.

## [5.10.0] - 2026-11-22
- New: double-click the title to switch between the simple view and the details view (the Details button still works).
- Docs: screenshots on the GitHub page now show the solid day and night design.

## [5.9.1] - 2026-11-22
- Changed: the title area at the top no longer opens GitHub, so you can grab it and move the window without surprises. The GitHub link stays in the footer.

## [5.9.0] - 2026-11-22
- New: quiet time. Right-click, "Quiet for 1 hour" silences the pop-up, the tray notice and the chime for an hour (for a call, a meeting or a nap). The widget keeps showing the air as usual; "End quiet time" brings the alerts back. It resets when the widget restarts.

## [5.8.1] - 2026-11-22
- Fixed: the crisp dark background flipped back to a brownish, milky tint after a second, because each refresh repainted the card with a status-coloured gradient. The card is now one solid colour; the status colour stays on the border, ring and panel.

## [5.8.0] - 2026-11-22
- New: a crisper look and a real day/night design. The window is always solid; night mode no longer fades anything. Tiles, room buttons and the advice panel use solid colours instead of see-through white, which removes the milky look. At night (22:00 to 07:00) the background switches to a deeper, darker tone. Right-click, "Theme" cycles Automatic, Day and Night.
- Removed: the `nightDim` setting from 5.7.2.

## [5.7.2] - 2026-11-22
- Improved: crisper at night. Night mode (22:00 to 07:00) now dims the content by only 8 % instead of 38 %, so text and colours stay sharp. Set `nightDim` in config.json (0 to 50, percent; 0 = no dimming).

## [5.7.1] - 2026-11-22
- Fixed: the milky, see-through look at night (22:00 to 07:00). Night mode made the whole window transparent, so a busy desktop wallpaper shone through. Now the window stays solid and only the content is dimmed.

## [5.7.0] - 2026-11-22
- Improved: the "not set up yet" screen now points to the demo, so first-time users see there is a way to look around before connecting Home Assistant.
- Docs: the demo is highlighted at the top of the GitHub page.

## [5.6.0] - 2026-11-22
- New: demo mode. Right-click, "Try the demo" shows three simulated rooms whose air gets stale and fresh again every 14 minutes, so anyone can try Luftwächter without Home Assistant. "Stop the demo" returns to your real rooms. Also useful for screenshots.

## [5.5.0] - 2026-11-22
- New: a thank-you to Home Assistant. The help has a new section and the right-click menu has "Support Home Assistant" (opens home-assistant.io). Text only, no logo; the widget states that it is an independent project, not affiliated with or endorsed by Home Assistant or the Open Home Foundation.

## [5.4.0] - 2026-11-22
- New: easier to read for everyone. Right-click offers "Make bigger" and "Make smaller" (also Ctrl + mouse wheel on the widget), with a new extra-large size. This works in the simple view too, where the size buttons are hidden.

## [5.3.0] - 2026-11-22
- New: the simple view shows a friendly daily air score under the advice, for example "Today: good air 92 % of the time ⭐". It counts the share of today's readings with CO₂ under 1000 ppm (needs about 20 minutes of data) and resets at midnight.

## [5.2.0] - 2026-11-22
- New: the widget now checks for updates by itself every 60 minutes (set `updateCheckMinutes` in config.json, 15 to 1440). When a new version exists, the Update button turns green, pulses gently and shows the version number, and a tray notice appears once. Hover the button to see when it was last checked.
- Docs: new screenshots and descriptions on the GitHub page.

## [5.1.0] - 2026-11-22
- New: a short welcome card in the simple view explains in three sentences what the face, the big sentence and the "Details" button are. It shows once and goes away with "Got it".

## [5.0.1] - 2026-11-22
- Fix: the "Details" button (and the clickable title and sensor warning) did not react, because the window grabbed the mouse for dragging. They work now.
- Fix: the Update button stays visible in the simple view.
- New: right-click menu entry "Show all details" / "Simple view" as a second way to switch.

## [5.0.0] - 2026-11-22
- New: simple view, now the default. The widget shows only what matters: the face, one clear sentence ("Please open the window") in larger text, the trend, and the rooms. Curve, numbers, weather, sizes and technical notes are one click away behind the "Details" button (top left); "Simple" goes back. Your choice is remembered.
- New: the device tab on the right edge now says "Lamps & plugs" instead of an arrow.
- Existing installs start in the simple view after this update; press "Details" once to get your old view back.

## [4.9.0] - 2026-11-22
- New: 7-day history. Tap the curve again after 24 hours to see the whole week (one point every 10 minutes, kept on your PC). Works for all four values. The week fills up from now on.

## [4.8.1] - 2026-11-22
- Fix: battery temperature and humidity sensors report only when the value changes, so they are no longer treated as "stale" after 30 minutes (now 6 hours). Air-quality monitors keep the strict limit.
- Improved: the sensor warning in the footer is shorter (room name left out) and clickable: a click opens "Choose sensors for this room".

## [4.8.0] - 2026-11-22
- New: setup wizard. Installieren.bat now opens one window (German or English) for the Home Assistant address (with network search), the access token, and the options "Start with Windows" and "Start menu entry". It tests the connection and tells you how many rooms with an air sensor it found. If the window cannot open, the old text setup is used.

## [4.7.2] - 2026-11-22
- Quality: automatic checks run on every change and before every release (script syntax, matching version numbers, all window controls present, no private data). A broken update can no longer be published. No change to the program itself.

## [4.7.1] - 2026-11-22
- Docs: README with screenshot, badges, a section on choosing sensors and a troubleshooting table. Issue and pull request templates on GitHub. No change to the program itself.

## [4.7.0] - 2026-11-22
- New: version history. The Update button now always opens a window with what is new (if an update is waiting) and the full history: every release of the current major version with its changes, and one summary paragraph for each earlier major version.

## [4.6.0] - 2026-11-22
- New: sensor watchdog. If a sensor stops reporting (20 minutes or more) or is ignored because its data is stale, the footer shows an amber warning with its name, so you never trust an old value without knowing.
- Improved: with Home Assistant the footer now says how many sensors feed the readings instead of a fixed text.

## [4.5.0] - 2026-11-22
- New: weather outlook. "More" now shows the next 12 hours (every 2 hours: time, weather symbol, temperature) from your Home Assistant weather entity.

## [4.4.0] - 2026-11-22
- Fix: a room's temperature could jump to nonsense (a dew-point sensor of the room showed 9.4 °C and turned the whole ring red). Dew point, device (chip) temperature, absolute humidity and sensors that stopped reporting are now ignored.
- New: with several sensors of one kind in a room, the widget shows their average (a sensor labelled "airguard" still takes priority).
- New: right-click, "Choose sensors for this room": pick exactly which sensor delivers CO2, fine dust, temperature and humidity, or leave it on Automatic. Saved per room.

## [4.3.0] - 2026-11-22
- Fix: when a room has several sensors of the same kind (e.g. an old and a new CO2 sensor), the widget now uses the one with the label "airguard", otherwise the one that reported most recently. Before, it could show a stale sensor (1051 ppm instead of 1258 ppm).
- New: the room drop-down in the header is gone (rooms are switched with the chips). The header now shows the app name "Luftwächter", the current room and "free & open source - by Dan Stasiak"; click it to open the project page.

## [4.2.0] - 2026-11-22
- New: rain-aware ventilation advice. The widget reads the hourly forecast from Home Assistant; when rain, snow or a thunderstorm is due within 6 hours it says so ("Ventilate soon: rain from 15:00") in the advice and in the weather tip.
- Improved: the history curve zooms to the data you have, so a new curve is readable right away instead of squeezed to the right edge.
- Improved: cleaner device names ("Plug 01 plug01 - Schalter" becomes "Plug 01"; a heater named like the room is called "Heating").
- Fix: the blinds group icon no longer shows an empty box on older Windows fonts.

## [4.1.0] - 2026-11-22
- New: hide devices. Right-click a device row and choose Hide; "n hidden - show all" at the bottom of the panel brings them back. Your choice is remembered.
- New: typical setting switches from Home Assistant (child lock, internet access, calibration, notifications, display ...) are hidden automatically. Set "showAllDevices": true in config.json to see everything.
- Fix: the curve title no longer runs into "now" on the right.

## [4.0.0] - 2026-11-22
- New: direct connection to Home Assistant. Rooms are found automatically (areas with a CO2 or fine-dust sensor), together with readings, window contacts, lights, plugs, heaters, blinds and the weather. No server needed.
- New: the installer searches your network for Home Assistant and asks for a long-lived access token; the token is stored encrypted for your Windows account. Right-click: Connect to Home Assistant (with a Find button).
- Optional label "airguard" in Home Assistant to choose which devices appear. Server mode (url/switchUrl) still works.

## [3.15.0] - 2026-11-22
- New: the four value tiles (CO2, fine dust, temperature, humidity) are now buttons. Tap one and the history curve shows that value (own color and reference lines, plus today's min/max). Your choice is remembered.
- The history now stores all four values per room (older entries keep working; the new curves fill up from now on).

## [3.14.2] - 2026-11-22
- New: a Start menu entry "Luftwächter" is created by the installer (and re-created at program start if missing). Use it, or type Luftwächter in the Start menu, to start the program again at any time.
- Start (Start menu, autostart) now always ends a stuck or hidden old copy first, so starting never silently fails.

## [3.14.1] - 2026-11-22
- Fix: quitting via the tray icon or the menu now ends the program completely (it could stay running invisibly and block a restart). Quit always releases the tray icon and the single-instance lock.

## [3.14.0] - 2026-11-22
- New: tray icon next to the clock. A colored dot shows the air in the current room (green good, yellow fair, red poor); hover for room, CO2 and advice. Click it to bring the widget to the front, even when it is behind other windows or minimized. Right-click for Open / Exit.
- New: a small Windows notification appears when ventilation is needed (07:00-22:00, at most every 30 minutes).
- Option "Icon in the notification area" in the right-click menu to switch it off. New Help section.

## [3.13.1] - 2026-11-22
- Fix: the window is no longer always in front. It now behaves like a normal window: other programs can cover it, and it has a taskbar button. "Always on top" is an option in the right-click menu (off by default; the old forced setting is reset once).
- New: when ventilation is needed (open / close the window) the widget briefly comes to the front for a few seconds without stealing focus. Can be switched off in the menu ("Bring to front briefly ...").

## [3.13.0] - 2026-11-22
First public release.
- Open source under the MIT License (c) 2026 Dan Stasiak.
- New: **Update button**. Checks GitHub for a newer release, shows what changed, installs it after your confirmation and restarts itself. Keeps your settings, makes a backup, verifies the download (SHA-256) and the script syntax first. Silent check every few hours turns the button green.
- New: copyright / license / GitHub links next to the version label; clicking the version opens all releases.
- New: setup state and "Open configuration" menu entry for first-time users; `config.example.json`.
- New: generic configuration (`place`, `footer`, `roomShort`, `roomShortEn`). No personal data in the code.
- New: reference backend for n8n + Home Assistant in `backend/n8n/`, API description in `docs/API.md`.

## [3.12] - 2026-11-22
- New: ? help panel, DE | EN language toggle (UI and server texts), crisper rendering.

## [3.11] - 2026-11-22
- New: daily summary (peak, average, share of time below 1000 ppm).

## [3.10] - 2026-11-22
- New: Pill mode (tiny colored dot with room and CO2 value).

## [3.9] - 2026-11-22
- New: error log and "Open log" menu entry.

## [3.0 - 3.8] - 2026-11
- Multi-room support, slide-out device panel (light, power, heating, blinds), weather row, CO2 curve with trend and forecast, ventilation timer, room overview strip, autostart with Windows, state restore, multi-monitor support, night dimming, version label.
