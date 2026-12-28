# Meine TTR

<img src="assets/logo.png" width="96" alt="Logo">

Kleine private Flutter-App (iOS, Android) für mytischtennis.de: eigene Punkte,
eigene Mannschaft, eigener Verein und eine Suche nach Personen und Vereinen. Jeder
Spieler hat einen Verlauf (Diagramm zum Wischen, quer im Vollbild) und eine Liste
aller Begegnungen; Gegner darin führen zu deren Seite. Der TTR-Rechner sagt voraus,
wie sich die Punkte durch einen Spieltag ändern.

    flutter run                          # echte App
    flutter run -t lib/main_demo.dart    # Demo mit erfundenen Daten
    flutter test
    flutter run -t tool/selftest.dart    # prüft alle Abfragen mit echtem Login
    python3 tool/logo.py                 # App-Symbole neu erzeugen (Pillow)

Der Android-Build nutzt Java 21; der Pfad steht in `android/gradle.properties` und
ist auf anderen Rechnern anzupassen.

## Funktionsweise

- Die Anmeldung läuft auf der echten Webseite in der App. Die App liest weder
  Passwort noch Cookies aus.
- `lib/src/mytt_api.dart` ruft die Daten in dieser Sitzung über interne,
  undokumentierte Adressen ab. Ändert sich die Webseite, ist nur diese Datei
  anzupassen.
- Gespeichert werden nur das eigene Profil und die Angaben zur Änderungskonstante, keine Daten anderer Personen.
- Tagesaktuelle TTR-Werte und Verläufe anderer gibt es wie auf der Webseite nur mit Premium.

## Nutzung

Kein offizielles Angebot der myTischtennis GmbH. Deren AGB (Ziffer 9.2.4)
schränken das Auslesen von Daten ein. Nur privat mit dem eigenen Konto nutzen und
vor einer Veröffentlichung die Erlaubnis einholen.

## Lizenz

Der Quellcode steht unter der [MIT-Lizenz](LICENSE). Sie gilt nicht für Daten und
Marken der myTischtennis GmbH; der Hinweis unter „Nutzung“ bleibt davon unberührt.
