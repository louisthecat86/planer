# Produktions Planer

Desktop-App für die **Produktionsplanung in der Fleischverarbeitung** —
für Windows, Linux und macOS aus einer Flutter-Codebasis. Alles liegt in
einer lokalen SQLite-Datenbank: kein Server, kein Konto, keine Cloud.

Das Ziel: Jede Abteilung ist an jedem Arbeitstag gut ausgelastet, und jeder
Auftrag hat eine realistische Dauer. Die Dauer kommt aus hinterlegten
Leistungsdaten oder aus den erfassten Produktionen — mit jeder Erfassung wird
die Planung genauer. Das ist Statistik, keine KI: Mittelwerte, die sich
nachrechnen lassen.

```
Navision (Excel)                      Stammdaten (Artikel, Prozessketten,
 ├─ Auftragsbestand ──▶ Bedarf         Anlagen, Parameter, Leistungsdaten)
 └─ Artikelübersicht ─▶ Artikel                     │
                           │                        │
                           ▼                        ▼
                  Planungsvorschlag ──▶ Planungsboard (Abteilungen × Tage)
                                                    │
                                                    ▼
                                      Produktionserfassung (Ist)
                                                    │
               Statistik (mit Wochenarchiv) ◀──┴──▶ genauere Dauer
```

## Bereiche

| Gruppe      | Bereich               | Wofür                                                                                       |
| ----------- | --------------------- | ------------------------------------------------------------------------------------------- |
|             | Übersicht             | Fortschritt, Reinigung, nächster Tag; Aufträge, Auslastung, Hinweise; „Wochenbericht"        |
| Planen      | Auftragsbestand       | Navision-Bericht „Auftragsbestand" einlesen, Deckung aus Lager und Produktion, Änderungen    |
|             | Planungsvorschlag     | Reiter Vorschlag (Entwurf samt Rüst-/Reinigungszeiten, ins Board), Wochenliste, Bedarfsliste |
|             | Planungsboard         | Woche (Abteilungen × Tage mit Kapazitätsbalken) und Tag (Zeitbalken), Ziehen, Drucken        |
| Auswerten   | Produktionserfassung  | Ist-Mengen samt Fleischeinwaage und -Zeiten, „Vom Handy einlesen"; die Kette wird erledigt   |
|             | Statistik             | Auswertung (5 Kennzahlen, Hinweise, Vorschau, Themen) und Wochenarchiv (eingefrorene Pläne)  |
| Stammdaten  | Artikel               | Prozesskette (Stationen und Anlagen), Parameter, Leistungsdaten, Produktionen, Datenblatt    |
| Entwickeln  | Produktentwicklung    | Eigene Leiste: Übersicht, Projekte, Kunden, Rezepturen, Zutaten, Statistik — mit Passwort    |
|             | Einstellungen         | Kacheln: Ansicht, Import/Export, Produktion einrichten (Vorlagen, Kapazität, Maschinen), Gefahrenzone |

Im Board zeigt jede Abteilung je Tag einen Balken bis zu ihrer Kapazität
(grau = frei, grün = gut gefüllt, rot = überbucht). Erledigtes wird grün:
Karten lassen sich abhaken, und sobald eine Produktion erfasst ist, wird ihre
ganze Kette grün. Unter den Anlagen hat jede Abteilung eine Zeile „Sonstige
Aufgaben" für alles, was nicht aus einem Artikel kommt.

**Tastenkürzel:** `Strg+K` öffnet die Schnellsuche — ein Feld, das zu jedem
Bereich und zu jedem Artikel führt (Name oder Nummer tippen, mit ↑ ↓ wählen,
Enter). `Strg+1` bis `Strg+9` springen zu den ersten neun Bereichen der
Leiste, in ihrer Reihenfolge; die Schnellsuche zeigt die Kürzel an. `F11`
schaltet das Vollbild. Die Kürzel gelten, solange eine Seite vorn ist, nicht
in Dialogen (`lib/features/shell/schnellsuche.dart`).

**Produktgruppen:** Als Produktgruppe eines Artikels wählt man sein
Fließdiagramm — dieselbe Liste wie in der Produktentwicklung, gepflegt dort
und nicht im Code (`lib/features/articles/produktgruppen.dart`). Gespeichert
wird die Kennung in `products.produktgruppe`. Die früheren festen Gruppen
(Brühwurst, Rohwurst …) gibt es nur noch für das, was schon da ist: Ein
Artikel, der eine davon trägt, zeigt sie weiter, bis er ein Fließdiagramm
bekommt; und solange gar keine Fließdiagramme hinterlegt sind, stehen sie
weiter zur Wahl.

**Prozessvorlagen:** Unter Einstellungen → Prozessvorlagen stehen feste
Prozessketten für Arten von Artikeln („Schnitzel paniert, gebraten") — je
Schritt Abteilung, Anlage und Tätigkeit. Am Artikel legt „Vorlage wählen"
die Kette ohne Werte an (bei einem gepflegten Artikel hinten angehängt),
gefüllt und angepasst wird danach dort. „Artikeln zuordnen" schlägt für alle
Artikel ohne Schritte (ohne Muster) die passende Vorlage vor — über
Stichworte in Bezeichnung und Navision-„Beschreibung 2" — und legt die
angehakten an; Artikel mit Schritten bleiben unberührt, danach steht
„Rückgängig" bereit. Die Vorlagen sind Daten des Betriebs: Sie stehen in
`app_settings`, fahren mit im Backup und lassen sich als Datei weitergeben
(`lib/core/services/prozess_vorlagen.dart`, `lib/features/prozessvorlagen/`).

**Losgröße:** Im Entwurf einer Rezeptur rechnet „Losgröße" alle Zeilen auf
eine gewünschte Gesamtmenge um — jede im selben Verhältnis, aufs Gramm
gerundet; was beim Runden übrig bleibt, bekommt die größte Zeile, damit die
Summe genau stimmt (`lib/features/entwicklung/rezepturen/losgroesse.dart`).
Die Losgröße ist die Summe der Zeilen, also die Einwaage. Abgeschlossene
Stände bleiben, wie sie sind.

**Zutaten aus Navision:** Im Zutatenkatalog der Produktentwicklung gleicht
„Zutaten aus Navision abgleichen" den Katalog mit dem eingelesenen Stand der
Artikelübersicht ab: Man hakt an, welche Produktbuchungsgruppen Rohwaren und
Zutaten sind, und die App legt jede Zutat an, deren Artikelnummer es noch
nicht gibt — mit Nummer und Name, als „nicht gepflegt" (ohne Nährwerte).
Zugeordnet wird allein über die Artikelnummer; bestehende Zutaten bleiben,
wie sie sind (`lib/features/entwicklung/zutaten/zutaten_navision.dart`).

**Muster:** Beim Einlesen der Artikelübersicht merkt sich die App je
Artikelnummer, was Navision dazu sagt (Tabelle `navision_artikel`,
`lib/core/services/navision_katalog.dart`). Steht in der Spalte „Nummer 2"
das Wort „Muster", führt die App den Artikel als Muster: mit eigener Marke
und eigenem Filter in der Artikelliste, und ohne dass er als „nicht
eingepflegt" oder mit anderen Lücken zählt — gepflegt wird er erst als
Bestandsartikel. Verschwindet die Kennung in Navision, ist er beim nächsten
Einlesen ein normaler Artikel. Eine Übersicht mit weniger Artikeln oder
ohne die Spalte ändert an den übrigen nichts.

**Einlesen:** Den Navision-Bericht „Auftragsbestand", die Artikelübersicht
aus Navision und das Ergebnis vom Handy kann man auf der jeweiligen Seite
über den Knopf wählen oder aus dem Explorer aufs Fenster ziehen. Der
Dateidialog öffnet je Art von Datei in dem Ordner, aus dem zuletzt eine
solche Datei kam (`lib/core/utils/datei_wahl.dart`; gemerkt je Rechner, nicht
im Backup).

**Löschen ohne Rückfrage:** Ein Bedarf, ein Auftrag im Board und eine
erfasste Produktion sind mit einem Klick gelöscht; unten steht danach acht
Sekunden lang „Rückgängig". Das geht, weil diese Daten beim Löschen nur als
gelöscht markiert werden — Rückgängig holt genau die Zeilen zurück, die
gerade gelöscht wurden, so wie sie waren
(`lib/core/services/loeschen_mit_rueckweg.dart`, die Meldung in
`lib/core/ui/rueckgaengig.dart`). Gefragt wird im Board nur noch, wenn es
etwas zu wählen gibt: nur dieser Schritt oder die ganze Produktion. Wo
Löschen endgültig ist — Artikel, Fotos, Backups —, bleibt die Rückfrage.

Ein Auftrag im Board öffnet sein Fenster mit den Mengen der ganzen
Produktion untereinander: **Rohware, Fertigware und Fleischeinwaage**,
darunter Verlust und Fleischanteil mit ihrer Herkunft (wie geplant, Ø der
letzten Produktionen oder aus der Rezeptur). Jedes Feld lässt sich ändern,
die anderen rechnen mit. Bis einschließlich Bratstraße arbeiten die
Aufträge einer Produktion mit der Rohware, danach mit der Fertigware —
das Fenster sagt, womit der geöffnete arbeitet. Beim Speichern ziehen alle
Aufträge der Produktion mit (auf Tage verteilte Teile im selben
Verhältnis) und bekommen eine neu gerechnete Dauer; die Fertigware zählt
für den Bedarf. Die geplante Fleischeinwaage steht auf dem Datenblatt und
ist in der Produktionserfassung schon eingetragen.

Die acht Abteilungen sind ein Dart-Enum in
`lib/core/constants/abteilungen.dart`: Zerlegung, Wurstküche,
Kutterabteilung, Bratstraße, Schneideabteilung, Verpackung, Verpackung Tef1,
Verpackung Tef2.

## Reihenfolge und Reinigung im Board

`lib/core/services/reihenfolge_regeln.dart` — für Board und
Planungsvorschlag dieselben Regeln:

- **Reihenfolge:** Allergene aufsteigend (stehen über allem), Bio vor
  konventionell, gegart vor roh. Innerhalb eines Blocks gleicher Merkmale
  die Plattentemperatur der Bratstraße **ohne Zickzack**: Der erste Block
  steigt, jeder weitere läuft in die Richtung, mit der er näher an der
  letzten Temperatur des vorigen beginnt — die Bratstraße muss nie erst
  abkühlen und dann wieder aufheizen. Artikel ohne Temperatur stehen am
  Ende ihres Blocks. In der Tagesansicht ordnet der Knopf mit dem
  Sortiersymbol eine Spur so; Hoch/Runter bleibt. Bricht eine Reihenfolge
  eine Regel, steht an der Karte ein Warnzeichen (Reinigung nötig), ein
  Thermometer (Temperatur geht hin und her) oder ein Fragezeichen
  (Allergene nicht gepflegt).
- **Nachlauf:** Der letzte Auftrag einer Bratstraßen-Spur belegt die
  Anlage zusätzlich mit seinem Nachlauf — Median der letzten 10 erfassten
  Produktionen von „Ende Auflegen" bis „Ende VPK". So zählt er in Board,
  Ampel und Statistik (Zeit nach Art: „Nachlauf").
- **Reinigungsbeginn:** Je Abteilung eine Vorgabe aus Arbeitsbeginn, Ziel
  und spätestem Reinigungsbeginn (Einstellungen, `reinigung_<abteilung>`;
  die Bratstraße hat immer eine: 06:15, 15:00, 15:30 — ausschalten oder
  ändern über das Reinigungssymbol der Spur in der Tagesansicht).
  Arbeitsbeginn (oder Startzeit des ersten Auftrags) plus Aufträge und
  Nebenzeiten plus Nachlauf des letzten Artikels ergibt „Reinigung ab ca.
  …": grün bis zum Ziel, gelb bis „spätestens", rot danach. Die
  Tagesansicht zeigt es immer, die Woche nur, wenn es knapp wird. Wie lange
  gereinigt wird, rechnet der Planer bewusst nicht — das richtet sich nach
  der Zeit, die bleibt.

## Übersicht und Wochenbericht

Über der Tagesliste der Übersicht (`lib/features/shell/home_screen.dart`,
Rechnung in `tagesblick.dart`) stehen drei Karten:

- **Fortschritt:** wie viele Produktionen des Tages erledigt sind (wie im
  Board: abgehakt oder erfasst), wie viel Rohware davon durch ist und
  wie viele schon erfasst sind.
- **Reinigung:** der Reinigungsbeginn je Anlage mit Vorgabe — dieselbe
  Rechnung und dieselben Farben wie im Board. Klick: Board an dem Tag.
- **Morgen / Als Nächstes:** der nächste Tag mit Planung (bis zwei Wochen
  voraus, also über das Wochenende hinweg) — Rohware gesamt,
  Produktionen und je Abteilung der erste Artikel samt Startzeit, wenn
  eine eingetragen ist. Klick: Board an dem Tag.

Die Hinweise sind die des Tages und die der Statistik in einer Liste; was
doppelt wäre (offene Erfassungen, Überbuchung des Tages), steht nur
einmal.

**Wochenbericht** (`lib/features/statistik/wochenbericht_druck.dart`), Knopf
oben in der Übersicht: eine Seite für die Geschäftsführung — die laufende Woche,
montags die Vorwoche, jeweils gegen die Woche davor. Kennzahlen mit
Bewertung und Maßstab, Auslastung je Abteilung, die größten Abweichungen
Plan/Ist, gefährdete Versandtage, Hinweise, Ausblick und ein Feld für
Bemerkungen; jeder Teil lässt sich im Druckfenster abwählen. Die
**Lieferfähigkeit** (`lib/features/auftragsbestand/lieferfaehigkeit.dart`)
ist der Anteil der Auftragsmenge mit Versand in den nächsten 7 Tagen, der
rechtzeitig gedeckt ist — Lager plus Produktion, die bis zum Versandtag
fertig ist. Grün ab 98 %, gelb ab 90 %; ist der Bericht älter als 3 Tage,
bleibt die Bewertung offen. Die Statistik
kennt dafür den Zeitraum „Woche".

## Wochenliste im Planungsvorschlag

Reiter „Wochenliste" im Planungsvorschlag
(`lib/features/planung/wochenliste.dart`, Ansicht
`wochenliste_ansicht.dart`): Artikel untereinander, je Zeile ein
Wunschtag und **eine** Menge — Rohware, Fleischeinwaage oder Fertigware.

- **Umrechnen:** Die beiden anderen Mengen kommen aus Ausbeute und
  Fleischanteil wie im Fenster der Produktion (letzte Produktionen, sonst
  Rezeptur). Fehlt eins davon, sagt die Zeile das, statt zu raten;
  Fertigware ist immer planbar. Im Mengenfeld geht eine kleine Rechnung
  (`27*10`, `100+80`).
- **Dauer:** je Abteilung, dieselbe Rechnung wie beim Einplanen; unten die
  Summe, die Bratstraße zusätzlich in Tagen ihrer Kapazität.
- **Speichern:** Jede vollständige Zeile ist sofort ein Bedarf mit der
  Herkunft `wochenliste`, der Wunschtag steht im Termin. Welches Feld
  eingetragen wurde, steht in `app_settings` (`wochenliste_eingaben`).
  Die Zeile bleibt, bis sie ganz im Board steht oder gelöscht wird; wird
  die Menge in der Bedarfsliste geändert, gilt dort die Fertigware.
- **Vorschlag:** Wunschtage werden zuerst verteilt — am Wunschtag, wenn
  Platz ist, sonst am nächsten Tag mit Platz (mit Hinweis), nie davor.
  Zeilen ohne Wunschtag füllen die Lücken. Reihenfolge und Übernahme wie
  bei jedem Bedarf.

## Statistik

Drei Ebenen, damit die Seite nicht erschlägt (`lib/features/statistik/`):

1. **Überblick** (`statistik_ueberblick.dart`, Zahlen in
   `statistik_ueberblick_daten.dart`): fünf Kennzahlen — Ø Auslastung,
   Mengentreue, Zeittreue, Ø Ausbeute, Planerfüllung — je mit Ampel, kleiner
   Linie und dem Vergleich zum gleich langen Zeitraum davor (bei „Alles"
   ohne). Daneben höchstens fünf Hinweise, die zur Handlung führen
   (überbuchte Tage der Vorschau → Board an dem Tag, Artikel mit
   gesunkener Ausbeute → Artikel, viele zu lange Produktionen → Plan & Ist,
   offene Karten der letzten 14 Tage → Produktionserfassung, aktive Artikel
   mit Lücken → Stammdaten), und die Vorschau der nächsten 10 Werktage je
   Abteilung (die vollste Anlage zählt; Klick öffnet das Board).
2. **Themen**: Kapazität (Auslastung, Zeit), Plan & Ist (Plan gegen Ist,
   Planerfüllung), Ausbeute, Leistung, Artikel & Stammdaten (Produktmix,
   Pflege) — die bisherigen Bereiche, unverändert, je Thema nur die seinen.
3. **Detail**: Lücken führen in die gefilterte Artikelliste. Ein Artikel
   öffnet seine **Artikelstatistik** (`artikel_statistik_daten.dart`,
   `artikel_statistik_screen.dart`) im gewählten Zeitraum — aus den Daten,
   die die Statistik ohnehin lädt, nichts gespeichert: Kopfzahlen
   (Produktionen, Rohware, Ø Ausbeute, Ø Leistung, Ø Nachlauf, Rhythmus),
   **Planung und Wirklichkeit** (Ausbeute, mit der die Planung rechnet —
   Ø der letzten 10 —, gegen die letzten 3; hinterlegte gegen gemessene
   Leistung ab 20 % Abweichung; ab 5 Messungen mit **„Anpassen"**: nach
   Rückfrage gehen Ø Rohware und Ø Zeit der Messungen als Leistungsdaten
   an den Bratstraßen-Schritt), Verläufe als Linien mit gezoomter Achse —
   Ausbeute (mit der Linie der Planung und ±2 Punkten), Leistung,
   Rohware je Produktion (die letzten 20), Rohware je Monat ab drei
   Monaten —, zwei nebeneinander, Plan gegen Ist des Artikels und
   Auffälligkeiten (Lücken, nicht plausible Erfassungen, Rohware ohne
   Zeit). Unter 5 Werten sagt die Seite, dass die Mittelwerte noch
   unsicher sind. „Stammdaten öffnen" führt weiter zum Pflegen; umgekehrt
   öffnet das Statistik-Symbol in der Kopfleiste der Stammdaten die
   Artikelstatistik über zwölf Monate. Wer von der einen Seite kommt,
   kehrt mit dem Knopf zur anderen zurück, statt sie neu zu stapeln.

**Plan gegen Ist** ordnet jede erfasste Produktion über Artikel und Tag den
Karten im Board zu (wie die Planerfüllung; mehrere Produktionen eines Tages
zählen zusammen). Mengentreue = Anteil, dessen Rohware höchstens 10 % vom
Plan an der Wurzel der Kette abweicht; Zeittreue = Anteil, dessen Dauer
höchstens 20 % von der Karte der Bratstraße abweicht — dort wird die Zeit
gemessen. Ampeln: Treue gut ab 80 %, Warnung ab 60 %; Planerfüllung gut ab
95 %, Warnung ab 85 %; Ausbeute Warnung ab 1, kritisch ab 3 Punkten unter
dem Zeitraum davor. Die Grenzen stehen als Konstanten in
`statistik_ueberblick_daten.dart`.

**Nachlauf bis Verpackung** (Thema Leistung): je erfasster Produktion die
Minuten von „Ende Auflegen" bis „Ende VPK" (über Mitternacht gerechnet,
über 6 h gilt als Tippfehler), je Artikel ab 3 Werten der Median mit
kürzestem und längstem Wert. Beim letzten Artikel des Tages steht die
Anlage so lange, bevor gereinigt werden kann — die Grundlage, um diesen
Leerlauf später in der Planung einzurechnen.

### Statistik in Worten

Damit man die Zahlen nicht selbst deuten muss:

- **Kurz gesagt:** Jeder Bereich der Statistik beginnt mit zwei, drei
  Sätzen, die das Programm nach festen Regeln aus den Zahlen bildet (keine
  KI), etwa „Von 100 kg Rohware wurden im Schnitt 88 kg Fertigware — 1
  Punkt besser als im Zeitraum davor."
- **Steckbrief:** Die Artikelstatistik beginnt mit einem Absatz zum
  Artikel — Rhythmus, Menge, Ausbeute, Leistung bzw. Teile und
  Durchlaufzeit, Plan gegen Ist, Auffälliges. Darunter Auffälligkeiten,
  dann die Zahlen; „Plan gegen Ist" und die Diagramme lassen sich
  zuklappen und zeigen zugeklappt nur ihre Sätze.
- **ⓘ an Fachbegriffen:** Ausbeute, Garverlust, Leistung, Nachlauf,
  Auslastung, Engpass, Planerfüllung, Mengen- und Zeittreue … in einem
  Satz erklärt (Darüberfahren oder Antippen); die Kacheln oben erklären
  sich beim Darüberfahren.
- **Diagramme:** Linie = Vergleichswert, Fläche = üblicher Rahmen, rote
  Punkte liegen außerhalb, der große Punkt ist die letzte Produktion;
  Antippen zeigt Tag, Wert und Abstand zur Linie.
- **Teile als Zeitstrahl:** je Produktion ein Balken — farbig die Teile,
  grau das Warten dazwischen, alle auf einem Maßstab.

## Assistent

Der Punkt „Assistent" ganz unten in der Leiste beantwortet feste Fragen an
die Daten des Planers — ohne KI, ohne Internet, ohne Schlüssel. Zu jeder
Frage gehört eine Rechnung mit denselben Bausteinen, die auch die Seiten
benutzen; die Antwort steht als Satz, darunter eine Tabelle und „So
gerechnet", damit jede Zahl nachprüfbar ist. Der Assistent ändert nichts:
Knöpfe führen zu der Seite, auf der man handelt.

- **Auftragsbestand und Lieferung:** Was ist in den nächsten Tagen nicht
  gedeckt? Wie ist die Lieferfähigkeit? Passt die Planung noch zum
  Auftragsbestand?
- **Einen Tag planen:** Was kann ich an einem Tag noch produzieren (der
  Planungsvorschlag für genau diesen Tag)? Wie plane ich ihn am besten
  (Reihenfolge nach den Regeln je Anlage)? Ist er überbucht, und wo hakt
  es?
- **Aus der Historie lernen** (Zeitraum 3, 6 oder 12 Monate): Welche
  Artikel laufen regelmäßig (an mindestens 3 Tagen, mit typischem Abstand
  als Median)? Was sollte auf Vorrat — regelmäßige Artikel, deren nächste
  Produktion im Rhythmus fällig ist und deren Lager aus dem letzten
  Auftragsbestand nicht so lange reicht; nicht, was schon eingeplant ist
  oder kürzer hält als der Rhythmus. Wo weichen Plan und Ist ab (Rohware
  ±10 %, Dauer ±20 %), und welche Artikel liegen wiederholt daneben?
- **Datenpflege:** Bei welchen aktiven Artikeln rechnet die Planung
  falsch (Lücken wie in Statistik und Artikelliste, je Lücke ein Knopf zur
  gefilterten Liste)? Welche Produktionen der letzten Tage sind nicht
  erfasst (abgehakt zählt als nicht erfasst)? Welche Bedarfe sind
  überfällig?

Das Suchfeld erkennt die Frage an Stichworten und liest Tag und Zeitraum
mit heraus: „Was geht am Freitag noch?" wählt die Frage nach dem freien
Platz für den nächsten Freitag, „was fehlt in 14 Tagen" die Fehlmengen
der nächsten 14 Tage (`lib/features/assistent/`). Weitere Fragen kommen
dazu, wo sich im Betrieb zeigt, dass eine fehlt.

## Drucken

Jeder Druck öffnet dasselbe **Druckfenster**: links, was und wie gedruckt
wird, rechts die Vorschau, die jeder Änderung folgt. Dann „Drucken …" (der
Druckdialog von Windows) oder „Als PDF speichern …". Das Fenster merkt sich
je Dokument, womit zuletzt gedruckt wurde; „Zurücksetzen" holt den
Standard. Strg+P druckt.

- **Wie:** Papier A4, A3 oder A5 (das ganze Blatt wird vergrößert oder
  verkleinert, wie am Kopierer), Hoch- oder Querformat (oder wie das
  Dokument es vorsieht), Originalgröße, verkleinert auf 90–50 %, **alles
  auf eine Seite** oder auf höchstens zwei Seiten — je Blatt so groß wie
  möglich —, schmale Ränder, Graustufen. Passt ein Blatt selbst bei 30 %
  nicht, sagt es das Fenster.
- **Was**, je Dokument:
  - **Plan** (Planungsboard): Woche oder Tag, gesamte Übersicht oder je
    Abteilung ein Blatt, welche Abteilungen und Tage, sonstige Aufgaben,
    Erledigtes, Kästchen zum Abhaken, Anlagen ohne Aufträge, Dauer und
    Belegung.
  - **Erfassungsliste** (Produktionserfassung): die noch nicht erfassten
    Produktionen der Woche mit leeren Spalten für die Ist-Werte —
    Rohware, davon Fleisch, Fertigware, Start und Ende, dazu Charge,
    Kürzel und Bemerkung —, welche Tage und Abteilungen, die Tage
    untereinander oder jeder auf eigenem Blatt zum Aushängen, was geplant
    ist, leere Zeilen zum Nachtragen.
  - **Archivierter Wochenplan** (Statistik → Wochenarchiv, Wochenplan einer
    archivierten Woche): der Plan, wie er beim Archivieren stand — mit
    „Archiv" und dem Stand in Kopf und Fuß, damit er nicht für den
    aktuellen gehalten wird; Übersicht oder je Abteilung ein Blatt, welche
    Abteilungen und Tage, sonstige Aufgaben, Erledigtes.
  - **Wochenauswertung** (Auswertung einer archivierten Woche):
    Kennzahlen, Auslastung je Abteilung gegen die Kapazität beim
    Archivieren, die Aufträge Tag für Tag (auf Wunsch mit ihren Notizen),
    Rüst-, Reinigungs- und sonstige Zeiten einzeln, die Erkenntnisse — so,
    wie sie gerade im Feld stehen —, welche Abteilungen.
  - **Wochen im Überblick** (Statistik → Wochenarchiv): je archivierte Woche eine
    Zeile mit Aufträgen, Menge, Belegung und Auslastung, auf Wunsch je
    Abteilung, dazu die Erkenntnisse; der Monat im Kalender, die letzten
    4, 13 oder 52 Wochen oder alle.
  - **Statistik**: der Zeitraum der Seite, welche Teile, alle Abteilungen
    oder eine (vorgewählt: die der Seite), die Verläufe je Woche oder Monat
    als Tabellen, die Erklärungen, jeder Teil auf einer neuen Seite. Statt
    der Diagramme stehen Tabellen mit Balken auf dem Blatt.
  - **Auftragsbestand**: nach Artikel (mit Versandtagen, Aufträgen,
    Vormerkungen und Produktionen), nach Versandtag oder nach Kunde; nur
    mit Handlungsbedarf, alles nicht Gedeckte oder alles; Versandtage bis
    Ende dieser oder nächster Woche; auf die gefilterte Liste beschränkt;
    Kennzahlen. Vorgewählt ist, was die Liste zeigt.
  - **Bedarfsliste**: offene oder auch erledigte Bedarfe, nach Termin
    (Überfälliges zuerst, dann je Kalenderwoche) oder nach Artikelnummer,
    welche Herkunft, Herkunft und Notiz.
  - **Planungsvorschlag**: so, wie er in der Ansicht steht — auch von Hand
    angepasst —, welche Tage, untereinander oder je Tag ein Blatt,
    Hinweise und Regelbrüche, Aufträge aus dem Auftragsbestand, was nicht
    eingeplant werden konnte. Bis ein Tag ins Board übernommen ist, steht
    er als Entwurf auf dem Blatt.
  - **Prozessblatt** (Artikel): Abteilungen und Schritte, jede Abteilung
    auf eigener Seite, Leistungsdaten, Kennwerte, Plattenraster,
    Maschineneinstellungen, Parameter, Notizen, Linien für Notizen von
    Hand.
  - **Artikelliste** (Artikel-Stammdaten): wie die Liste gefiltert, alle
    oder nur die mit Lücken; sortiert wie die Liste, nach Artikelnummer,
    nach Bezeichnung, je Produktgruppe oder je Abteilung (ein Artikel bei
    jeder seiner Abteilungen); je Artikel Gruppe, die Abteilungen des
    Prozesses als Kürzel, Schritte, die Anlagen mit Namen und was der
    Planung fehlt; Kennzahlen, eine leere Spalte für Notizen.
  - **Maschinen-Katalog**: als Übersicht eine Zeile je Anlage (Eignung,
    Planungsspur, Steckbrief, Zahl der Grenzen und Artikel) oder als
    Steckbriefe — je Anlage ihre Parameter mit Einheit und Grenzwerten und
    die Artikel, die sie nutzen; welche Abteilungen, jede Abteilung oder
    jede Anlage auf einer neuen Seite (zum Aushängen).
  - **Maschinen-Grenzen**: je Anlage oder Parametergruppe die harte Grenze
    und die Warnung, Notizen, auf Wunsch die Parameter des Steckbriefs
    ohne Grenze, jede Anlage auf einer eigenen Seite zum Aushängen.
  - **Datenblatt** (Board, Bedarf, Auftragsbestand, Planungsvorschlag):
    welche Blätter, Mengen und Tag (Fertigware, Rohware, Fleischeinwaage —
    ohne geplante über den Fleischanteil geschätzt), Stand, Merkmale,
    Notiz, Ablauf, Aufträge — auch ohne Kundennamen zum Aushängen —, Feld
    für die Rückmeldung.
  - **Etikett-Entwurf**: Breite des Etiketts (80, 110 oder 150 mm), Kopf,
    Nährwerttabelle, Platzhalter, was noch offen ist.
  - **Projektbericht**: Kapitel, Steckbrief, Inhaltsverzeichnis, Verlauf als
    Zeitstrahl und im Einzelnen, Kapitel auf neuen Seiten oder fortlaufend;
    links unten „Kopf- und Fußzeile …" — die Vorschau folgt gleich.
  - **Rezepturblatt** (Rezeptur, Knopf neben „Mehr"): ein Stand mit Mengen
    wie in der Rezeptur, **umgerechnet auf eine Ansatzgröße oder ein
    Endgewicht** (in kg einzugeben; der Verlust ist eingerechnet), nur mit
    Anteilen oder ganz ohne Mengen — etwa zum Weitergeben. Vor jeder Zutat
    ihre Artikelnummer aus dem Katalog (abwählbar). Dazu Kennzahlen,
    Beschreibung und Grund des Stands, die Unterrezepturen mit ihren
    Zutaten (auf die eingesetzte Menge umgerechnet, auch verschachtelt),
    Zutatenverzeichnis, Nährwerte wie auf dem Etikett, Allergene und
    Hilfsstoffe, Fleisch nach LMIV, Hinweise der Berechnung. Für die
    Produktion: je Zutat ein Kästchen mit Soll, Ist und Rohstoff-Charge,
    Felder für Datum, Charge, Ansatz und Kürzel. Ein Entwurf ist als
    Entwurf gekennzeichnet.
  - **Stände im Vergleich** (Rezeptur, „Mehr" oder im Vergleich zweier
    Stände): zwei bis acht Stände nebeneinander — Mengen in kg oder als
    Anteil, Kennzahlen und Nährwerte, was anders ist als im Stand davor
    fett, in Sätzen, was sich geändert hat, Bezeichnung und Grund jedes
    Stands, auf Wunsch das Zutatenverzeichnis.
  - **Projektliste** (Projekte): Status wie die Liste oder alle, die Suche
    der Liste, zuletzt bewegt zuerst, nach Name oder je Kunde, Muster der
    Gesamtprojekte einzeln, was als Nächstes kommt und was im Verlauf offen
    (rot: überfällig) ist, die Produktidee.
  - **Zutaten** (Katalog): alle, nur Fleisch, nur mit Allergenen oder nur
    die ohne Nährwerte, nach Name oder nach Art (Fleisch je Tierart,
    Wasser, übrige), Nährwerte je 100 g als Spalten, Etikett und
    Unterzutaten; mit der Suche der Liste.

Der Satz (`lib/core/druck/`) legt jedes Blatt auf eine gedachte, größere
Seite und verkleinert beim Zeichnen — so bricht der Text über die volle
Breite um, und Links und Lesezeichen im PDF stimmen auch verkleinert. Die
Listen teilen sich Kopf, Fuß, Tabellen und Leisten
(`druck_bausteine.dart`): schwarz und grau, Farbe nur als Kante oder Punkt
neben dem Text.

## Produktentwicklung

Ein eigener Bereich für die Entwicklung neuer Produkte. Er ist mit einem
eigenen Passwort gesperrt; seine Daten liegen in eigenen Tabellen
(`entwicklung_*`), Anhänge und Vorlagen verschlüsselt (ChaCha20-Poly1305).

- **Leiste:** In der Produktentwicklung zeigt die Leiste links ihre eigenen
  Bereiche — Übersicht, Projekte, Kunden, Rezepturen, Zutaten, Werkzeuge und
  Statistik, jeder mit eigener Seite — und unten „Zum Planer". Ein- und
  ausklappen wie beim Planer; ein geöffnetes Projekt oder eine Rezeptur hebt
  ihren Bereich hervor.
- **Übersicht** (die Startseite): Suche über Projekte, Gesamtprojekte und
  Rezepturen, „Neues Projekt" und „Neue Rezeptur", darunter die vier Zahlen
  als schmale Leiste (in Arbeit, überfällige Einträge, ruhende Projekte,
  gelistet im laufenden Jahr — wie in der Statistik gezählt; ein Klick
  führt hin). Dann drei **Register**, beim Öffnen immer „Mein Tag":
  - **Mein Tag:** **Zuletzt bearbeitet** — die Projekte in Arbeit mit der
    jüngsten Aktivität (am Projekt, im Verlauf, an Rezeptur, Stand oder
    Zeile) als Zeilen mit vollem Namen, Phase, Checkliste und was fehlt:
    Überfälliges, wie lange es ruht, „Als Nächstes", bald Fälliges, ein
    Stand in Arbeit. Mit der Nadel angeheftete stehen oben mit einem Strich
    am Rand, auch ruhende (gemerkt nur auf diesem Rechner). Daneben **Was
    ansteht**: überfällige und in den nächsten 14 Tagen fällige Einträge,
    dazu Projekte, an denen sich seit 30 Tagen nichts getan hat.
  - **Projekte nach Phase:** drei Spalten — in Entwicklung, in
    Validierung, zuletzt gelistet (die zehn jüngsten) —, schmal
    untereinander.
  - **Kunden A–Z:** die Kundenordner als Register (siehe Kunden), hier
    standardmäßig nur die mit Projekten in Arbeit.

  Warten Musterfotos vom Handy, steht über den Zahlen der **Foto-Eingang**
  (siehe Handy-Erfassung): je Foto „Zuordnen …" zu einem Muster oder
  Gesamtprojekt — danach ist es eine Datei des Projekts.
- **Kunden:** als Register — oben A bis Z (und „#" für Namen, die nicht
  mit einem Buchstaben beginnen; Umlaute bei ihrem Grundbuchstaben)
  zum Aufschlagen, Buchstaben ohne Kunden blass, „Alle" zeigt alles.
  Je Kunde ein Ordner zum Aufklappen mit seinen Gesamtprojekten (samt
  Mustern) und Projekten — die in Arbeit zuerst, dann die in Produktion,
  zuletzt die ruhenden; Projekte ohne Kunden in einem eigenen Ordner am
  Ende. Suche, „Nur mit Projekten in Arbeit", alle auf- oder zuklappen.
  Groß- und Kleinschreibung des Kunden zählt nicht.
- **Projekte** in sechs Reitern: **Verlauf** (mit Kommentaren),
  **Übersicht** (Stammdaten mit Artikelnummer und Fließdiagramm, Ziele für
  Fett, Eiweiß und aw, Notizen, Freigabe, Produktfoto klein, Rezepturen,
  Checkliste), **Rezeptur** (die Rezeptur gleich im Projekt, mit Ständen,
  Zusammensetzung und Ergebnis wie auf ihrer eigenen Seite — bei mehreren
  oben zur Wahl; Rezepturen aus Übersicht, Checkliste und Verlauf öffnen
  sich hier), **Produkt** (Sensorik mit Produktfoto, Maßen, Stückgewicht
  und Toleranz, Angaben und Verpackung für die Spezifikation, daneben was
  mit einem Stand in der Spezifikation stünde), **Herstellung** (Prozess
  und die HACCP-Gefahrenanalyse — breit nebeneinander, schmal zum
  Umschalten) und
  **Dateien**. Jede Angabe gibt es nur einmal. Der **Prozess** ist eine
  Kette wie im Artikel: Stationen nach Abteilung an einer nummerierten
  Leiste, darin die Anlagen aus dem Katalog der Planung („+ Anlage", auch
  aus einer anderen Abteilung, oder ein Schritt ohne Anlage wie
  „Abkühlen"); Anlagen und ganze Stationen lassen sich ziehen. Antippen
  öffnet einen Schritt mit seinen Werten: Plattenschema an Bratstraße und
  Kombiofen, sonst die Maschineneinstellungen, dazu der Steckbrief der
  Anlage (mit den Grenzen aus den Einstellungen) und eigene Werte — ohne
  Personen und Leistungsdaten, die bekommt der Artikel. Die Kette lässt
  sich aus einem Artikel oder einem anderen Projekt übernehmen; frühere
  Abschnitte werden beim ersten Öffnen zur Kette. Der Prozess speichert
  sich selbst; „Version festhalten" legt den Stand mit Nummer und Notiz ab
  und trägt ihn in den Verlauf ein, „seitdem geändert" zeigt, wenn der
  Arbeitsstand davon abweicht (zurück zur Version und Vergleichen unter
  „Mehr").
  Über jedem Reiter steht der **Projektkopf**: die Phase (Entwicklung ›
  Validierung › Produktion — antippen wechselt nach einer Rückfrage, der
  Wechsel steht als Meilenstein im Verlauf), der Fortschritt der
  Checkliste, „Als Nächstes" mit dem Weg dorthin, dezent was
  zurückgestellt ist und noch fehlt, wie viele Angaben fehlen, und die
  offenen Einträge im Verlauf. „3 Angaben fehlen — ergänzen…" startet einen
  **Assistenten**, der nur fragt, was fehlt (Artikelnummer, Sensorik,
  Produktfoto, Lagerung, Haltbarkeit, Verpackung) — eine Angabe nach der
  anderen, mit „Weiter" und „Später"; das Fenster der Spezifikation bietet
  ihn an, wenn dort etwas leer bliebe.
  Spezifikation, Etikett und Projektbericht stehen oben unter „Erstellen",
  Umbenennen, Nicht weiter verfolgen, Archivieren (und Wiederaufnehmen),
  Gesamtprojekt und Löschen im Menü daneben; ist das Projekt freigegeben, führt „Artikel …" davor mit einem
  Klick zum Artikel der Planung. In der Projektliste steht die
  Artikelnummer vorn — bei freigegebenen Projekten ein Verweis auf den
  Artikel —, unter dem Namen, was als Nächstes zu tun ist und wie viele
  Einträge im Verlauf offen sind. Die Projekt-Checkliste rechnet sich
  selbst: Rezeptur (ein abgeschlossener Stand), Nährwerte (alle Zutaten des
  Stands mit Werten), Sensorik (Aussehen, Geruch, Geschmack, Konsistenz),
  Produktfoto, Prozess, Spezifikation und Artikel (Freigabe) sieht die App
  dem Projekt an. Ein Klick aufs Produktfoto zeigt es groß, mit Zoom. Das
  Produktfoto lässt sich mit „Später" zurückstellen,
  solange es keins gibt: Es bleibt offen, „Als Nächstes" geht aber weiter,
  und der Kopf zeigt „Produktfoto fehlt noch". „Etikett erstellt" klappt
  die zwölf Pflichtangaben nach LMIV auf und ist erledigt,
  sobald jede abgehakt ist oder „trifft nicht zu" (ein früherer Haken von
  Hand gilt weiter) — von Hand bleibt nur Navision. Darunter liegt das
  **Originaletikett**: der Scan des gedruckten Etiketts, ein Bild oder ein
  PDF (die App zeigt dessen erste Seiten als Bilder), mit Vorschau, groß
  ansehen, ersetzen und lösen. Ist das Etikett im Scan zu klein (etwa ein
  kleines Etikett auf einem A4-Scan), zoomt man mit „Vergrößern …" in einem
  Rahmen von der Form seines Platzes im Bericht darauf (Mausrad, Regler,
  verschieben mit der Maus, bis zehnfach); der Bericht zeigt dann nur
  diesen Ausschnitt, so groß, wie Platz ist, mit dem Vermerk
  „vergrößerter Ausschnitt" — bei einem PDF auf jeder Seite. „Ganzes
  Etikett" nimmt ihn zurück. Ein neuer Scan ersetzt den alten, der unter
  „Dateien" bleibt, und zeigt wieder das ganze Etikett; dort ist das
  Originaletikett gekennzeichnet. Für den
  Punkt zählt es nicht — er sagt nur „Originaletikett hinterlegt" oder
  „… fehlt noch". Liste, Übersicht,
  Zahlen und Bericht zählen gleich. Einträge im Verlauf sind offen oder erledigt
  (antippen schaltet um). „Fällig bis" nimmt ein Datum, eine Kalenderwoche
  oder einen Satz; ist der Tag vorbei und der Eintrag noch offen, steht er
  als überfällig da — in der Karte, auf dem Zeitstrahl, im Kopf, in der
  Projektliste und im Bericht.
- **Gesamtprojekte mit Mustern:** Geht es in einer Anfrage um mehrere
  Produkte, wird sie ein Gesamtprojekt („Neues Projekt" → „Mehrere
  Muster", mit den Namen der Muster). Das Gesamtprojekt sammelt, was alle
  betrifft — Kunde, Anfrage, Notizen, Mails und Unterlagen — in drei
  Reitern: **Übersicht** (die Muster als Karten mit Phase, „Als Nächstes",
  Checkliste und — bei einem, das nicht weiter verfolgt wird — dem
  Grund; „Neues Muster"), **Verlauf** (Korrespondenz und Dateien, dazu die
  Meilensteine der Muster mit deren Namen, abschaltbar) und **Dateien**.
  Jedes Muster ist ein Projekt mit eigenen Rezepturen, eigener Herstellung
  und eigener Freigabe; der Kunde kommt vom Gesamtprojekt. Oben steht der
  Weg zurück zum Gesamtprojekt, in der Übersicht die anderen Muster. Sein
  Verlauf zeigt die Einträge des Gesamtprojekts mit, gekennzeichnet und
  abschaltbar („Aus dem Gesamtprojekt"). Eine Mail auf ein Muster gezogen:
  Die App fragt, ob sie ins Gesamtprojekt gehört (vorgewählt) oder nur zum
  Muster. Einträge und Dateien lassen sich zwischen Gesamtprojekt und
  Mustern verschieben (eine Mail mit ihren Anhängen). Ein bestehendes
  Projekt kommt über das Menü in ein Gesamtprojekt — in ein bestehendes
  oder in ein neues, dann auf Wunsch mit seinen Mails. Ein Muster, das
  nicht weiter verfolgt wird, ruht mit Grund (er steht im Verlauf) und
  lässt sich wieder aufnehmen. In der Projektliste steht ein
  Gesamtprojekt mit seinen Mustern darunter (zuklappbar) und „5 Muster:
  1 in Produktion, …"; der Filter „Nicht weiter verfolgt" zeigt die
  ruhenden. Der Projektbericht eines Musters nennt das Gesamtprojekt mit
  allen Mustern und nimmt auf Wunsch dessen Mails in den Verlauf.
- **HACCP-Entscheidungsbaum** wie im HACCP-Konzept: Frage 1 (Kontroll-
  maßnahmen vorhanden?) mit Zusatzfrage (Kontrolle hier aus
  Sicherheitsgründen nötig? ja → Schritt, Verfahren oder Produkt
  modifizieren und neu prüfen, nein → CP), Frage 2 (eliminiert oder
  reduziert dieser Schritt die Gefahr? ja → CCP), Frage 3 (Kontamination
  oder Anstieg möglich? nein → CP), Frage 4 (ein späterer Schritt? ja →
  CP, nein → CCP).
- **HACCP „Nichts Neues"**: Bewertet wird nur ein Prozess, den das
  bestehende HACCP-Konzept noch nicht abdeckt. Bringt ein Projekt nichts
  Neues, hakt man oben bei HACCP „Nichts Neues — keine neuen Prozesse"
  an: Gefahrenanalyse und Lenkungspunkte sind dann ausgegraut und
  gesperrt (schon Erfasstes bleibt erhalten, steht aber nicht im
  Bericht). Im Projektbericht steht auf Seite 1 bei HACCP „Nichts Neues",
  im Kapitel Herstellung und HACCP stehen beide Abschnitte ausgegraut, ohne
  Einträge. Der Haken nimmt „Neuer Prozess" in der Übersicht zurück — und
  „Neuer Prozess" den Haken.
- **Fließdiagramme** als Auswahlliste: Kennung und Bezeichnung (etwa
  „FD_101 · Testware paniert"), einmal als Liste eingefügt
  (je Zeile Kennung und Bezeichnung, getrennt durch Tabulator, Semikolon
  oder Leerzeichen). Im Projekt wird das passende ausgewählt; die
  Diagramme selbst pflegt die Qualitätssicherung, PDFs liegen nicht in der
  App. Die Liste gehört zu den Entwicklungsdaten und steht nicht im Code.
- **Rezepturen** in Ständen (Entwurf oder abgeschlossen): Zutatenliste
  nach LMIV mit hervorgehobenen Allergenen, Fleischanteil (QUID), Verlust,
  Nährwerte je 100 g gerundet, Vergleich zweier Stände. Über den Ständen
  steht in Worten, was mit dem gewählten ist, und ein Hauptknopf je nach
  Lage: „Stand abschließen…" beim Entwurf, „Weiterentwickeln" beim
  abgeschlossenen — oder „Zum Entwurf", wenn schon einer in Arbeit ist.
  Vergleichen, Etikett, Fleischanteil, Kopie und Löschen stehen unter
  „Mehr". In der Zusammensetzung steht vor jeder Zutat ihre Artikelnummer.
  Im Entwurf lassen sich die Zeilen am Griff links an eine neue Stelle
  ziehen, und „Austauschen …" im Menü der Zeile setzt eine andere Zutat
  oder Unterrezeptur ein: Menge, Platz und Notiz bleiben, Etikettname und
  QUID gelten wieder wie bei der neuen. Jede Rezeptur hat ihre eigene
  Artikelnummer — auch im Projekt, wo etwa ein Brät eine andere hat als das
  fertige Produkt. Sie steht beim Anlegen und unter „Name und Angaben…"; im
  Projekt ist die Nummer aus seinen Stammdaten vorgeschlagen. Die Freigabe
  trägt die Nummer in die freigegebene Rezeptur ein, wenn sie noch keine
  hat.
- **Entwicklungsstrang:** Beim Abschließen eines Stands fragt die App „Was
  ist neu und warum?" und vergleicht selbst mit dem vorigen Stand (Zeilen,
  Verlust, Fleischanteil, Nährwerte wie auf dem Etikett, Allergene,
  Mengenangaben) — beides steht mit dem Namen der Rezeptur im Verlauf.
  Statuswechsel (auch durch die Freigabe) werden zu Meilensteinen,
  Einträge lassen sich einem Stand zuordnen („Zu Stand"). Der Verlauf hat
  drei beschriftete Ansichten: Zeitstrahl, Entwicklungsweg und Liste. Der
  Zeitstrahl zeigt die Stände als Stationen, zugeordnete Einträge mit einer Linie zu
  ihrer Station, die Phasen als Band und filtert nach Art; die Ansicht
  „Entwicklungsweg" führt von der Idee über jede Station (Grund,
  Änderungen, Kennzahlen, Rückmeldungen) bis zur Freigabe.
- **Mails im Projekt:** Eine Mail direkt aus Outlook (oder eine .msg/.eml
  aus dem Explorer) auf ein Projekt ziehen — sie steht als E-Mail im
  Verlauf (Betreff, Absender, Datum, Text, die Mail selbst zum Öffnen),
  ihre Anhänge bei den Dateien; andere Dateien kommen als Datei in den
  Verlauf. Auf die Projektliste gezogen, wird aus der Mail ein neues
  Projekt oder Gesamtprojekt (Name, Kunde und Anfrage vorbelegt) — oder
  sie kommt in ein bestehendes Gesamtprojekt. Ohne Ziehen: „Aus Mail…" in
  der Projektliste, „Datei ablegen" im Verlauf. Die App liest .msg und
  .eml selbst; das Ziehen nimmt unter Windows das Fenster entgegen
  (`windows/runner/ablage_ziel.cpp`).
- **Etikett je Stand:** Vorschau mit Zutatenliste, Spuren, Nährwerttabelle
  und Hinweisen aus der Spezifikation, als Text kopieren oder als
  PDF-Entwurf.
- **Zutaten-Katalog** mit Nährwerten, Allergenen, Tierart, Bindegewebe und
  Unterzutaten. Über „Excel" lässt er sich als Mappe speichern, dort pflegen
  und wieder einlesen — je Zutat eine Zeile, Ja/Nein und Tierart als
  Auswahlliste, je Allergen eine Spalte zum Ankreuzen. Eine Zeile findet ihre
  Zutat über die ID, ohne ID über die Artikelnummer, sonst über den Namen;
  ohne Treffer ist sie neu. Eine leere Zelle leert den Wert, eine fehlende
  Spalte lässt ihn, gelöscht wird über die Mappe nichts. Jede Zeile trägt
  ihren Stand beim Export: Hat sich eine Zutat seither nur in der App
  geändert, bleibt die App; hat sie sich auf beiden Seiten geändert, fragt
  die Vorschau je Zutat, welche Seite gilt. Geschrieben wird erst nach der
  Vorschau, alles oder nichts. Die Mappe selbst ist nicht verschlüsselt.
- **Werkzeuge:** Rezeptur aus einem Etikett zurückrechnen, Fleischanteil
  einer Rezeptur (nach Wahl, ihr neuester Stand) auf ein Ziel einstellen,
  Kopf- und Fußzeile und leere Vorlage des Projektberichts.
- **Statistik** (eigener Bereich, etwa für die Managementbewertung am
  Jahresende): Zeitraum nach Jahr, Quartal, Monat oder frei (nicht in die
  Zukunft), dazu ein Kundenfilter. Kennzahlen mit dem Vorjahr: neue Muster
  (davon in Gesamtprojekten), neue Anfragen (Gesamtprojekte), gelistet
  (davon als Artikel freigegeben), nicht weiter verfolgt, Listungsquote
  (Anteil der im Zeitraum angelegten Muster, die heute gelistet sind; unter
  den entschiedenen), Tage bis zur Listung (Mittel und Median), in Arbeit am
  Ende, neue Prozesse und Zutaten, Rezepturstände. Dazu der Verlauf je
  Monat (Quartal, Jahr), was aus den Mustern wurde, je Kunde (antippen
  filtert), die Gründe für „nicht weiter verfolgt", die Muster im Einzelnen
  und der Stand heute (Phasen, Projekte in Arbeit, ruhende, Lücken im
  Zutaten-Katalog). Gezählt wird so: Ein Muster ist jedes Projekt, auch in
  einem Gesamtprojekt. Gelistet heißt in Produktion gegangen (Freigabe als
  Artikel oder von Hand), am Tag des Wechsels im Verlauf. Nicht weiter
  verfolgt zählt, wer im Zeitraum dazu kam und an dessen Ende noch so steht.
  **Bericht …** erstellt daraus ein PDF: Seite 1 auf einen Blick mit
  Vorjahr und Inhalt, dann Kennzahlen (mit „Wie gezählt wird"), Verlauf,
  was aus den Mustern wurde (auch je Kunde), Gründe, die Muster im
  Einzelnen und der Stand heute — Kapitel wählbar, Lesezeichen je Kapitel,
  oben rechts das Logo des Projektberichts (dessen Formblatt-Angaben nicht).
- **Freigabe als Artikel:** Ein abgeschlossener Stand wird zum Artikel der
  Planung; sein Verlust gilt dort als Vorgabe, bis Produktionen erfasst sind.
  Die Prozesskette des Projekts wird die des Artikels: Schritte derselben
  Anlage (ohne Anlage: desselben Namens) bleiben derselbe Schritt mit
  Personen und Leistungsdaten, neue kommen mit einer Person dazu, die Werte
  ändern sich an ihrer Stelle (leere Zeilen der Excel-Vorlage bleiben). Was
  das Projekt nicht mehr hat, entfällt nur mit Haken — das Fenster nennt
  es und zeigt alle Änderungen am Artikel. Weicht der Prozess von der
  zuletzt festgehaltenen Version ab, wird er dabei als neue Version
  festgehalten. Das **Produktfoto** des Projekts wandert mit in die
  Artikelkarte: Es liegt bei den Fotos des Artikels und ist dort das
  Referenzbild (ein in der Produktion von Hand gewähltes bleibt). Bekommt
  ein freigegebenes Projekt später ein anderes Produktfoto, kommt auch das
  zum Artikel. Dort liegt eine eigene Kopie, als Foto aufbereitet und —
  wie alles am Artikel — unverschlüsselt.
- **Produktfoto wählen:** „Foto wählen…" zeigt zuerst die Bilder, die schon
  beim Projekt liegen — etwa Musterfotos vom Handy —, sonst geht es gleich
  zum Bild vom Rechner. Im Reiter „Dateien" macht der Knopf „Als
  Produktfoto" jedes Bild des Projekts dazu. Ein früheres Produktfoto
  bleibt dabei immer als Datei beim Projekt.
- **Spezifikation** (Excel) auf Deutsch oder Englisch (Texte auf Wunsch
  über DeepL) — ein Fenster für alles, oben unter „Erstellen" oder im
  Reiter „Produkt": Das eigene Formblatt wird in der App
  gewählt und dabei selbst eingerichtet — die App erkennt die Beschriftungen
  (Artikelnummer, Zutaten, Nährwerte, Allergene mit ja/nein/Spuren,
  Verpackung …), setzt Platzhalter wie `{{zutaten}}` und hakt
  Kontrollkästchen an; einer Vorlage, der Platzhalter fehlen, ergänzt sie
  sie beim Erstellen. Was nicht aus Rezeptur oder Sensorik kommt
  (Artikelbezeichnung, Lagerung, Haltbarkeit, Produkthinweise,
  Verpackung, die Spuren des Betriebs), steht im Reiter „Produkt", die Artikelnummer in den
  Stammdaten; Kürzel und Datum fragt das Fenster. Das **Produktfoto**
  kommt ins freie Feld neben der Sensorik (`{{produktbild}}`, beim
  Einrichten erkannt): gedreht, wie die Kamera es vermerkt, auf 1200 Pixel
  verkleinert, ohne EXIF-Daten; fehlt es, fragt das Fenster danach. Im
  Reiter „Produkt" zeigt eine Vorschau, was mit dem gewählten Stand
  hineinkommt, und was noch fehlt — mit dem Ort, an dem man es einträgt.
- **Allergene und Spuren** (`spezifikation/betriebs_spuren.dart`): Was ein
  Produkt enthält, kommt aus den Zutaten der Rezeptur — dort wird das
  wirklich enthaltene Allergen gewählt, nie die Spur — und geht mit der
  Freigabe an den Artikel. In der Allergentabelle steht es bei „ja".
  Alles andere steht bei „nein" und zusätzlich bei „Spuren", wenn der
  Betrieb es verarbeitet. Diese Liste gilt für alle Produkte (Reiter
  „Produkt", „Im Betrieb verarbeitet", gespeichert unter
  `entwicklung.betrieb_spuren`); Sulfit ist nie eine Spur. Ab Werk sind
  Gluten, Eier, Soja, Milch, Schalenfrüchte, Sellerie, Senf und Sesam
  gesetzt — am einzelnen Produkt muss nichts angehakt werden. Spuren,
  die früher je Produkt gewählt wurden, zählen nicht mehr. Etikett und
  Projektbericht nennen dieselben Spuren.
- **Projektbericht** (PDF, oben unter „Erstellen"): die Projektakte zum
  Nachschlagen — für ein laufendes wie für ein abgeschlossenes Projekt.
  Vorn ein Steckbrief mit Phase, Produktfoto, dem Stand auf einen Blick
  (Freigabe, Rezeptur, Checkliste, Prozess, HACCP, offene Punkte, Ziele)
  und dem Inhalt mit Seitenzahlen; die Kapitel stehen auch als Lesezeichen
  im PDF. Dahinter: Projekt (Stammdaten, Phasen, Ziele gegen die Rezeptur,
  Anfrage und Notizen), Rezeptur (der neueste Stand, wie die Rezeptur ihn
  beim Öffnen zeigt — ist ein anderer freigegeben, steht das dabei —:
  Zusammensetzung mit Mengen und Anteilen, Zutatenverzeichnis, Allergene,
  Nährwerte mit dem Stand der Zutatendaten — ein Entwurf rechnet mit denen
  von heute, ein abgeschlossener Stand mit denen seines Abschlusses —,
  Fleisch nach LMIV, die Stände im Vergleich), Produkt und Spezifikation
  (Sensorik, Angaben, Verpackung, Etikett nach LMIV mit dem
  Originaletikett), Herstellung und HACCP (Prozesskette nach Stationen mit
  Werten, die Platten von Bratstraße und Kombiofen als Raster wie im
  Prozessblatt, festgehaltene Versionen, — wenn der Artikel davon
  abweicht — der Prozess im Artikel, Gefahrenanalyse und Lenkungspunkte),
  Freigabe und Checkliste (Artikel, Verlust der Produktion gegen die
  Rezeptur), der Entwicklungsweg (die Stände im Überblick, jede Station mit
  Grund, Kennzahlen, Änderungen und Rückmeldungen), der Verlauf als
  Zeitstrahl wie in der App (Phasen, Stationen, Bezüge zu den Ständen, in
  Zeilen zu sechs Einträgen) mit jedem Eintrag im Einzelnen und die
  Dateien. Was fehlt, steht als Hinweis da. Jedes Kapitel beginnt auf
  einer neuen Seite (im Druckfenster abwählbar: dann fortlaufend). Blöcke
  brechen nicht, sondern beginnen auf der nächsten Seite: ein Schritt mit
  seinen Einstellungen (das Band einer Station bei ihrem ersten Schritt,
  die Überschrift bei der ersten Station), eine Überschrift mit ihrer
  Tabelle, eine Station auf dem Entwicklungsweg, ein Eintrag im Verlauf.
  Nur was länger ist als eine Seite — lange Texte und Tabellen —, läuft
  weiter, beginnt aber nicht ganz unten auf einer Seite; Tabellen
  wiederholen dann ihre Kopfzeile.
- **Kopf- und Fußzeile des Projektberichts** wie auf einem Formblatt, auf
  jeder Seite: oben links die Nummer des Formblatts, in der Mitte der
  Bericht und sein Projekt, rechts das Logo aus der Kopfzeile der
  Spezifikationsvorlage (die deutsche, sonst die englische; JPEG oder PNG,
  so groß, wie die Vorlage es druckt, abschaltbar); unten links „Erstellt
  von", „Geprüft von" und „Version", rechts „Stand", „ersetzt den Stand"
  und darunter die Seite. Die Angaben trägt man unter Werkzeuge »
  Projektbericht oder im Druckfenster des Berichts ein („Kopf- und
  Fußzeile …"); „Neue Version ab heute" zählt die Version weiter, setzt
  den Stand auf heute und trägt den bisherigen bei „ersetzt den Stand" ein.
  Leere Angaben fallen weg; ohne jede steht unten links, wann gedruckt
  wurde. Die Angaben liegen verschlüsselt bei den Dateien der
  Produktentwicklung und wandern mit ihr ins Backup. Wann gedruckt wurde,
  steht auf Seite 1; dort rechts unter dem Produktfoto ein leeres,
  umrahmtes Feld „Freigabe QS:" für den Stempel der Qualitätssicherung —
  auch in der leeren Vorlage.
- **Projektbericht-Vorlage** (Werkzeuge » Projektbericht » „Vorlage
  speichern…" oder unter „Erstellen"): der Bericht leer zum Ablegen bei den
  Formblättern — mit Kopf und Fuß, jedem Kapitel und jedem Abschnitt, den
  ein Bericht haben kann. Statt der Angaben eines Projekts steht in «»,
  was dort erscheint; was nur unter Umständen erscheint, sagt die graue
  Zeile neben der Überschrift. Ein Test hält sie beim Bericht: Jede
  Überschrift und jede Spalte des Berichts muss auch in der Vorlage stehen.

Firmenvorlagen, Logos und Schlüssel gehören nicht ins Repository: Sie werden
in der App hinterlegt. Die eingebaute Beispielvorlage enthält keine
Firmenangaben. Auch Formblattnummer, Namen und Stand für Kopf und Fuß des
Projektberichts trägt jeder selbst ein.

## Produktionen in Teilen

Manche Artikel laufen in Teilen: die Wurst kuttern und füllen, an der
Bratstraße braten und abkühlen, auf dem Rollenschneider schneiden und
wieder an der Bratstraße schocken. Dafür hat **jede Anlage** der
Prozesskette einen Schalter: **📱 App** (am Handy erfasst: Zeiten und
Maschineneinstellungen) oder **📊 Leistung** (nur nach Leistungsdaten
geplant, nicht am Handy). Wo das in der Kette wechselt, beginnt ein neuer
**Teil** — auch mitten in einer Abteilung: Ein Rollenschneider an der
Bratstraße bildet für sich einen Teil. Eine Trennung von Hand gibt es
nicht. Alles 📱 oder alles 📊: ein Teil, erfasst wie immer.

Am Beispiel: Kutter 📊, Füller 📊, Braten + Froster 📱, Rollenschneider 📊,
Schocken 📱 — vier Teile.

- **Board:** Jeder Teil blockt seine eigene Zeit und lässt sich für sich
  verschieben (Marke „Teil 2/4"); die anderen bleiben liegen. Maus über
  einer Karte: alle Teile derselben Produktion leuchten auf. Liegt ein
  Teil vor einem früheren, warnt die Karte rot. Teile nach
  Leistungsdaten haben einen gestrichelten Rand.
- **📊-Teile** rechnen nur mit ihren **Leistungsdaten** — nie mit der
  Messung der Bratstraße; ohne sie ist die Dauer ein Platzhalter.
- **Erster 📱-Teil:** Rohware und Fleischeinwaage (am Handy aus der
  Planung vorausgefüllt, nur ändern, wenn es abweicht), Start, Ende
  Auflegen, „Ende Teil n". Sein Tag ist der **Tag der Produktion**.
- **Weitere 📱-Teile:** Start, Ende Auflegen, „Ende Teil n" — der
  **letzte 📱-Teil** Ende VPK und die **Fertigware**, auch wenn danach
  noch 📊-Teile kommen. Ihre Zeiten stehen in derselben Erfassung
  (`production_history.abschnitte`); jeder plant mit dem Ø seiner eigenen
  Messung, sonst mit Leistungsdaten. Im Erfassungsformular des Planers ist
  jeder ein aufklappbarer Bereich.
- **Leistungsdaten:** je Teil einer Station eine eigene Zeile.

Leistung und Zeiten zählen sofort, Ausbeute und Einmessen erst mit der
Fertigware. Teilabgeschlossene Produktionen stehen in der
Produktionserfassung oben unter „Teil offen" mit dem Knopf „Teil n
erfassen". Den Aufträgen wird ihr Teil beim Einplanen mitgegeben; schon
geplante bleiben, wie sie sind — nach einer Änderung an der Kette neu
einplanen.

**Auswertung:** Im Artikel unter „Produktion" und in der
Artikelstatistik zeigt der Bereich „Teile der Produktion" je Teil die
Ø Leistung (kg Rohware je Stunde Auflegen), Ø Auflegen und Ø Zeit danach
(bis Ende des Teils bzw. Ende VPK), dazu Ø Durchlaufzeit (erster Start bis
Ende VPK), die Zeit an den Anlagen und die Wartezeit zwischen den Teilen;
die Artikelstatistik zusätzlich Plan gegen Ist je Teil und den Verlauf der
Produktionen. In „Vergangene Produktionen" klappt die Marke „2 Teile ✓"
bzw. „Teil 4 offen" die Teile einer Produktion auf. Das Paket trägt die
Erfahrung je Teil mit; die App sagt beim Start eines Teils „Ende Auflegen
gegen …" und „Ende VPK gegen …" (bzw. „Ende Teil n").

Am Handy ist jeder 📱-Teil eine eigene Karte am Tag, an dem er im Board
steht („Teil 4 · Schocken"), mit seinem Formular; „Maschineneinstellungen"
zeigt nur die Anlagen dieses Teils (mit „Alle" die ganze Kette). Intern
heißen Teile „Abschnitte" (Spalten, Format). Ein Paket oder Ergebnis mit
Teilen hat Fassung 8 des Formats; eine ältere App liest es nicht.

## Einmessen

Ein Artikel muss nicht für immer erfasst werden. Sobald seine Werte stehen,
ist er **eingemessen**, und nur noch Stichproben sind zu erfassen:

- **Eingemessen** ist ein Artikel, wenn seine letzten 10 vollen Erfassungen
  (Rohware, Fertigware und Zeit) bei der Leistung (kg/h) um höchstens 10 %
  streuen (Standardabweichung je Mittelwert) und bei der Ausbeute um
  höchstens 2,5 Prozentpunkte (Standardabweichung) — passend zur Grenze der
  Stichproben von 5 Prozentpunkten. Bis dahin zeigt
  die Produktionserfassung „Einmessen 4/10".
- **Stichproben**: Von den Produktionen eines eingemessenen Artikels ist
  zufällig etwa jede 12. zu erfassen, spätestens die 20. ohne volle
  Erfassung. Gezählt wird nach Produktionen, nicht nach Wochen — ein Artikel,
  der selten läuft, wird nicht öfter geprüft. Ob eine Produktion gezogen ist,
  hängt fest an der Produktion und ändert sich nicht.
- **Neu eingemessen** wird, wenn eine volle Erfassung bei der Leistung um
  mehr als 20 % oder bei der Ausbeute um mehr als 5 Prozentpunkte (80 % →
  unter 75 %) von den eingemessenen Werten abweicht. Diese Erfassung ist die erste der neuen
  Reihe. Außerdem nach jeder neuen Freigabe aus der Produktentwicklung für
  einen vorhandenen Artikel (neue Rezeptur) und von Hand mit „Neu einmessen"
  im Artikel oder in der Artikelstatistik, etwa nach einem Umbau der Anlage.
  Dann zählen nur noch Erfassungen ab diesem Tag. „Leistung anpassen" setzt
  nichts zurück.
- **Kurz-Erfassung auf dem Handy**: Produktionen eingemessener Artikel, die
  keine Stichprobe sind, gehen als „nur Zeiten" aufs Handy und stehen dort
  blaugrau unter „Nur Zeiten · freiwillig". Ihr Formular hat keine Mengen,
  nur Start, Ende Auflegen und Ende VPK (dazu Bemerkung und Kürzel) — die
  Rohware kennt der Planer aus dem Plan. Weicht die Menge stark ab, führt
  „Doch voll erfassen" ins volle Formular. Die
  Kurz-Erfassung steht in der Historie ohne Mengen (Quelle „zeiten") und
  zählt nie für Ausbeute oder Leistung der Planung, nur für die Dauer in
  Plan gegen Ist. Weicht ihre Dauer zweimal in Folge um mehr als 20 % von
  der erwarteten ab (geplante Rohware ÷ eingemessene Leistung), wird neu
  eingemessen. Die letzten Kurz-Erfassungen stehen mit Dauer gegen erwartet
  im Bereich „Einmessung" (Artikel und Artikelstatistik) — ein Trend ist so
  zu sehen, bevor es auslöst. Ein Ergebnis mit Kurz-Erfassung hat Fassung 5 des Formats —
  ein älterer Planer liest es nicht.
- **Grün im Board** wird eine Produktion wie bisher durch eine Erfassung
  (auch eine Kurz-Erfassung) oder durch Abhaken. Eine eingemessene
  Produktion ohne Erfassung muss nicht erfasst werden, aber abgehakt —
  das Abhaken sagt „ist produziert".
- **In der Statistik** zählen Kurz-Erfassungen und abgehakte Produktionen
  eingemessener Artikel ohne Erfassung für Mengen (Rohware, Produktmix,
  Rhythmus, Wochenbericht) mit der geplanten Rohware — ausgewiesen als
  „davon geplant, nicht gewogen". Ausbeute und Leistung rechnen nur mit
  gewogenen Erfassungen; eine Kurz-Erfassung zählt dort weder mit noch als
  „ohne Ausbeute".
- **Im Board** steht an jeder Karte einer Produktion, die eine Stichprobe
  ist, „Stichprobe", und bei Artikeln im Einmessen der Stand („Einmessen
  4/10") — bis die Produktion erfasst ist.
- Eine Regel für alle Stellen: Zu erfassen ist eine Produktion, wenn ihr
  Artikel im Einmessen ist oder sie eine Stichprobe ist. Danach richten sich
  die Produktionserfassung („durch Einmessen erledigt"), die Erfassungsliste
  zum Drucken, das Paket fürs Handy, der Hinweis „noch nicht erfasst" in der
  Übersicht, der Tagesblick und die Frage „Was ist nicht erfasst?" im
  Assistenten. Erfassen darf man jede Produktion trotzdem.
- Der Stand wird nicht gespeichert, sondern jedes Mal aus der Historie
  gerechnet. Er steht im Artikel unter „Produktionsdaten" und in der
  Artikelstatistik. Die Planung rechnet weiter mit dem Ø der letzten
  10 Produktionen; das Einmessen ändert daran nichts.

## Handy-Erfassung

Die Android-App **Planer Erfassung** (`erfassung_app/`) ersetzt das Papier an
der Anlage: Produktionen, Maschineneinstellungen und Fotos werden dort
erfasst, wo sie anfallen. Der Weg vom PC aufs Handy ist ein QR-Code am
Bildschirm oder eine Datei, zurück eine E-Mail mit der Ergebnis-Datei oder
die Datei selbst — kein Server; die App hat nicht einmal die Berechtigung
fürs Internet (die E-Mail schickt die E-Mail-App des Handys). Hin geht
es dort, wo geplant wird: im **Planungsboard „Aufs Handy"** — für die
gezeigte Woche oder den gezeigten Tag, per QR-Code oder als Datei
(`lib/features/handy_erfassung/aufs_handy.dart`). Zurück in der
**Produktionserfassung „Vom Handy einlesen"**.

1. **Planer → Planungsboard → „Aufs Handy" → „Als Datei":** Das Paket
   (`Planer-Erfassung_….json`) enthält die noch nicht erfassten Produktionen
   der gezeigten Woche (oder des Tages) und die Maschineneinstellungen aller Artikel mit
   Prozesskette — Steckbrief-Felder, Plattentemperaturen, weitere Parameter
   und die Notiz, samt ihren Grenzen —, den Maschinenkatalog und je Artikel
   die Erfahrung aus den erfassten Produktionen (Ø Menge und Ø Zeit der
   letzten zehn, wie in der Planung) und wie viele Fotos der Planer von
   jedem Artikel schon hat (`fotosImPlaner`). Rezepturen und die
   Produktentwicklung stehen nicht darin.
2. **Aufs Handy** ziehen (Kabel, Freigabe …) und dort antippen („Öffnen mit
   Planer Erfassung") oder in der App „Datei öffnen".

   **Oder per QR-Code:** „Per QR-Code" zeigt dasselbe Paket
   gepackt (gzip) als Folge wechselnder QR-Codes, in der App „Per QR-Code
   empfangen" (oder im Menü „Paket per QR-Code") sammelt sie mit der Kamera
   ein — in beliebiger Reihenfolge; ein verpasstes Bild kommt in der
   nächsten Runde wieder, gzip prüft am Ende, dass nichts verfälscht ist.
   Ohne Haken bei „Auch Artikel ohne Produktion mitschicken" stehen nur die Artikel der
   geplanten Produktionen darin (eine Woche: rund 15 Bilder, wenige
   Sekunden), mit Haken alle (gut 450 Bilder, gut eine Minute je Runde).
   „Sicher" zeigt kleinere Codes, falls ein Handy die großen nicht liest.
   Das Format steht in `packages/erfassung_format/lib/src/qr_uebertragung.dart`.
   Die Erkennung (ML Kit über `mobile_scanner`) steckt in der App und läuft
   ohne Netz; die Netz-Berechtigungen, die sie mitbringt, entfernt das
   Manifest wieder.
3. **Erfassen:** Die App hat unten drei Bereiche — **Heute**, **Anlagen**,
   **Fotos** — und oben immer die Kamera fürs Musterfoto und **„An PC"** mit
   der Zahl dessen, was noch in keiner Ergebnis-Datei steht. „Heute" ist
   die Arbeitsliste: oben, was läuft (mit der Zeit seit dem Start), darunter,
   was bis heute offen ist, dann das Erfasste; morgen und später in der
   Woche stehen eingeklappt darunter. **„Start"** auf einer Karte hält die
   Uhrzeit des Handys als Start fest und zeigt, wie lange die Produktion
   nach der Erfahrung dauert und wann sie fertig ist — auf die Rohware
   hochgerechnet; gibt es für den Artikel noch keine erfasste Produktion
   mit Menge und Zeit, sagt die App das. Dasselbe zeigt „Jetzt" am Start
   in der Erfassung, und eine laufende Karte trägt „fertig gegen …". In der
   Erfassung steht die Dauer klein auch unter der Rohware und rechnet beim
   Tippen mit (ohne Eingabe mit der geplanten Menge). Hat der Planer schon
   ein Foto des Artikels, ist der Foto-Knopf ausgegraut („Foto schon im
   Programm"); ein neues gibt es in der Erfassung mit „Trotzdem ein neues
   Foto machen".
   **„Fertig"** öffnet die Erfassung mit
   der Uhrzeit im ersten noch leeren Ende — eingetragen werden Rohware,
   davon Fleisch, Fertigware (in den Mengenfeldern lässt sich rechnen:
   „270×10" ergibt 2.700 — die Tasten × + − ÷ = stehen unter dem Feld,
   gemerkt wird nur das Ergebnis), Start, **Ende Auflegen** und **Ende VPK**
   („Jetzt" übernimmt die Uhrzeit des Handys; Leistung und Produktionszeit
   zählen von Start bis Ende Auflegen, Ende VPK steht in der Historie),
   Bemerkung und Kürzel; Ausbeute, Verlust, Dauer und kg/h rechnet die App
   gleich aus. „Ohne Plan erfassen" steht unten in „Heute" und im Menü.
   **Zwischenspeichern:** Rohware und Startzeit lassen sich schon eintragen,
   solange die Produktion läuft. Über „Zwischenspeichern", beim Zurückgehen
   und wenn die App in den Hintergrund geht, bleibt alles stehen; die
   Produktion heißt dann „begonnen" (mit Startzeit: „läuft") und ist erst
   mit „Produktion erfassen" erfasst. Begonnenes steht in keiner
   Ergebnis-Datei.
   Unter **Anlagen** stehen oben die heute geplanten und die zuletzt
   geöffneten Artikel, darunter alle mit Suche; die grüne Zahl sagt, wie
   viel an einem Artikel geändert ist. Die Kette eines Artikels steht als
   Zeitstrahl da, die Werte je Schritt als Kacheln — geänderte grün. Je
   Schritt eintragen, was an der Anlage eingestellt ist — mit der vollen
   Tastatur, die Platten von Bratstraße
   und Kombiofen in einer Zeile in Laufrichtung (Platte 1 rechts); harte
   Grenzen blockieren, weiche warnen, wie am PC. Jede Eingabe ist sofort
   auf dem Handy gespeichert. Fehlt eine Maschine in der Kette, holt
   **„Maschine hinzufügen"** sie aus dem Katalog — vorgeschlagen hinter den
   letzten Schritt ihrer Abteilung, der Platz ist frei wählbar — und ihre
   Werte lassen sich gleich eintragen. Der Papierkorb an einem Schritt nimmt
   ihn aus der Kette; bis zum Einlesen holt „Behalten" ihn zurück.
4. **Fotos:** Beim Erfassen einer Produktion und bei den
   Maschineneinstellungen eines Artikels nimmt „Foto aufnehmen" ein **Foto
   aus der Produktion** auf — es gehört zum Artikel. „Musterfoto aufnehmen"
   (Kamera oben oder im Bereich „Fotos") fragt nur nach einer Bezeichnung;
   Projekte und Kunden
   stehen nicht auf dem Handy. Aufgenommen wird mit der Kamera-App des
   Handys (dafür braucht die App keine Kamera-Berechtigung — die fragt erst
   der QR-Scanner ab); das Bild kommt
   verkleinert zurück — längere Kante 1600 px, JPEG, rund 300 KB — und liegt
   im Ordner der App. Gleich nach der Aufnahme öffnet sich **Zuschneiden**:
   Ecken oder Kanten des Rahmens ziehen, innen verschieben, in
   Vierteldrehungen drehen — „Übernehmen" speichert den Ausschnitt,
   „Zurück" behält das ganze Foto, der Papierkorb verwirft es. Unter
   „Fotos" stehen alle als Raster zum Ansehen, nachträglichen Zuschneiden
   (Schere-Symbol in der großen Ansicht) und Löschen. Ein zugeschnittenes
   Foto trägt keine Aufnahmedaten mehr. Ein Foto, das schon
   an den Planer ging, ändert das Zuschneiden dort nicht mehr.
5. **„An PC"** zeigt, was in die Datei geht (Produktionen, Maschinenwerte,
   Prozessketten, Fotos) und was noch läuft. **„Per E-Mail an den PC"**
   öffnet die E-Mail-App des Handys mit Empfänger, Betreff und der
   Ergebnis-Datei als Anhang (beim ersten Mal fragt die App nach der
   Adresse und merkt sie sich, auch über ein neues Paket hinaus); nach dem
   Absenden bestätigt man „Ja, gesendet". Weitergereicht wird der Anhang
   über einen FileProvider aus dem Zwischenspeicher der App
   (`res/xml/dateien.xml`, `MainActivity.perMail`); über 15 MB warnt die
   App vorher. „Als Datei speichern" geht weiterhin — die Fotos stehen in
   beiden Fällen mit darin.

   **Verschlüsselt:** Jedes Paket trägt einen eigenen Schlüssel
   (`ergebnisSchluessel`), mit dem die App das Ergebnis verschlüsselt
   (`packages/erfassung_format/lib/src/ergebnis_schutz.dart`:
   ChaCha20-Poly1305 aus pointycastle über das gepackte Ergebnis, die
   Paket-ID offen, aber mitgeschützt). So darf es über jeden Weg zurück,
   auch über ein privates Postfach; eine unterwegs veränderte Datei liest
   der Planer nicht ein. Den Schlüssel leitet der Planer per HMAC-SHA256
   aus der Paket-ID und einem Geheimnis ab, das nur in seiner Datenbank
   steht (`app_settings`, `handy_ergebnis_geheimnis`, reist mit dem
   Backup) — gespeichert wird je Paket nichts. Geheim bleibt der Schlüssel
   nur, wenn das Paket per QR-Code aufs Handy kommt; als Datei reist er
   mit ihr. Ein Paket aus einem älteren Planer hat keinen Schlüssel —
   dann geht das Ergebnis wie bisher offen, und „An PC" sagt das. Am PC den Anhang speichern: Liegt ein neues
   Ergebnis (`Planer-Erfassung-Ergebnis_….json`) im Download-Ordner oder
   dort, woher zuletzt eins kam, bietet die Kachel es mit „Jetzt einlesen"
   an; übernommene bietet sie nicht wieder an (gemerkt wird der Zeitstempel
   aus dem Namen). Die Seite öffnet „Vom Handy einlesen" oben in der
   Produktionserfassung. Unter „Ergebnis vom Handy einlesen" zeigt der
   Planer, was sich ändern würde, und übernimmt nur, was angehakt ist:
   Produktionen landen in
   der Produktionserfassung (mit denselben Kennzahlen),
   Maschineneinstellungen am Schritt des Artikels. Hat sich ein Wert am PC
   inzwischen geändert, steht er als Konflikt da und ist nicht vorgewählt.
   Wurde die Kette eines Artikels am PC seit dem Paket neu angelegt (etwa
   beim Stammdaten-Import oder durch ein eingespieltes Backup), stimmen die
   Schritt-IDs nicht mehr: Dann gehen die Werte an den Schritt desselben
   Artikels, der ihre Felder hat — bei gleichen Anlagen nach Anlage und
   Nummer, die das Handy mitschickt —, und die Vorschau sagt „zugeordnet
   über das Feld". Ist das nicht eindeutig, fehlt der Wert mit Hinweis.
   Unter **Prozessketten** stehen Maschinen, die dazukommen oder wegfallen:
   Eine neue kommt hinter denselben Schritt wie auf dem Handy (gibt es den
   nicht mehr, ans Ende ihrer Abteilung), mit den Werten, die an ihr
   eingetragen wurden; ein entfernter Schritt fällt weg, seine
   Leistungsdaten gehen wie beim Entfernen am PC an den nächsten Schritt
   seiner Abteilung.
   Fehlt die Maschine inzwischen im Katalog oder hätte die Kette mehr als
   20 Schritte, lässt sich die Änderung nicht übernehmen.
   Fotos aus der Produktion kommen zum Artikel (Reiter „Infos" → **Fotos**:
   das Referenzbild vorn, dahinter die neuesten; antippen zeigt ein Foto
   groß, dort wird es zum Referenzbild, bekommt eine Bemerkung oder wird
   gelöscht — „Foto hinzufügen" nimmt auch Bilder vom PC). Musterfotos
   kommen verschlüsselt in den **Foto-Eingang** auf der Übersicht der
   Produktentwicklung und werden dort einem Projekt zugeordnet, auf Wunsch
   gleich als Produktfoto (später geht das im Projekt unter „Dateien" oder
   über „Foto wählen…"; mit der Freigabe wandert das Produktfoto in die
   Artikelkarte); ist die Produktentwicklung auf dem Rechner nicht
   eingerichtet, bleiben sie in der Datei. Beim Übernehmen verlieren Fotos
   Aufnahmeort und Kameradaten. Dasselbe Ergebnis zweimal einzulesen ändert
   nichts.

Das Austauschformat liegt als eigenes Paket in `packages/erfassung_format/`
und wird von Planer und App benutzt — so passen beide zusammen. Ein Ergebnis
mit Fotos trägt die Fassung 2, eines mit geänderten Prozessketten die
Fassung 3, eines mit dem Ende an der Verpackung die Fassung 4 und eines mit
Kurz-Erfassung die Fassung 5; ein Planer auf älterem Stand sagt dann, dass er die Datei nicht
liest, statt etwas wegzulassen. Ein Paket aus einem älteren Planer hat
keinen Maschinenkatalog — „Maschine hinzufügen" sagt dann, dass ein neues
Paket nötig ist.

## Daten und Sicherung

- **Datenbank:** SQLite über [drift](https://drift.simonbinder.eu/), Datei
  `produktion_planer.sqlite` im Dokumente-Ordner, Schema-Version 42.
- **Backups** (`.planerbackup`, gepackt) liegen im Ordner `backups` unter den
  Dokumenten oder in einem selbst gewählten Ordner. Nach Änderungen sichert die
  App automatisch (höchstens einmal je Minute) und beim Beenden, wenn sich seit
  dem letzten Backup etwas geändert hat. Aufbewahrt werden die letzten zehn
  Auto-Backups, dazu für sieben Tage je Tag und für vier Wochen je Woche das
  letzte. Geschrieben wird über eine Zwischendatei — ein abgebrochenes Backup
  hinterlässt keine halbe Datei. Vor jedem Wiederherstellen schreibt die App
  den aktuellen Stand weg. Ältere Backup-Versionen (ab 1.0) lassen sich weiter
  einspielen. „Daten verwalten" zeigt die fünf neuesten Backups gleich, die
  älteren hinter „Alle anzeigen".
- **Angehängte Dateien** der Produktentwicklung (PDFs, Mails,
  Spezifikationen) und die **Fotos der Artikel** stehen nicht in jedem
  Auto-Backup, sondern einmal im Ordner `planer_dateien` neben den Backups,
  benannt nach der Prüfsumme ihres Inhalts (die Dateien der
  Produktentwicklung verschlüsselt); das Backup nennt nur die Prüfsummen. Was
  kein Backup mehr nennt, räumt die App einmal am Tag weg. Zum Umziehen auf
  einen anderen Rechner das **Komplett-Backup** nehmen (Daten →
  Komplett-Backup): eine Datei mit allem, auch den Dateien und Fotos. Fehlen
  einem Auto-Backup beim Wiederherstellen Dateien oder Fotos, spielt die App
  nichts ein.
- **Auftragsbestand im Backup** (ab Backup-Version 1.8): der eingelesene
  Navision-Bericht und der Stand davor für „Änderungen" — nach dem
  Wiederherstellen passt er zu Board und Bedarf. Ein älteres Backup kennt
  ihn nicht und lässt den Auftragsbestand des Rechners, wie er ist.
- **Stand der Navision-Artikelübersicht im Backup** (ab Backup-Version 1.9):
  Tabelle `navision_artikel`. Ein älteres Backup kennt ihn nicht und lässt
  den des Rechners stehen.
- **Produktentwicklung im Backup:** verschlüsselt. Ein Backup ohne diesen Teil
  lässt die lokalen Entwicklungsdaten unberührt, ebenso „App zurücksetzen".
  Auf demselben Rechner eingespielt, bleibt das aktuelle Passwort; ein Backup
  von einem anderen Rechner öffnet das Passwort, das dort galt. Der
  DeepL-Schlüssel bleibt auf dem Rechner und geht nie ins Backup.
- **Stammdaten-Mappe** (Excel): wird bei jedem Export frisch aus der
  Datenbank gebaut — Blätter „Anlagen", „Steckbriefe" und je Artikel eines.
  In Excel bearbeitet, lässt sie sich wieder einlesen. Im Block
  „HISTORISCHE DATEN" stehen die erfassten Produktionen, ganz rechts die
  Fleischeinwaage — ältere Mappen ohne diese Spalte lassen sich weiter
  einlesen. Den Maschinen-Katalog gibt es zusätzlich als eigene Mappe.

### Tabellen

| Bereich            | Tabellen                                                                                                     |
| ------------------ | ------------------------------------------------------------------------------------------------------------ |
| Stammdaten         | `products`, `product_steps`, `product_step_parameters`, `machines`, `machine_parameter_defs`, `parameter_grenzen`, `zusatzzeiten`, `navision_artikel`, `artikel_fotos`, `artikel_foto_inhalte` |
| Planung            | `production_tasks`, `demands`, `tagesaufgaben`, `auftragsbestand_artikel`, `auftragsbestand_positionen` (dazu je `…_vorher` für den Vergleich) |
| Ist und Archiv     | `production_history`, `week_snapshots`                                                                       |
| Sonstiges          | `app_settings`                                                                                               |
| Produktentwicklung | `entwicklung_zutaten`, `entwicklung_rezepturen`, `entwicklung_rezeptur_versionen`, `entwicklung_rezeptur_positionen`, `entwicklung_gesamtprojekte`, `entwicklung_projekte`, `entwicklung_projekt_eintraege`, `entwicklung_dateien`, `entwicklung_datei_inhalte`, `entwicklung_fliessdiagramme` |

## Entwickeln

```bash
flutter pub get

# drift-Code erzeugen — vor dem ersten Build und nach jeder Änderung
# an den Tabellen unter lib/core/database/tables/
dart run build_runner build --delete-conflicting-outputs

flutter run -d windows      # oder: -d linux, -d macos

flutter analyze             # muss ohne Befund durchlaufen
flutter test
```

`lib/core` enthält Datenbank, Dienste, Konstanten und gemeinsame Bausteine,
`lib/features/<bereich>` je Bereich die Oberfläche. Die Lints sind streng
(u. a. `require_trailing_commas`, `prefer_const_constructors`,
`strict-casts`).

**Ansichten halten sich selbst aktuell:** Übersicht, Board, Bedarf,
Auftragsbestand samt „Änderungen", Erfassung und Artikelliste laden neu,
sobald sich in der Datenbank etwas ändert, egal wo in der App
(`neuLadenBeiAenderung` in `lib/core/providers/daten_waechter.dart`, am
Anfang des Providers). Einen „Aktualisieren"-Knopf gibt es dort nicht mehr.
Der Planungsvorschlag bleibt ein Entwurf und rechnet nur auf Knopfdruck
neu, die Statistik ebenso.

Zwei Tests wachen über die Daten:

- `test/migration_test.dart` öffnet eine Datenbank aus **jeder früheren
  Schema-Version** (`test/schemata/vNN.sql`, je Tabelle eine Zeile) mit dem
  heutigen Stand: gleiches Schema wie eine neue Datenbank, keine Zeile
  verloren, alles lesbar. Er merkt auch, wenn sich eine Tabelle ändert,
  ohne dass `schemaVersion` steigt. Für eine neue Version legt er die
  Schema-Datei selbst an und sagt das — sie gehört dann mit eingecheckt.
- `test/backup_vollstaendig_test.dart` füllt **jede Tabelle**, sichert,
  stellt auf einer leeren Datenbank wieder her und vergleicht. Eine neue
  Tabelle, die im Backup fehlt, fällt hier auf. Was bewusst nicht im Backup
  stehen soll, müsste der Test beim Namen nennen — zurzeit nichts.

Die CI (`.github/workflows/desktop_build.yml`) läuft bei jedem Push und Pull
Request auf `main`: Codegen, Analyse und Tests mit Flutter 3.41.6, danach
Release-Builds für Linux, Windows und macOS als herunterladbare ZIPs.

Die Android-App ist ein eigenes Flutter-Projekt:

```bash
cd erfassung_app
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

`.github/workflows/erfassung_apk.yml` baut die APK bei Änderungen an der App
oder am Austauschformat (und auf Knopfdruck) und hängt sie als Artefakt
`planer-erfassung-apk` an den Lauf. Sind die vier `ANDROID_…`-Secrets
hinterlegt (siehe Kopf der Datei), signiert immer derselbe Schlüssel — nur
dann lässt sich eine neue APK über die alte installieren.

## Grundsätze

- **Offline:** Die App funktioniert ohne Netz; Backups sind das
  Sicherungsmodell.
- **UUIDs statt fortlaufender Nummern**, **Soft-Delete** (`deleted_at`) und
  `updated_at`, gesetzt in der Repository-Schicht.
- **Nachvollziehbare Zahlen:** Dauer, Verlust und Leistung sind Mittelwerte
  aus erfassten Produktionen oder hinterlegte Werte — nie geschätzt.
- **Öffentliches Repository:** keine echten Kunden-, Auftrags- oder
  Rezepturdaten und keine Firmenvorlagen. Tests arbeiten ausschließlich mit
  erfundenen Daten.
