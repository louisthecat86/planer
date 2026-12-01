import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/providers/theme_mode_provider.dart';
import 'core/providers/ui_scale_provider.dart';
import 'core/providers/database_provider.dart';
import 'core/services/backup_service.dart';
import 'core/theme/app_theme.dart';
import 'core/ui/fehler_anzeige.dart';
import 'core/utils/vollbild.dart';
import 'features/articles/article_detail_screen.dart';
import 'features/articles/article_list_screen.dart';
import 'features/articles/artikel_luecken.dart';
import 'features/articles/produktgruppen.dart';
import 'features/assistent/assistent_screen.dart';
import 'features/auftragsbestand/aenderungen_screen.dart';
import 'features/auftragsbestand/auftragsbestand_screen.dart';
import 'features/navision/navision_import_screen.dart';
import 'features/erfassung/produktion_erfassung_screen.dart';
import 'features/board/week_board_screen.dart';
import 'features/data_management/data_management_screen.dart';
import 'features/entwicklung/entwicklung_auto_sperre.dart';
import 'features/entwicklung/entwicklung_bereiche.dart';
import 'features/entwicklung/entwicklung_screen.dart';
import 'features/entwicklung/projekte/gesamtprojekt_screen.dart';
import 'features/entwicklung/projekte/projekt_screen.dart';
import 'features/entwicklung/rezepturen/rezeptur_screen.dart';
import 'features/entwicklung/werkzeuge/rueckrechnung_screen.dart';
import 'features/history/week_snapshot_detail_screen.dart';
import 'features/intro/intro_screen.dart';
import 'features/handy_erfassung/handy_erfassung_screen.dart';
import 'features/prozessvorlagen/prozessvorlagen_screen.dart';
import 'features/settings/maschinen_katalog_screen.dart';
import 'features/settings/parameter_grenzen_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/shell/app_rahmen.dart';
import 'features/shell/home_screen.dart';
import 'features/planung/planungsvorschlag_screen.dart';
import 'features/statistik/artikel_statistik_screen.dart';
import 'features/statistik/statistik_daten.dart' show StatistikZeitraum;
import 'features/statistik/statistik_screen.dart';

/// GoRouter-Provider.
///
/// Der Router wird einmalig erzeugt und über die gesamte App-Lebensdauer
/// wiederverwendet. Erstellt man ihn in build(), geht bei jedem Rebuild
/// der Navigations-Zustand verloren.
///
/// Die App startet auf `/intro` (Intro-Animation). Nach der Animation
/// geht es zur Übersicht (`/home`). Alle Seiten danach stehen in einem
/// gemeinsamen Rahmen mit der Navigationsleiste ([AppRahmen]).
/// Stammdaten/Excel/Backup und die Kapazität sitzen unter `/settings`.
final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/intro',
    routes: [
      GoRoute(
        path: '/intro',
        name: 'intro',
        pageBuilder: (context, state) => const NoTransitionPage(
          child: IntroScreen(),
        ),
      ),
      // Alles außer dem Intro steht im Rahmen mit der Navigationsleiste.
      // Der Rahmen bekommt den aktuellen Pfad und hebt den passenden
      // Bereich hervor — auch für Unterseiten, die per push geöffnet sind.
      // Wie alle Seiten ohne Übergang — sonst zoomte der ganze Rahmen nach
      // dem Intro herein.
      ShellRoute(
        pageBuilder: (context, state, child) => NoTransitionPage(
          child: AppRahmen(ort: state.uri.path, child: child),
        ),
        routes: [
          GoRoute(
            path: '/home',
            name: 'home',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: HomeScreen(),
            ),
          ),
          // Artikel-Stammdaten (Abläufe, Zeiten, Mengen, Maschinen).
          // „?luecke=ohneAusbeute" öffnet die Liste gleich gefiltert — so
          // springt die Statistik zu den Artikeln, denen etwas fehlt.
          GoRoute(
            path: '/articles',
            name: 'articles',
            pageBuilder: (context, state) {
              final luecke = ArtikelLuecke.values
                  .asNameMap()[state.uri.queryParameters['luecke']];
              return NoTransitionPage(
                child: ArticleListScreen(
                  // Neuer Zustand, wenn sich der Filter ändert — sonst
                  // bliebe der alte stehen.
                  key: ValueKey(luecke),
                  luecke: luecke,
                ),
              );
            },
          ),
          GoRoute(
            path: '/article/:productId',
            name: 'articleDetail',
            pageBuilder: (context, state) {
              final productId = state.pathParameters['productId']!;
              return NoTransitionPage(
                child: ArticleDetailScreen(
                  productId: productId,
                  vonStatistik: state.uri.queryParameters['von'] == 'statistik',
                ),
              );
            },
          ),
          // Bedarfsliste: WAS muss produziert werden (Auslöser der Planung).
          // Ein Reiter im Planungsvorschlag — die alte Adresse führt dorthin,
          // damit Links (etwa die Hinweise der Übersicht) weiter passen.
          GoRoute(
            path: '/bedarf',
            name: 'bedarf',
            redirect: (context, state) => '/planungsvorschlag?reiter=bedarf',
          ),
          // Planungsvorschlag: rechnet aus dem offenen Bedarf mögliche Tage
          // und überträgt sie auf Wunsch ins Board. Bewusst eine eigene Seite
          // — hier wird gerechnet und verworfen, im Board geplant.
          GoRoute(
            path: '/planungsvorschlag',
            name: 'planungsvorschlag',
            pageBuilder: (context, state) => NoTransitionPage(
              child: PlanungsvorschlagScreen(
                reiter: state.uri.queryParameters['reiter'],
              ),
            ),
          ),
          // Navision-Artikel: die Artikelübersicht aus der Warenwirtschaft mit
          // dem Artikelstamm abgleichen — neue Artikel und Allergene. Bedarf
          // entsteht im Auftragsbestand.
          GoRoute(
            path: '/navision',
            name: 'navisionImport',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: NavisionImportScreen(),
            ),
          ),
          // Auftragsbestand aus Navision: Aufträge je Kunde mit Warenausgang,
          // gegen das Lager gerechnet.
          GoRoute(
            path: '/auftragsbestand',
            name: 'auftragsbestand',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: AuftragsbestandScreen(),
            ),
          ),
          // Änderungen seit dem vorigen Auftragsbestand — und welche Planung
          // deshalb nicht mehr passt.
          GoRoute(
            path: '/auftragsbestand/aenderungen',
            name: 'auftragsbestandAenderungen',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: AuftragsbestandAenderungenScreen(),
            ),
          ),
          // Produktionserfassung: geplante Woche als Liste, Ist-Daten erfassen.
          GoRoute(
            path: '/erfassung',
            name: 'erfassung',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: ProduktionErfassungScreen(),
            ),
          ),
          // Planung ansehen: das Board (Woche/Tag).
          GoRoute(
            path: '/board',
            name: 'board',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: WeekBoardScreen(),
            ),
          ),
          // Planen: dasselbe Board, öffnet direkt den Produkt-planen-Dialog.
          GoRoute(
            path: '/board/planen',
            name: 'boardPlanen',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: WeekBoardScreen(oeffnePlanenDirekt: true),
            ),
          ),
          // Das Wochenarchiv ist ein Reiter der Statistik; die alte Adresse
          // führt dorthin. Auswertung und Plan einer Woche bleiben eigene
          // Seiten darunter.
          GoRoute(
            path: '/history',
            name: 'wochenHistorie',
            redirect: (context, state) => '/statistik?reiter=archiv',
          ),
          GoRoute(
            path: '/history/:snapshotId',
            name: 'wochenHistorieDetail',
            pageBuilder: (context, state) => NoTransitionPage(
              child: WeekSnapshotDetailScreen(
                snapshotId: state.pathParameters['snapshotId']!,
              ),
            ),
          ),
          // Der eingefrorene Wochenplan einer archivierten Woche — wie im
          // Board, nur zum Ansehen.
          GoRoute(
            path: '/history/:snapshotId/plan',
            name: 'wochenHistoriePlan',
            pageBuilder: (context, state) => NoTransitionPage(
              child: ArchivWochenplanScreen(
                snapshotId: state.pathParameters['snapshotId']!,
              ),
            ),
          ),
          // Statistik: Auslastung, Zeit, Ausbeute und Produktmix.
          GoRoute(
            path: '/statistik',
            name: 'statistik',
            pageBuilder: (context, state) => NoTransitionPage(
              child: StatistikScreen(
                reiter: state.uri.queryParameters['reiter'],
                thema: state.uri.queryParameters['thema'],
              ),
            ),
          ),
          // Statistik eines Artikels — im Zeitraum, der in der Statistik
          // gewählt war („?zeitraum=quartal").
          GoRoute(
            path: '/statistik/artikel/:productId',
            name: 'statistikArtikel',
            pageBuilder: (context, state) => NoTransitionPage(
              child: ArtikelStatistikScreen(
                productId: state.pathParameters['productId']!,
                zeitraum: StatistikZeitraum.values
                        .asNameMap()[state.uri.queryParameters['zeitraum']] ??
                    StatistikZeitraum.quartal,
                vonStammdaten: state.uri.queryParameters['von'] == 'stammdaten',
              ),
            ),
          ),
          // Assistent: feste Fragen an die Daten des Planers, je mit einer
          // Rechnung und einer Antwort in Sätzen. Ändert nichts.
          GoRoute(
            path: '/assistent',
            name: 'assistent',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: AssistentScreen(),
            ),
          ),
          // Produktentwicklung: Übersicht, Projekte, Kunden, Rezepturen,
          // Zutaten, Werkzeuge und Statistik — je eine Seite, alle hinter
          // einem eigenen Passwort, das die Seite selbst abfragt.
          for (final bereich in EntwicklungsBereich.values)
            GoRoute(
              path: bereich.pfad,
              name: bereich.route,
              pageBuilder: (context, state) => NoTransitionPage(
                child: EntwicklungScreen(bereich: bereich),
              ),
            ),
          // Ein Projekt mit Verlauf, Dateien und Sensorik — nur bei offener
          // Entwicklung.
          GoRoute(
            path: '/entwicklung/projekt/:id',
            name: 'entwicklungProjekt',
            pageBuilder: (context, state) => NoTransitionPage(
              child: EntwicklungGeschuetzt(
                child: ProjektScreen(
                  projektId: state.pathParameters['id']!,
                ),
              ),
            ),
          ),
          // Ein Gesamtprojekt mit seinen Mustern — nur bei offener
          // Entwicklung.
          GoRoute(
            path: '/entwicklung/gesamtprojekt/:id',
            name: 'entwicklungGesamtprojekt',
            pageBuilder: (context, state) => NoTransitionPage(
              child: EntwicklungGeschuetzt(
                child: GesamtprojektScreen(
                  gesamtprojektId: state.pathParameters['id']!,
                ),
              ),
            ),
          ),
          // Eine Rezeptur mit ihren Ständen — nur bei offener Entwicklung.
          GoRoute(
            path: '/entwicklung/rezeptur/:id',
            name: 'entwicklungRezeptur',
            pageBuilder: (context, state) => NoTransitionPage(
              child: EntwicklungGeschuetzt(
                child: RezepturScreen(
                  rezepturId: state.pathParameters['id']!,
                ),
              ),
            ),
          ),
          // Rezeptur rückrechnen — nur bei offener Entwicklung.
          GoRoute(
            path: '/entwicklung/rueckrechnung',
            name: 'entwicklungRueckrechnung',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: EntwicklungGeschuetzt(child: RueckrechnungScreen()),
            ),
          ),
          // Einstellungen: Sammelpunkt für Stammdaten/Excel/Backup + Kapazität.
          // Maschinen-Katalog: Anlagen + Parameter-Steckbriefe pflegen.
          GoRoute(
            path: '/maschinen',
            name: 'maschinen',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: MaschinenKatalogScreen(),
            ),
          ),
          // Plausibilitätsgrenzen für Maschinen-/Prozessparameter.
          GoRoute(
            path: '/grenzen',
            name: 'grenzen',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: ParameterGrenzenScreen(),
            ),
          ),
          // Prozessvorlagen: feste Prozessketten zum Wählen am Artikel — von
          // den Einstellungen aus verlinkt.
          GoRoute(
            path: '/prozessvorlagen',
            name: 'prozessvorlagen',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: ProzessvorlagenScreen(),
            ),
          ),
          GoRoute(
            path: '/settings',
            name: 'settings',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: SettingsScreen(),
            ),
          ),
          // Handy-Erfassung: Datei für die Android-App erstellen und ihr
          // Ergebnis einlesen — von den Einstellungen aus verlinkt.
          GoRoute(
            path: '/handy',
            name: 'handy',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: HandyErfassungScreen(),
            ),
          ),
          // Daten-Screen (Excel-Import/-Export, Backup, Restore) — von den
          // Einstellungen aus verlinkt.
          GoRoute(
            path: '/data',
            name: 'data',
            pageBuilder: (context, state) => const NoTransitionPage(
              child: DataManagementScreen(),
            ),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Root-Widget der App.
class ProduktionPlanerApp extends ConsumerStatefulWidget {
  const ProduktionPlanerApp({super.key});

  @override
  ConsumerState<ProduktionPlanerApp> createState() =>
      _ProduktionPlanerAppState();
}

class _ProduktionPlanerAppState extends ConsumerState<ProduktionPlanerApp> {
  AppLifecycleListener? _lifecycle;
  bool _exitBackupGestartet = false;

  @override
  void initState() {
    super.initState();
    // Beim Schließen der App (Fenster-X, Alt+F4, App beenden) wird
    // automatisch ein Backup erstellt — so ist der letzte Stand immer
    // gesichert, ohne dass man daran denken muss.
    _lifecycle = AppLifecycleListener(
      onExitRequested: _backupBeimBeenden,
    );
  }

  Future<AppExitResponse> _backupBeimBeenden() async {
    if (_exitBackupGestartet) return AppExitResponse.exit;
    _exitBackupGestartet = true;
    final db = ref.read(databaseProvider);
    try {
      // Nur, wenn seit dem letzten Auto-Backup etwas geändert wurde —
      // sonst schließt die App ohne Wartezeit.
      if (await BackupService.hatAenderungenSeitLetztemBackup(db)) {
        await BackupService.createAutoBackup(db)
            .timeout(const Duration(seconds: 10));
      }
      await BackupService.cleanupOldAutoBackups()
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      // Das Beenden darf nie blockieren — im Zweifel ohne frisches
      // Backup schließen (die Debounce-Backups existieren weiterhin).
    }
    // Verbindung auf dem drift-Isolate sauber schließen — sonst kann der
    // Prozess-Exit mitten in einer offenen SQLite-Verbindung erwischen
    // (führte auf Windows zum Absturzdialog beim Beenden).
    try {
      await db.close().timeout(const Duration(seconds: 5));
    } catch (_) {
      // Auch hier: das Beenden darf nicht hängen bleiben.
    }
    // Nicht den regulären Engine-Shutdown laufen lassen (crasht auf manchen
    // Windows-Rechnern, siehe Vollbild.beenden) — stattdessen selbst hart
    // beenden. Der Rückgabewert wird dadurch faktisch nicht mehr erreicht.
    await Vollbild.beenden();
    return AppExitResponse.exit;
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    // Anzeigemodus kommt jetzt aus den Einstellungen (dauerhaft gespeichert).
    final themeMode = ref.watch(themeModeProvider);
    // Hält die Namen der Produktgruppen (die Fließdiagramme) im ganzen
    // Programm aktuell — auch für Druck und Statistik.
    ref.watch(produktgruppenProvider);
    return MaterialApp.router(
      title: 'Produktions Planer',
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      routerConfig: router,
      // Damit Meldungen auch ohne BuildContext erscheinen können.
      scaffoldMessengerKey: appMessengerKey,
      debugShowCheckedModeBanner: false,
      // App-weite Skalierung: in den Einstellungen frei wählbar (25 %…200 %).
      //
      // Ziel: größer darstellen, aber der Inhalt bricht UM statt rechts aus
      // dem Bild zu laufen. Zwei Schritte, die zusammengehören:
      //  1. Wir zwingen den Inhalt in eine um den Faktor SCHMALERE Fläche
      //     (SizedBox width = Bildschirm / scale). Dadurch bekommt jeder
      //     LayoutBuilder darin weniger Breite gemeldet und bricht seine
      //     Kacheln/Reihen korrekt um — das ist der entscheidende Punkt.
      //  2. Diese schmalere Fläche skalieren wir per Transform wieder auf
      //     die volle Bildschirmbreite hoch. Ergebnis: alles größer, aber
      //     nichts ragt über den Rand.
      // Die MediaQuery-Größe wird passend mitgesetzt, damit auch Widgets,
      // die sich auf MediaQuery.size stützen, dieselbe kleinere Fläche sehen.
      builder: (context, child) {
        // Die Produktentwicklung sperrt sich nach 15 Minuten ohne Eingabe;
        // offene Fenster über ihr gehen dabei zu.
        final safe = EntwicklungAutoSperre(
          fensterSchliessen: () => _entwicklungsFensterSchliessen(router),
          child: child ?? const SizedBox.shrink(),
        );
        final scale = ref.watch(uiScaleProvider);
        if (scale == 1.0) return safe;
        final mq = MediaQuery.of(context);
        final logischeGroesse = mq.size / scale;
        return MediaQuery(
          data: mq.copyWith(size: logischeGroesse),
          child: FittedBox(
            fit: BoxFit.fill,
            child: SizedBox(
              width: logischeGroesse.width,
              height: logischeGroesse.height,
              child: safe,
            ),
          ),
        );
      },
    );
  }
}

/// Schließt Dialoge und Menüs, wenn gerade eine Seite der
/// Produktentwicklung zu sehen ist — vor dem automatischen Sperren.
void _entwicklungsFensterSchliessen(GoRouter router) {
  final ort = router.routerDelegate.currentConfiguration.uri.path;
  if (!ort.startsWith('/entwicklung')) return;
  router.routerDelegate.navigatorKey.currentState
      ?.popUntil((route) => route is! PopupRoute);
}
