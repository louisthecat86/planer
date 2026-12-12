import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'tables/app_settings.dart';
import 'tables/auftragsbestand.dart';
import 'tables/machine_parameter_defs.dart';
import 'tables/machines.dart';
import 'tables/parameter_grenzen.dart';
import 'tables/product_step_parameters.dart';
import 'tables/product_steps.dart';
import 'tables/production_history.dart';
import 'tables/demands.dart';
import 'tables/entwicklung.dart';
import 'tables/production_tasks.dart';
import 'tables/artikel_fotos.dart';
import 'tables/navision_artikel.dart';
import 'tables/products.dart';
import 'tables/tagesaufgaben.dart';
import 'tables/week_snapshots.dart';
import 'tables/zusatzzeiten.dart';

part 'database.g.dart';

/// Die lokale SQLite-Datenbank der App.
///
/// Alle Tabellen sind sync-vorbereitet (UUID-IDs, created_at/updated_at,
/// deleted_at für Soft-Delete). Die Wartung der Sync-Felder liegt
/// **in der Repository-Schicht** — drift setzt sie nicht automatisch.
///
/// Nach Änderungen an den Tabellen-Dateien unbedingt ausführen:
///     dart run build_runner build --delete-conflicting-outputs
@DriftDatabase(
  tables: [
    Products,
    ProductSteps,
    ProductStepParameters,
    Machines,
    ProductionTasks,
    ProductionHistory,
    AppSettings,
    WeekSnapshots,
    Demands,
    ParameterGrenzen,
    MachineParameterDefs,
    Zusatzzeiten,
    AuftragsbestandArtikel,
    AuftragsbestandPositionen,
    AuftragsbestandArtikelVorher,
    AuftragsbestandPositionenVorher,
    Tagesaufgaben,
    ArtikelFotos,
    ArtikelFotoInhalte,
    // Der Stand der Navision-Artikelübersicht — für Muster und Zutaten.
    NavisionArtikel,
    // Produktentwicklung — hinter eigenem Passwort, im Backup verschlüsselt.
    EntwicklungZutaten,
    EntwicklungRezepturen,
    EntwicklungRezepturVersionen,
    EntwicklungRezepturPositionen,
    EntwicklungGesamtprojekte,
    EntwicklungProjekte,
    EntwicklungProjektEintraege,
    EntwicklungDateien,
    EntwicklungDateiInhalte,
    EntwicklungFliessdiagramme,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// Nur für Tests: Datenbank auf einem frei wählbaren Executor.
  ///
  /// Der normale Konstruktor legt die SQLite-Datei im Anwendungsordner an —
  /// in einem Test wäre das ein gemeinsamer Zustand zwischen Testläufen und
  /// bräuchte ein Dateisystem. Mit `NativeDatabase.memory()` bekommt jeder
  /// Test eine frische, leere Datenbank im Arbeitsspeicher, auf die
  /// `onCreate` dasselbe Schema anlegt wie in der echten App.
  AppDatabase.forTesting(super.executor);

  /// Konstruktor für Tests — erlaubt Injection eines In-Memory-Executors.

  @override
  int get schemaVersion => 46;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await _createIndexes();
        },
        onUpgrade: (m, from, to) async {
          // --- v1 ? v2: Basis-Erweiterung products/product_steps -------
          if (from < 2) {
            await _addColumnIfNotExists('products', 'verpackungsart', 'TEXT');
            await _addColumnIfNotExists('products', 'gebinde_groesse_kg', 'REAL');
            await _addColumnIfNotExists('products', 'haltbarkeit_tage', 'INTEGER');
            await _addColumnIfNotExists('products', 'gesamt_ausbeute_faktor', 'REAL');
            await _addColumnIfNotExists('products', 'mindest_vorlaufzeit_tage', 'INTEGER');
            await _addColumnIfNotExists('products', 'planungsgruppe', 'TEXT');

            await _addColumnIfNotExists('product_steps', 'ausbeute_faktor', 'REAL');
            await _addColumnIfNotExists('product_steps', 'wartezeit_minuten', 'REAL');
            await _addColumnIfNotExists('product_steps', 'min_chargen_kg', 'REAL');
            await _addColumnIfNotExists('product_steps', 'max_chargen_kg', 'REAL');
            await _addColumnIfNotExists('product_steps', 'kerntemperatur_ziel', 'REAL');
            await _addColumnIfNotExists('product_steps', 'raumtemperatur_max', 'REAL');
            await _addColumnIfNotExists('product_steps', 'maschine', 'TEXT');
            await _addColumnIfNotExists('product_steps', 'maschinen_einstellungen_json', 'TEXT');
          }

          // --- v2 ? v3: Produktgruppen + gruppenspezifische Felder -----
          if (from < 3) {
            // Produktgruppe
            await _addColumnIfNotExists('products', 'produktgruppe', 'TEXT');

            // Temperaturen (gruppenübergreifend)
            await _addColumnIfNotExists('products', 'ziel_kerntemp_c', 'REAL');
            await _addColumnIfNotExists('products', 'kutter_endtemp_c', 'REAL');

            // Brät / Wurst
            await _addColumnIfNotExists('products', 'braet_feinheit', 'TEXT');
            await _addColumnIfNotExists('products', 'kochkammer_programm', 'TEXT');
            await _addColumnIfNotExists('products', 'raeucherart', 'TEXT');

            // Rohwurst / Reifung
            await _addColumnIfNotExists('products', 'startkultur', 'TEXT');
            await _addColumnIfNotExists('products', 'reifezeit_tage', 'INTEGER');
            await _addColumnIfNotExists('products', 'klimaprogramm', 'TEXT');
            await _addColumnIfNotExists('products', 'ziel_ph', 'REAL');
            await _addColumnIfNotExists('products', 'ziel_aw', 'REAL');
            await _addColumnIfNotExists('products', 'gewichtsverlust_prozent', 'REAL');

            // Pökelware
            await _addColumnIfNotExists('products', 'poekelart', 'TEXT');
            await _addColumnIfNotExists('products', 'lake_konzentration_prozent', 'REAL');
            await _addColumnIfNotExists('products', 'poekelzeit_tage', 'INTEGER');
            await _addColumnIfNotExists('products', 'tumbelzeit_min', 'REAL');

            // Aufschnitt
            await _addColumnIfNotExists('products', 'basis_produkt_artikelnummer', 'TEXT');
            await _addColumnIfNotExists('products', 'scheibendicke_mm', 'REAL');
            await _addColumnIfNotExists('products', 'scheiben_pro_packung', 'INTEGER');
            await _addColumnIfNotExists('products', 'packungsgewicht_g', 'REAL');
            await _addColumnIfNotExists('products', 'map_gas', 'TEXT');

            // Bratstraße
            await _addColumnIfNotExists('products', 'formgewicht_g', 'REAL');
            await _addColumnIfNotExists('products', 'form', 'TEXT');
            await _addColumnIfNotExists('products', 'bratgrad', 'TEXT');
            await _addColumnIfNotExists('products', 'panierart', 'TEXT');
            await _addColumnIfNotExists('products', 'panier_aufnahme_prozent', 'REAL');

            // Hackprodukte
            await _addColumnIfNotExists('products', 'fleischanteil_typ', 'TEXT');
            await _addColumnIfNotExists('products', 'gesamtdurchlaufzeit_max_std', 'REAL');
            await _addColumnIfNotExists('products', 'wolf_lochscheibe_mm', 'REAL');
            await _addColumnIfNotExists('products', 'abkuehlgradient', 'TEXT');

            // Braten
            await _addColumnIfNotExists('products', 'braten_variante', 'TEXT');
            await _addColumnIfNotExists('products', 'fuellung', 'TEXT');
            await _addColumnIfNotExists('products', 'netzbindung', 'INTEGER'); // bool in SQLite

            // Sous Vide
            await _addColumnIfNotExists('products', 'sv_badtemp_c', 'REAL');
            await _addColumnIfNotExists('products', 'sv_garzeit_std', 'REAL');

            // Angebratene Brühwurst
            await _addColumnIfNotExists('products', 'anbratgrad', 'TEXT');

            // product_steps — Programm-Felder
            await _addColumnIfNotExists('product_steps', 'kochkammer_programm', 'TEXT');
            await _addColumnIfNotExists('product_steps', 'klimaprogramm', 'TEXT');
            await _addColumnIfNotExists('product_steps', 'bratparameter', 'TEXT');

            // Index auf Produktgruppe (häufige Filter-Query)
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_products_produktgruppe '
              'ON products(produktgruppe)',
            );
          }

          // --- v3 ? v4: Anlagen-Katalog + flexible Schritt-Parameter ---
          if (from < 4) {
            await m.createTable(machines);
            await m.createTable(productStepParameters);

            await _addColumnIfNotExists('product_steps', 'maschine_id', 'TEXT');
            await _addColumnIfNotExists('product_steps', 'prozessschritt', 'TEXT');
            await _addColumnIfNotExists('product_steps', 'menge_kg', 'REAL');

            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_machines_abteilung '
              'ON machines(abteilung)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_machines_name '
              'ON machines(name)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_step_params_step_id '
              'ON product_step_parameters(step_id, reihenfolge)',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_step_params_name '
              'ON product_step_parameters(parameter_name)',
            );
          }

          // --- v4 ? v5: App-Settings für Excel-Export-Workflow ---------
          if (from < 5) {
            await m.createTable(appSettings);
          }

          // --- v5 ? v6: Historische Produktionsdaten je Artikel --------
          if (from < 6) {
            await m.createTable(productionHistory);
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_production_history_product '
              'ON production_history(product_id, datum)',
            );
          }

          // --- v6 ? v7: Manuelle Reihenfolge der Tasks je Abteilung/Tag -
          if (from < 7) {
            await _addColumnIfNotExists(
              'production_tasks',
              'sortierung',
              'INTEGER NOT NULL DEFAULT 0',
            );
          }

          // --- v7 -> v8: Eingefrorene Wochen-Snapshots ------------------
          if (from < 8) {
            await m.createTable(weekSnapshots);
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_week_snapshots_start '
              'ON week_snapshots(wochen_start)',
            );
          }

          // --- v8 -> v9: Kapazität je ANLAGE statt je Abteilung ---------
          //
          // In der Verpackung laufen mehrere Anlagen echt parallel. Bisher
          // rechnete das Board mit EINER 8-h-Kapazität pro Abteilung, was
          // dort zwangsläufig zu Scheinüberbuchung führte.
          //
          // Neu: Aufträge kennen ihre Anlage; Anlagen können eine eigene
          // Kapazitätsspur haben.
          if (from < 9) {
            await _addColumnIfNotExists(
              'production_tasks',
              'maschine_id',
              'TEXT',
            );
            await _addColumnIfNotExists(
              'machines',
              'ist_planungsressource',
              'INTEGER NOT NULL DEFAULT 0',
            );
            await _addColumnIfNotExists(
              'machines',
              'kapazitaet_minuten_pro_tag',
              'REAL NOT NULL DEFAULT 540',
            );
            await _addColumnIfNotExists(
              'machines',
              'eignung_hinweis',
              'TEXT',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_production_tasks_maschine '
              'ON production_tasks(maschine_id)',
            );

            // Bestehende Aufträge bekommen die Anlage ihres Prozessschritts
            // (gleiche Abteilung) — sonst landeten sie in der Spur „ohne
            // Anlage" und die Auslastung wäre falsch verteilt.
            await customStatement('''
              UPDATE production_tasks
                 SET maschine_id = (
                       SELECT ps.maschine_id
                         FROM product_steps ps
                        WHERE ps.product_id = production_tasks.product_id
                          AND ps.abteilung  = production_tasks.abteilung
                          AND ps.deleted_at IS NULL
                          AND ps.maschine_id IS NOT NULL
                        ORDER BY ps.reihenfolge
                        LIMIT 1
                     )
               WHERE maschine_id IS NULL
            ''');
          }

          // --- v9 -> v10: Bedarfsliste ---------------------------------
          //
          // Der Auslöser der Produktion (Bestellungen abzüglich Bestand)
          // lag bisher nur im Kopf des Planers. Die Bedarfsliste macht ihn
          // sichtbar; die Aufträge verweisen darauf zurück.
          if (from < 10) {
            await m.createTable(demands);
            await _addColumnIfNotExists(
              'production_tasks',
              'bedarf_id',
              'TEXT',
            );
            await _addColumnIfNotExists(
              'production_tasks',
              'fertig_menge_kg',
              'REAL',
            );
            await customStatement(
              'CREATE INDEX IF NOT EXISTS idx_production_tasks_bedarf '
              'ON production_tasks(bedarf_id)',
            );
          }

          // --- v10 -> v11: Regelarbeitszeit 8 h -> 9 h ------------------
          //
          // Die Abteilungen arbeiten regulär 9 Stunden. Wir heben nur die
          // Anlagen, die noch exakt auf dem alten Default (480 min = 8 h)
          // stehen — also nie manuell angepasst wurden. Wer bereits einen
          // abweichenden Wert gepflegt hat, behält ihn.
          if (from < 11) {
            await customStatement(
              'UPDATE machines SET kapazitaet_minuten_pro_tag = 540 '
              'WHERE kapazitaet_minuten_pro_tag = 480',
            );
          }

          // --- v11 -> v12: Plausibilitätsgrenzen für Parameter ----------
          if (from < 12) {
            await m.createTable(parameterGrenzen);
          }

          // --- v12 -> v13: Maschinen-Steckbriefe (Parameterdefinitionen) -
          if (from < 13) {
            await m.createTable(machineParameterDefs);
          }

          // --- v13 -> v14: Rüst-/Reinigungszeiten je Tag und Spur -------
          // Ohne sie war die Tagesauslastung zu optimistisch: Umrüsten und
          // Reinigen blockieren dieselbe Anlage wie die Produktion.
          if (from < 14) {
            await m.createTable(zusatzzeiten);
          }

          // --- v14 -> v15 und v15 -> v16: Navision-Katalog und
          // Einheiten-Umrechnung. Beide Tabellen gehörten zum Weg
          // „Navision → Bedarf" und sind seit v29 entfernt — für ältere
          // Datenbanken ist hier nichts mehr anzulegen.
          // --- v16 -> v17: Pflegestatus für Artikel ----------------
          // Stub-Artikel aus dem Navision-Abgleich werden mit
          // ist_eingepflegt = 0 angelegt. Bestehende Artikel gelten
          // dank DEFAULT 1 automatisch als eingepflegt.
          if (from < 17) {
            await _addColumnIfNotExists(
              'products',
              'ist_eingepflegt',
              'INTEGER NOT NULL DEFAULT 1',
            );
          }

          if (from < 19) {
            // Bewusst auch für Datenbanken, die schon auf 18 stehen: Der
            // erste Anlauf ist unterwegs abgebrochen, und die Routine ist
            // so gebaut, dass ein zweiter Lauf nichts kaputtmacht.
            await _migrationKombiofenAufraeumen();
          }

          if (from < 20) {
            await _migrationAltnamenZusammenfuehren();
          }

          if (from < 21) {
            // Die alte Excel-Vorlage lag als Base64-Text in app_settings —
            // mehrere Megabyte, die in jedem Backup mitgesichert wurden.
            // Seit der Generator die Mappe selbst baut, liest sie niemand
            // mehr.
            await customStatement(
              "DELETE FROM app_settings WHERE key IN ("
              "'last_import_excel_bytes', 'last_import_excel_filename', "
              "'last_import_datum')",
            );
          }

          if (from < 22) {
            await _migrationMultivacTef2NachVerpackung();
          }

          if (from < 23) {
            await _migrationStandardKapazitaetAuf10Stunden();
          }

          // --- v23 → v24: Artikelmerkmale für die Planungsreihenfolge ---
          // Allergene, Qualitäts- und Verarbeitungsstufe entscheiden, in
          // welcher Reihenfolge Artikel an einem Tag laufen dürfen. Die
          // Verpackungsangaben hängen mit dran, weil sie in derselben
          // Maske gepflegt werden.
          //
          // Alle Spalten bleiben NULL: Nicht gepflegt ist etwas anderes
          // als „hat keine Allergene", und der Wizard soll raten nicht
          // mit einem Default verwechseln.
          if (from < 24) {
            await _addColumnIfNotExists('products', 'allergene', 'TEXT');
            await _addColumnIfNotExists(
              'products',
              'qualitaetsstufe',
              'TEXT',
            );
            await _addColumnIfNotExists(
              'products',
              'verarbeitungsstufe',
              'TEXT',
            );
            await _addColumnIfNotExists(
              'products',
              'verpackungsformen',
              'TEXT',
            );
            await _addColumnIfNotExists('products', 'karton_groesse', 'TEXT');
            await _addColumnIfNotExists(
              'products',
              'karton_bedruckung',
              'TEXT',
            );
            await _addColumnIfNotExists(
              'products',
              'packungen_pro_karton',
              'INTEGER',
            );
            await _addColumnIfNotExists(
              'products',
              'fuellmenge_netto_g',
              'REAL',
            );
            await _addColumnIfNotExists('products', 'abgabeart', 'TEXT');
          }

          // --- v24 → v25: Schreibfehler aus dem ersten Katalog ----------
          // „Mehrkopfwage", „Gaszeizt", „Verzögerung belüftung …". Sie
          // hängen an gepflegten Werten, deshalb wird umbenannt statt neu
          // angelegt.
          //
          // Diese Migration lief kurzzeitig als v22 und überschrieb dabei
          // die Nummern 22–24. Eine Datenbank, die in der Zwischenzeit
          // geöffnet wurde, steht deshalb auf 22 und durchläuft 23 und 24
          // ein zweites Mal — beide sind dafür gebaut: 23 hebt nur Spuren,
          // die noch genau auf 540 stehen, 24 legt Spalten nur an, wenn sie
          // fehlen.
          if (from < 25) {
            await _migrationSchreibfehler();
          }

          // --- v25 → v26: Auftragsbestand aus Navision ------------------
          // Aufträge je Kunde mit Warenausgangsdatum und Nettogewicht.
          // Zwei reine Import-Tabellen, jeder Import ersetzt den Stand.
          // createTable arbeitet mit IF NOT EXISTS und ist damit auch bei
          // einem zweiten Lauf harmlos.
          if (from < 26) {
            await m.createTable(auftragsbestandArtikel);
            await m.createTable(auftragsbestandPositionen);
          }

          // --- v26 → v27: Produktion ↔ Auftragszeilen -------------------
          // An der Wurzel einer Kette steht, für welche Auftragszeilen sie
          // eingeplant wurde. Leer bei allem, was bisher geplant ist.
          if (from < 27) {
            await _addColumnIfNotExists(
              'production_tasks',
              'auftrags_zeilen',
              'TEXT',
            );
          }

          // --- v27 → v28: Planungsaufträge für den Planungsvorschlag ---
          // Ein Bedarf kann die gebündelten Auftragszeilen tragen, aus
          // denen er im Auftragsbestand entstanden ist.
          if (from < 28) {
            await _addColumnIfNotExists('demands', 'auftrags_zeilen', 'TEXT');
          }

          // --- v28 → v29: Navision-Bedarfsweg entfernt ------------------
          // Katalog und Umrechnungsfaktoren dienten nur dazu, aus der
          // Navision-Artikelübersicht Bedarf zu machen. Bedarf entsteht
          // jetzt im Auftragsbestand; die Artikelübersicht liefert nur
          // noch Stammdaten und wird nicht mehr gespeichert.
          if (from < 29) {
            await customStatement(
              'DROP TABLE IF EXISTS navision_artikel_katalog',
            );
            await customStatement(
              'DROP TABLE IF EXISTS navision_umrechnungen',
            );
          }

          // --- v29 → v30: Auftragsbestand vor dem letzten Einlesen ------
          // Grundlage der Änderungsansicht: Jedes Einlesen kopiert den
          // bisherigen Stand dorthin, bevor es ihn ersetzt. createTable
          // arbeitet mit IF NOT EXISTS.
          if (from < 30) {
            await m.createTable(auftragsbestandArtikelVorher);
            await m.createTable(auftragsbestandPositionenVorher);
          }

          // --- v30 → v31: Sonstige Aufgaben im Wochenboard --------------
          // Von Hand eingetragene Aufgaben je Abteilung und Tag, abhakbar
          // und auf andere Tage verschiebbar. createTable arbeitet mit
          // IF NOT EXISTS.
          if (from < 31) {
            await m.createTable(tagesaufgaben);
          }

          // --- v31 → v32: Produktentwicklung ---------------------------
          // Zutaten, Rezepturen mit Versionen, Projekte mit Verlauf und
          // Dateien, Fließdiagramme. createTable arbeitet mit
          // IF NOT EXISTS.
          if (from < 32) {
            await m.createTable(entwicklungZutaten);
            await m.createTable(entwicklungRezepturen);
            await m.createTable(entwicklungRezepturVersionen);
            await m.createTable(entwicklungRezepturPositionen);
            await m.createTable(entwicklungProjekte);
            await m.createTable(entwicklungProjektEintraege);
            await m.createTable(entwicklungDateien);
            await m.createTable(entwicklungDateiInhalte);
            await m.createTable(entwicklungFliessdiagramme);
          }

          // --- v32 → v33: Angaben für die Spezifikation ----------------
          // Toleranz, Lagerung, Haltbarkeit, Produkthinweise, Spuren und
          // Verpackung eines Entwicklungsprojekts, als JSON.
          if (from < 33) {
            await _addColumnIfNotExists(
              'entwicklung_projekte',
              'spezifikation',
              'TEXT',
            );
          }

          // --- v33 → v34: Gesamtprojekte mit Mustern ------------------
          // Eine Anfrage, aus der mehrere Muster entstehen: Das
          // Gesamtprojekt sammelt Korrespondenz und Unterlagen, jedes Muster
          // ist ein Projekt mit Verweis darauf. createTable arbeitet mit
          // IF NOT EXISTS.
          if (from < 34) {
            await m.createTable(entwicklungGesamtprojekte);
            await _addColumnIfNotExists(
              'entwicklung_projekte',
              'gesamtprojekt_id',
              'TEXT',
            );
          }

          // --- v34 → v35: Fleischeinwaage je Produktion ---------------
          // Wie viel von der Rohware Fleisch war — die Rohware zählt alle
          // Zutaten mit.
          if (from < 35) {
            await _addColumnIfNotExists(
              'production_history',
              'kg_fleischeinwaage',
              'REAL',
            );
          }

          // --- v35 → v36: Prüfsumme der angehängten Dateien -----------
          // Unter ihr liegt eine Datei einmal in der Ablage neben den
          // Backups, statt in jedem Backup ganz. Leer bei vorhandenen
          // Dateien — das nächste Backup rechnet sie nach.
          if (from < 36) {
            await _addColumnIfNotExists(
              'entwicklung_dateien',
              'pruefsumme',
              'TEXT',
            );
          }

          // --- v36 → v37: geplante Fleischeinwaage --------------------
          // An der Wurzel der Kette, wie die Fertigmenge. Leer bei
          // vorhandenen Produktionen — dann rechnet die App mit dem
          // Fleischanteil.
          if (from < 37) {
            await _addColumnIfNotExists(
              'production_tasks',
              'fleisch_menge_kg',
              'REAL',
            );
          }

          // --- v37 → v38: Originaletikett eines Projekts --------------
          // Der Scan des gedruckten Etiketts beim Etikett nach LMIV.
          if (from < 38) {
            await _addColumnIfNotExists(
              'entwicklung_projekte',
              'etikett_datei_id',
              'TEXT',
            );
          }

          // --- v38 → v39: Ausschnitt des Originaletiketts -------------
          // Was der Bericht vom Scan vergrößert zeigt. Leer: das ganze
          // Etikett, wie bisher.
          if (from < 39) {
            await _addColumnIfNotExists(
              'entwicklung_projekte',
              'etikett_ausschnitt',
              'TEXT',
            );
          }

          // --- v39 → v40: Fotos zum Artikel ----------------------------
          // An der Anlage mit der App aufgenommen oder am PC hinzugefügt:
          // die Angaben und, getrennt davon, das Bild. createTable
          // arbeitet mit IF NOT EXISTS.
          if (from < 40) {
            await m.createTable(artikelFotos);
            await m.createTable(artikelFotoInhalte);
          }
          if (from < 41) {
            // Der Stand der Navision-Artikelübersicht: daran erkennt die
            // App Muster („Nummer 2") und, was Rohware oder Zutat ist.
            await m.createTable(navisionArtikel);
          }
          if (from < 42) {
            // Tabellen aus einem frühen Entwurf (Rohwaren, Chargen,
            // Produktionsläufe, Abhängigkeiten, Bestelllisten), die nie
            // benutzt wurden. Kinder zuerst, falls Fremdschlüssel greifen;
            // ihre Indizes gehen mit.
            for (final t in const [
              'order_list_items',
              'product_raw_materials',
              'raw_material_batches',
              'raw_materials',
              'production_runs',
              'task_dependencies',
            ]) {
              await customStatement('DROP TABLE IF EXISTS $t');
            }
          }
          if (from < 43) {
            // Ende an der Verpackung — neben Start und Ende Auflegen. Nur
            // wenn sie fehlt: Eine Datenbank, die älter als die Historie
            // ist, legt die Tabelle weiter oben schon mit ihr an.
            await _addColumnIfNotExists(
              'production_history',
              'ende_vpk',
              'TEXT',
            );
          }
          if (from < 44) {
            // Erfassung je Artikel: wo die Linie endet und ob die
            // Fertigware später nachgetragen wird.
            await _addColumnIfNotExists('products', 'linien_ende', 'TEXT');
            await _addColumnIfNotExists(
              'products',
              'fertigware_folgt',
              'INTEGER',
            ); // bool in SQLite
          }
          if (from < 45) {
            // Zwischenabschluss in der Prozesskette: Folgeschritt als
            // eigene Karte und eigene Erfassung.
            await _addColumnIfNotExists(
              'product_steps',
              'zwischenabschluss_danach',
              'INTEGER',
            );
            await _addColumnIfNotExists(
              'production_tasks',
              'folgeschritt',
              'INTEGER',
            );
            await _addColumnIfNotExists(
              'production_history',
              'folge_datum',
              'INTEGER',
            );
            for (final spalte in const [
              'folge_startzeit',
              'folge_endzeit',
              'folge_ende_vpk',
            ]) {
              await _addColumnIfNotExists('production_history', spalte, 'TEXT');
            }
          }
          if (from < 46) {
            // Mehrere Zwischenabschlüsse: Abschnitte je Auftrag, Zeiten je
            // Abschnitt, Abschnitte ohne Erfassung.
            await _addColumnIfNotExists(
              'product_steps',
              'abschnitt_ohne_erfassung',
              'INTEGER',
            );
            await _addColumnIfNotExists(
              'production_tasks',
              'abschnitt',
              'INTEGER',
            );
            await _addColumnIfNotExists(
              'production_history',
              'abschnitte',
              'TEXT',
            );
            // Der bisherige Folgeschritt ist Abschnitt 2.
            await customStatement(
              'UPDATE production_tasks SET abschnitt = 2 '
              'WHERE folgeschritt = 1 AND abschnitt IS NULL',
            );
            // Seine Zeiten wandern in die Liste der Abschnitte.
            await customStatement(
              "UPDATE production_history SET abschnitte = json_array("
              "json_object('nr', 2, "
              "'tag', CASE WHEN folge_datum IS NULL THEN NULL ELSE "
              "date(folge_datum, 'unixepoch', 'localtime') END, "
              "'start', folge_startzeit, 'ende', folge_endzeit, "
              "'bis', folge_ende_vpk)) "
              'WHERE abschnitte IS NULL AND (folge_startzeit IS NOT NULL '
              'OR folge_endzeit IS NOT NULL OR folge_ende_vpk IS NOT NULL)',
            );
          }
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
          await _sichereEingepflegtRegel();
        },
      );

  /// Ein Artikel mit Prozessschritten gilt als eingepflegt.
  ///
  /// Bisher wurde das Kennzeichen nur gesetzt, wenn der Artikel eine
  /// Produktgruppe bekam. Ein Artikel, der schon seinen ganzen Prozess
  /// hatte, trug deshalb weiter das Schild „Noch nicht eingepflegt" — das
  /// ist nur für die leeren Hüllen aus dem Navision-Abgleich gedacht.
  ///
  /// Schritte entstehen an vielen Stellen: in der Artikelansicht, beim
  /// Excel-Import, beim Wiederherstellen eines Backups. Statt jede davon
  /// anzufassen, übernimmt das ein Trigger in der Datenbank. Er greift bei
  /// jedem Weg, auch bei künftigen, die heute noch niemand kennt.
  ///
  /// Läuft bei jedem Öffnen: `IF NOT EXISTS` macht den Trigger idempotent,
  /// und die einmalige Nachkorrektur trifft danach keine Zeile mehr. So
  /// gibt es auch nach einem Reset keine Lücke — die Regel steht, bevor
  /// der erste Schritt geschrieben wird.
  Future<void> _sichereEingepflegtRegel() async {
    await customStatement(
      'CREATE TRIGGER IF NOT EXISTS trg_schritt_macht_eingepflegt '
      'AFTER INSERT ON product_steps '
      'BEGIN '
      'UPDATE products SET ist_eingepflegt = 1 '
      'WHERE id = NEW.product_id AND ist_eingepflegt = 0; '
      'END',
    );
    // Bestand: Artikel, die schon Schritte haben.
    await customStatement(
      'UPDATE products SET ist_eingepflegt = 1 '
      'WHERE ist_eingepflegt = 0 AND id IN ('
      'SELECT DISTINCT product_id FROM product_steps '
      'WHERE deleted_at IS NULL)',
    );
  }

  /// Indizes für typische Query-Patterns anlegen.
  Future<void> _createIndexes() async {
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_products_artikelnummer '
      'ON products(artikelnummer)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_products_produktgruppe '
      'ON products(produktgruppe)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_product_steps_product_id '
      'ON product_steps(product_id, reihenfolge)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_production_tasks_datum_abteilung '
      'ON production_tasks(datum, abteilung)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_production_history_product '
      'ON production_history(product_id, datum)',
    );
    // v4-Indizes
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_machines_abteilung '
      'ON machines(abteilung)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_machines_name '
      'ON machines(name)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_step_params_step_id '
      'ON product_step_parameters(step_id, reihenfolge)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_step_params_name '
      'ON product_step_parameters(parameter_name)',
    );
  }

  /// Fügt eine Spalte nur hinzu, wenn sie noch nicht existiert.
  /// Verhindert Fehler bei wiederholter Migration.
  /// Kombiofen als einziger Name, Platten gehören der Leiste.
  ///
  /// Die Routine ist **wiederholbar**: Jeder Abschnitt prüft selbst, ob
  /// noch etwas zu tun ist, und jeder läuft in seinem eigenen try/catch.
  /// Der erste Anlauf ist unterwegs stehengeblieben — vermutlich am
  /// Löschen einer Maschine, auf die noch verwiesen wurde. Damals riss
  /// dieser eine Fehler alles Folgende mit.
  ///
  /// Bereinigt werden:
  ///
  /// **Drei Namen für eine Anlage.** Der Ofen hieß „Dampftunnel",
  /// „Heißluftofen" und „Kombiofen". Es ist dieselbe Maschine — sie kann
  /// Heißluft und Dampf. Ab jetzt heißt sie überall Kombiofen.
  ///
  /// **Plattentemperaturen als Steckbrief-Zeilen.** Die App verwaltet die
  /// Platten über die Leiste, die Parameter mit den Namen
  /// `Platte Oben N` / `Platte Unten N` liest und sie aus der normalen
  /// Parameterliste ausblendet. Falsch benannte Zeilen erschienen deshalb
  /// doppelt: einmal in der Leiste, einmal in der Liste.
  Future<void> _migrationKombiofenAufraeumen() async {
    /// Führt einen Abschnitt aus und lässt die übrigen weiterlaufen, wenn
    /// er scheitert. Ohne das blockiert ein einzelnes Hindernis alles.
    Future<void> abschnitt(String name, Future<void> Function() tun) async {
      try {
        await tun();
      } catch (e) {
        // ignore: avoid_print
        print('Migration „$name" übersprungen: $e');
      }
    }

    const ofenBedingung =
        "LOWER(name) LIKE '%kombiofen%' OR LOWER(name) LIKE '%dampftunnel%' "
        "OR LOWER(name) LIKE '%heißluft%' OR LOWER(name) LIKE '%heissluft%'";

    await abschnitt('Öfen zusammenführen', () async {
      final oefen = await customSelect(
        'SELECT id, name FROM machines WHERE $ofenBedingung',
      ).get();
      if (oefen.isEmpty) return;

      final bleibt = oefen.firstWhere(
        (r) => r.read<String>('name').toLowerCase().contains('kombiofen'),
        orElse: () => oefen.first,
      );
      final bleibtId = bleibt.read<String>('id');

      for (final r in oefen) {
        final id = r.read<String>('id');
        if (id == bleibtId) continue;
        await customStatement(
          "UPDATE product_steps SET maschine_id = ?, maschine = 'Kombiofen' "
          'WHERE maschine_id = ?',
          [bleibtId, id],
        );
        await customStatement(
          'UPDATE production_tasks SET maschine_id = ? WHERE maschine_id = ?',
          [bleibtId, id],
        );
        await customStatement(
          'DELETE FROM machine_parameter_defs WHERE maschine_id = ?',
          [id],
        );
        try {
          await customStatement('DELETE FROM machines WHERE id = ?', [id]);
        } catch (_) {
          // Verweist noch etwas darauf, bleibt die Zeile als gelöscht
          // markiert stehen — sichtbar ist sie dann nicht mehr.
          await customStatement(
            'UPDATE machines SET deleted_at = ? WHERE id = ?',
            [DateTime.now().millisecondsSinceEpoch ~/ 1000, id],
          );
        }
      }

      await customStatement(
        "UPDATE machines SET name = 'Kombiofen' WHERE id = ?",
        [bleibtId],
      );
      await customStatement(
        "UPDATE product_steps SET maschine = 'Kombiofen' WHERE maschine_id = ?",
        [bleibtId],
      );
    });

    await abschnitt('Abteilungen der Maschinen', () async {
      const abteilungen = <String, String>{
        'zerlegung': 'zerlegung',
        'wurstküche': 'wurstkueche',
        'wurstkueche': 'wurstkueche',
        'kutterabteilung': 'kutterabteilung',
        'bratstraße': 'bratstrasse',
        'bratstrasse': 'bratstrasse',
        'schneideabteilung': 'schneideabteilung',
        'verpackung': 'verpackung',
        'verpackungsabteilung': 'verpackung',
        'tef1': 'verpackung_tef1',
        'verpackung tef1': 'verpackung_tef1',
        'tef2': 'verpackung_tef2',
        'verpackung tef2': 'verpackung_tef2',
        'pökelraum': 'wurstkueche',
        'mobil': 'verpackung',
      };
      for (final e in abteilungen.entries) {
        await customStatement(
          'UPDATE machines SET abteilung = ? WHERE LOWER(abteilung) = ?',
          [e.value, e.key],
        );
      }
    });

    await abschnitt('Parameternamen', () async {
      const umbenennungen = <String, String>{
        'Zeit Eingang': 'Einlaufzeit',
        'Zeit Ausgang': 'Auslaufzeit',
        'Durchlaufzeit': 'Zeit',
      };
      const tabellen = ['machine_parameter_defs', 'product_step_parameters'];
      for (final u in umbenennungen.entries) {
        for (final tabelle in tabellen) {
          await customStatement(
            'UPDATE $tabelle SET parameter_name = ? WHERE parameter_name = ?',
            [u.value, u.key],
          );
        }
      }
    });

    await abschnitt('Plattenzeilen aus den Steckbriefen', () async {
      await customStatement(
        'DELETE FROM machine_parameter_defs '
        "WHERE parameter_name LIKE 'Platte %' "
        "OR parameter_name LIKE 'Plattentemperatur%'",
      );
    });

    await abschnitt('Plattenwerte auf die Leiste umbiegen', () async {
      for (var i = 1; i <= 12; i++) {
        await customStatement(
          'UPDATE product_step_parameters SET parameter_name = ?, '
          "parameter_gruppe = 'BRATSTRASSE' WHERE parameter_name = ?",
          ['Platte Oben $i', 'Plattentemperatur Oben $i (°C)'],
        );
        await customStatement(
          'UPDATE product_step_parameters SET parameter_name = ?, '
          "parameter_gruppe = 'BRATSTRASSE' WHERE parameter_name = ?",
          ['Platte Unten $i', 'Plattentemperatur Unten $i (°C)'],
        );
        await customStatement(
          'UPDATE product_step_parameters SET parameter_name = ?, '
          "parameter_gruppe = 'DAMPFTUNNEL' WHERE parameter_name = ?",
          ['Platte Unten $i', 'Plattentemperatur $i (°C)'],
        );
      }
    });
  }

  /// Verschiebt die Tef2-Verpackungsanlage aus der alten Bratstraßen-Abteilung.
  Future<void> _migrationMultivacTef2NachVerpackung() async {
    final maschinen = await customSelect(
      'SELECT id FROM machines WHERE name = ? AND deleted_at IS NULL',
      variables: [Variable.withString('Multivac Tef2')],
    ).get();
    if (maschinen.isEmpty) return;

    final maschineId = maschinen.first.read<String>('id');
    await customStatement(
      "UPDATE machines SET abteilung = 'verpackung_tef2' WHERE id = ?",
      [maschineId],
    );
    await customStatement(
      "UPDATE product_steps SET abteilung = 'verpackung_tef2' "
      'WHERE maschine_id = ?',
      [maschineId],
    );
    await customStatement(
      "UPDATE production_tasks SET abteilung = 'verpackung_tef2' "
      'WHERE maschine_id = ?',
      [maschineId],
    );
  }

  /// Hebt unveränderte Planungsspuren vom alten Standard 9 h auf 10 h.
  /// Individuell gepflegte Kapazitäten bleiben unangetastet.
  Future<void> _migrationStandardKapazitaetAuf10Stunden() async {
    await customStatement(
      'UPDATE machines SET kapazitaet_minuten_pro_tag = 600 '
      'WHERE ist_planungsressource = 1 AND kapazitaet_minuten_pro_tag = 540',
    );
  }

  /// Alte Anlagennamen auf den maßgeblichen Maschinenkatalog umstellen.
  ///
  /// Über die Jahre sind für dieselben Geräte mehrere Namen entstanden —
  /// „Mehrkopfwage" neben „Mehrkopfwaage", „Füllmaschine B 1" neben
  /// „Füllmaschine Bratstraße 1". Ein Katalog-Import legt die neuen Namen
  /// an, lässt die alten aber stehen, weil er Anlagen, die in der Datei
  /// fehlen, grundsätzlich nicht löscht. Beide Namen erschienen deshalb
  /// nebeneinander.
  ///
  /// Für jedes Paar gilt:
  ///   * gibt es beide, wandert alles vom alten auf den neuen Eintrag, der
  ///     alte wird als gelöscht markiert;
  ///   * gibt es nur den alten, wird er umbenannt.
  ///
  /// Umgehängt wird an allen Stellen, die auf eine Maschine verweisen:
  /// Prozessschritte, Produktionsaufträge, Steckbrief-Zeilen und die
  /// Nebenzeiten der Planungsspuren (deren Schlüssel die Maschinen-ID
  /// enthält). Wiederholbar: Ein zweiter Lauf findet nichts mehr.
  Future<void> _migrationAltnamenZusammenfuehren() async {
    const altZuNeu = <String, String>{
      // Maßgeblich ist die korrekte Schreibweise mit zwei „a".
      'Mehrkopfwage': 'Mehrkopfwaage',
      'Füllmaschine B 1': 'Füllmaschine Bratstraße 1',
      'Füllmaschine B 2': 'Füllmaschine Bratstraße 2',
      'Füllmaschine WK 1': 'Füllmaschine Wurstküche 1',
      'Füllmaschine WK 2': 'Füllmaschine Wurstküche 2',
      'Schockfroster': 'Froster Tef2',
      'Volleimaschine': 'Volleianlage',
      'Plattierer B': 'Plattierer 1',
      'Plattierer': 'Plattierer 2',
      'Multivac Anlage Neu': 'Multivac Verpackung',
      'Multivac Neu': 'Multivac Verpackung',
      'Verpackung Tef2': 'Multivac Tef2',
      'Fleischwolf': 'Wolf',
      'Scanveagt': 'Scan Veagt',
      'Weberslicer': 'Weber Slicer',
      'Abschneidervorrichtung': 'Abschneidevorrichtung 1',
      'Abfließer': 'Abfließer 1',
      'Clippanlage': 'Clipper',
      'Gekühlte Polter 1': 'Polter groß 1',
      'Gekühlte Polter 2': 'Polter groß 2',
      'Hebevorrichtung': 'Hebevorrichtung 2',
      'Rollenschneider': 'Rollenschneider 1',
      'Treif Würfelschneider': 'Treif Würfelschneider 1',
      'Kochkammer 1': 'Kochkammer 1-4',
      'Kochkammer 2': 'Kochkammer 1-4',
      'Kochkammer 3': 'Kochkammer 1-4',
      'Kochkammer 4': 'Kochkammer 1-4',
    };

    for (final paar in altZuNeu.entries) {
      await _maschineUmbenennenOderZusammenfuehren(paar.key, paar.value);
    }
  }

  /// Bringt eine Anlage vom Namen [alt] auf den Namen [neu].
  ///
  /// Gibt es beide Einträge, wandert alles vom alten auf den neuen und der
  /// alte wird als gelöscht markiert. Gibt es nur den alten, genügt
  /// Umbenennen. Gibt es nur den neuen, passiert nichts — deshalb ist ein
  /// zweiter Aufruf folgenlos.
  ///
  /// Eigene Methode, weil nicht nur die Altnamen-Migration sie braucht:
  /// Auch die Korrektur der Schreibweise „Mehrkopfwage" → „Mehrkopfwaage"
  /// muss an denselben fünf Stellen umhängen. Die Spalte `machines.name`
  /// trägt einen Unique-Index; ein blindes UPDATE würde scheitern, sobald
  /// beide Namen in der Datenbank stehen.
  Future<void> _maschineUmbenennenOderZusammenfuehren(
    String alt,
    String neu,
  ) async {
    Future<String?> idVon(String name) async {
      final r = await customSelect(
        'SELECT id FROM machines WHERE name = ? AND deleted_at IS NULL',
        variables: [Variable.withString(name)],
      ).getSingleOrNull();
      return r?.read<String>('id');
    }

    try {
      final altId = await idVon(alt);
      if (altId == null) return;
      final neuId = await idVon(neu);

      if (neuId == null) {
        // Nur der alte Name existiert → umbenennen genügt.
        await customStatement(
          'UPDATE machines SET name = ? WHERE id = ?',
          [neu, altId],
        );
        await customStatement(
          'UPDATE product_steps SET maschine = ? WHERE maschine_id = ?',
          [neu, altId],
        );
        return;
      }

      // Beide existieren → alles auf den neuen Eintrag umhängen.
      await customStatement(
        'UPDATE product_steps SET maschine_id = ?, maschine = ? '
        'WHERE maschine_id = ?',
        [neuId, neu, altId],
      );
      await customStatement(
        'UPDATE production_tasks SET maschine_id = ? WHERE maschine_id = ?',
        [neuId, altId],
      );
      await customStatement(
        "UPDATE zusatzzeiten SET spur_id = REPLACE(spur_id, ?, ?) "
        "WHERE spur_id LIKE '%|' || ?",
        ['|$altId', '|$neuId', altId],
      );
      await customStatement(
        'DELETE FROM machine_parameter_defs WHERE maschine_id = ?',
        [altId],
      );
      await customStatement(
        'UPDATE machines SET deleted_at = ? WHERE id = ?',
        [DateTime.now().millisecondsSinceEpoch ~/ 1000, altId],
      );
    } catch (e) {
      // ignore: avoid_print
      print('Zusammenführen „$alt" übersprungen: $e');
    }
  }

  /// Schreibfehler im Maschinenkatalog geradeziehen.
  ///
  /// Drei Namen waren seit dem ersten Katalog falsch geschrieben:
  /// „Mehrkopfwage" (die Anlage), „Gaszeizt" und „Verzögerung belüftung
  /// oben/unten" (beides Parameter der Multivac Tef2). Sie stehen so in
  /// `machines.name`, `machine_parameter_defs.parameter_name` und — bei
  /// jedem Artikel, an dem schon ein Wert gepflegt ist — in
  /// `product_step_parameters`. Ein reines Umbenennen im Katalog würde die
  /// gepflegten Werte abhängen: Die App sucht den Wert über den
  /// Parameternamen, ein „Gaszeit" fände die Zeile „Gaszeizt" nicht mehr.
  /// Deshalb diese Migration.
  ///
  /// Wiederholbar: Ein zweiter Lauf findet die alten Schreibweisen nicht
  /// mehr und ändert nichts.
  Future<void> _migrationSchreibfehler() async {
    // 1) Die Anlage selbst.
    await _maschineUmbenennenOderZusammenfuehren(
      'Mehrkopfwage',
      'Mehrkopfwaage',
    );

    // 2) Die Parametergruppe heißt wie die Anlage in Großbuchstaben.
    try {
      await customStatement(
        "UPDATE product_step_parameters SET parameter_gruppe = 'MEHRKOPFWAAGE' "
        "WHERE parameter_gruppe = 'MEHRKOPFWAGE'",
      );
    } catch (e) {
      // ignore: avoid_print
      print('Parametergruppe MEHRKOPFWAGE übersprungen: $e');
    }

    // 3) Die Parameternamen der Multivac Tef2.
    const namen = <String, String>{
      'Gaszeizt': 'Gaszeit',
      'Verzögerung belüftung unten': 'Verzögerung Belüftung unten',
      'Verzögerung belüftung oben': 'Verzögerung Belüftung oben',
    };
    for (final paar in namen.entries) {
      try {
        // `machine_parameter_defs` trägt einen Unique-Index auf
        // (maschine_id, parameter_name). Stünde die richtige Schreibweise
        // schon daneben, liefe das Umbenennen in diesen Index. Die Zeile
        // mit dem alten Namen ist die maßgebliche — an ihr hängen die
        // gepflegten Werte —, also weicht die andere.
        await customStatement(
          'DELETE FROM machine_parameter_defs WHERE parameter_name = ? '
          'AND maschine_id IN (SELECT maschine_id FROM machine_parameter_defs '
          'WHERE parameter_name = ?)',
          [paar.value, paar.key],
        );
        await customStatement(
          'UPDATE machine_parameter_defs SET parameter_name = ? '
          'WHERE parameter_name = ?',
          [paar.value, paar.key],
        );
        await customStatement(
          'UPDATE product_step_parameters SET parameter_name = ? '
          'WHERE parameter_name = ?',
          [paar.value, paar.key],
        );
      } catch (e) {
        // ignore: avoid_print
        print('Umbenennen „${paar.key}" übersprungen: $e');
      }
    }
  }

  Future<void> _addColumnIfNotExists(
    String table,
    String column,
    String type,
  ) async {
    final result = await customSelect(
      "SELECT COUNT(*) AS cnt FROM pragma_table_info('$table') WHERE name = '$column'",
    ).getSingle();
    if (result.read<int>('cnt') == 0) {
      await customStatement('ALTER TABLE $table ADD COLUMN $column $type');
    }
  }
}

QueryExecutor _openConnection() {
  return driftDatabase(name: 'produktion_planer');
}
