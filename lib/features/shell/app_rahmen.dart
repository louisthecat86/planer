import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/database/database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/services/backup_service.dart';
import '../../core/theme/app_stil.dart';
import '../../core/utils/vollbild.dart';
import '../entwicklung/entwicklung_bereiche.dart';
import 'schnellsuche.dart';

// ═══════════════════════════════════════════════════════════════════════════
// Rahmen der App: Navigationsleiste links, die Seite rechts
// ═══════════════════════════════════════════════════════════════════════════
//
// Wie der Navigationsbereich in Navision: immer sichtbar, die aktive Seite
// hervorgehoben, jeder Bereich einen Klick entfernt. Vorher führte jeder
// Wechsel über die Startseite — zurück, Kasten aufklappen, Ziel wählen.
//
// In der Produktentwicklung zeigt die Leiste deren eigene Bereiche;
// „Zum Planer" unten führt zurück.
//
// Unten in der Leiste sitzen die Fensterknöpfe. Die App läuft im
// Vollbild, ohne Titelleiste — bisher gab es Minimieren und Beenden nur auf
// der Startseite.

/// Schlüssel für „Leiste eingeklappt" in der `app_settings`-Tabelle.
const String kNavigationEingeklapptKey = 'navigation_eingeklappt';

/// Ob die Navigationsleiste nur Symbole zeigt. Wird gespeichert und gilt
/// beim nächsten Start wieder.
class NavigationsleisteNotifier extends StateNotifier<bool> {
  /// Ohne [_db] (in Tests) wird nichts gespeichert.
  NavigationsleisteNotifier(this._db) : super(false) {
    _laden();
  }

  final AppDatabase? _db;

  Future<void> _laden() async {
    final db = _db;
    if (db == null) return;
    final row = await (db.select(db.appSettings)
          ..where((t) => t.key.equals(kNavigationEingeklapptKey))
          ..limit(1))
        .getSingleOrNull();
    if (mounted && row?.value == 'ja') state = true;
  }

  Future<void> umschalten() async {
    state = !state;
    final db = _db;
    if (db == null) return;
    // In einem Schritt anlegen oder überschreiben — zwei schnelle Klicks
    // stoßen so nicht auf denselben Schlüssel.
    await db.into(db.appSettings).insertOnConflictUpdate(
          AppSettingsCompanion.insert(
            key: kNavigationEingeklapptKey,
            value: state ? 'ja' : 'nein',
            updatedAt: Value(DateTime.now()),
          ),
        );
  }
}

final navigationEingeklapptProvider =
    StateNotifierProvider<NavigationsleisteNotifier, bool>(
  (ref) => NavigationsleisteNotifier(ref.watch(databaseProvider)),
);

/// Ein Ziel der Navigation.
class _Ziel {
  const _Ziel(this.name, this.titel, this.icon, this.pfade) : bereich = null;

  /// Ein Bereich der Produktentwicklung.
  _Ziel.entwicklung(EntwicklungsBereich b)
      : name = b.route,
        titel = b.label,
        icon = b.icon,
        pfade = const <String>[],
        bereich = b;

  /// Name der Route (go_router).
  final String name;
  final String titel;
  final IconData icon;

  /// Pfadanfänge, unter denen der Eintrag hervorgehoben ist — auch für
  /// Unterseiten wie die Stammdaten eines Artikels.
  final List<String> pfade;

  /// Der Bereich der Produktentwicklung — er weiß selbst, welche Seiten
  /// zu ihm gehören.
  final EntwicklungsBereich? bereich;

  bool passt(String ort) =>
      bereich?.passt(ort) ??
      pfade.any((p) => ort == p || ort.startsWith('$p/'));
}

/// Die Bereiche, nach Arbeitsschritten gruppiert. `null` als Titel: ohne
/// Überschrift (die Übersicht ganz oben).
const List<(String?, List<_Ziel>)> _gruppen = [
  (
    null,
    [
      _Ziel('home', 'Übersicht', Icons.space_dashboard_outlined, ['/home']),
    ],
  ),
  (
    'Planen',
    [
      // In der Reihenfolge der Arbeit: Bericht einlesen, Vorschlag rechnen
      // (mit Wochenliste und Bedarfsliste als Reiter), im Board planen.
      _Ziel(
        'auftragsbestand',
        'Auftragsbestand',
        Icons.local_shipping_outlined,
        ['/auftragsbestand'],
      ),
      _Ziel(
        'planungsvorschlag',
        'Planungsvorschlag',
        Icons.auto_awesome_outlined,
        ['/planungsvorschlag', '/bedarf'],
      ),
      _Ziel('board', 'Planungsboard', Icons.view_week_outlined, ['/board']),
    ],
  ),
  (
    'Auswerten',
    [
      _Ziel(
        'erfassung',
        'Produktionserfassung',
        Icons.fact_check_outlined,
        // Die Handy-Erfassung ist ein Teil davon: Paket fürs Handy, Ergebnis
        // zurück.
        ['/erfassung', '/handy'],
      ),
      _Ziel(
        'statistik',
        'Statistik',
        Icons.insights_outlined,
        // Das Wochenarchiv ist ein Reiter der Statistik.
        ['/statistik', '/history'],
      ),
    ],
  ),
  (
    'Stammdaten',
    [
      _Ziel(
        'articles',
        'Artikel',
        Icons.inventory_2_outlined,
        ['/articles', '/article'],
      ),
    ],
  ),
  (
    'Entwickeln',
    [
      // Hinter einem eigenen Passwort — die Seite fragt es selbst ab.
      _Ziel(
        'entwicklung',
        'Produktentwicklung',
        Icons.science_outlined,
        ['/entwicklung'],
      ),
    ],
  ),
  (
    'Fragen',
    [
      // Feste Fragen an die Daten — keine KI. Am Ende, damit die
      // Tastenkürzel der übrigen Bereiche bleiben.
      _Ziel(
        'assistent',
        'Assistent',
        Icons.support_agent_outlined,
        ['/assistent'],
      ),
    ],
  ),
];

/// In der Produktentwicklung zeigt die Leiste deren Bereiche — wie die des
/// Planers nach Arbeitsschritten gruppiert. Zurück geht es unten über
/// [_zumPlaner].
final List<(String?, List<_Ziel>)> _entwicklungsGruppen = [
  (null, [_Ziel.entwicklung(EntwicklungsBereich.uebersicht)]),
  (
    'Entwickeln',
    [
      for (final b in const [
        EntwicklungsBereich.projekte,
        EntwicklungsBereich.kunden,
        EntwicklungsBereich.rezepturen,
        EntwicklungsBereich.zutaten,
        EntwicklungsBereich.werkzeuge,
      ])
        _Ziel.entwicklung(b),
    ],
  ),
  ('Auswerten', [_Ziel.entwicklung(EntwicklungsBereich.statistik)]),
];

/// Aus der Produktentwicklung zurück zur Übersicht des Planers.
const _Ziel _zumPlaner = _Ziel(
  'home',
  'Zum Planer',
  Icons.arrow_back,
  <String>[],
);

/// Einstellungen stehen unten, getrennt von der Arbeit.
const _Ziel _einstellungen = _Ziel(
  'settings',
  'Einstellungen',
  Icons.settings_outlined,
  // Der Navision-Abgleich ist ein Import wie die anderen — er liegt unter
  // „Import / Export" und hatte vorher zusätzlich einen eigenen Eintrag.
  // Maschinen-Katalog und Grenzwerte stehen unter „Produktion einrichten".
  [
    '/settings',
    '/data',
    '/navision',
    '/prozessvorlagen',
    '/maschinen',
    '/grenzen',
  ],
);

/// Die Ziffern für Strg+1 … Strg+9.
const List<LogicalKeyboardKey> _ziffern = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

/// Die Bereiche der Leiste als Ziele der Schnellsuche, in ihrer
/// Reihenfolge — die ersten neun mit Strg+1 … Strg+9. In der
/// Produktentwicklung deren Bereiche, sonst die des Planers.
List<SchnellZiel> schnellZiele({required bool entwicklung}) {
  final ziele = [
    for (final (_, gruppe) in entwicklung ? _entwicklungsGruppen : _gruppen)
      ...gruppe,
    if (entwicklung) _zumPlaner,
    _einstellungen,
  ];
  return [
    for (final (i, z) in ziele.indexed)
      SchnellZiel(
        titel: z.titel,
        icon: z.icon,
        route: z.name,
        kuerzel: i < _ziffern.length ? 'Strg+${i + 1}' : null,
      ),
  ];
}

/// Der Rahmen um jede Seite der App.
class AppRahmen extends ConsumerWidget {
  const AppRahmen({super.key, required this.ort, required this.child});

  /// Aktueller Pfad, etwa „/board" — bestimmt den hervorgehobenen Eintrag.
  final String ort;

  /// Die Seite.
  final Widget child;

  /// Unter dieser Breite zeigt die Leiste nur Symbole, damit der Seite
  /// genug Platz bleibt.
  static const double _schmalUnter = 1000;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gewaehlt = ref.watch(navigationEingeklapptProvider);
    return LayoutBuilder(
      builder: (context, c) {
        final schmal = c.maxWidth < _schmalUnter;
        final ziele = schnellZiele(entwicklung: istEntwicklungsOrt(ort));
        // Tastenkürzel, solange eine Seite vorn ist — nicht in Dialogen:
        // Strg+K sucht, Strg+1 … Strg+9 springen zu den Bereichen.
        return CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
                schnellsucheOeffnen(context, ziele),
            for (final (i, z) in ziele.take(_ziffern.length).indexed)
              SingleActivator(_ziffern[i], control: true): () =>
                  GoRouter.maybeOf(context)?.goNamed(z.route!),
          },
          child: Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Navigationsleiste(
                  ort: ort,
                  eingeklappt: gewaehlt || schmal,
                  umschaltbar: !schmal,
                  onSuchen: () => schnellsucheOeffnen(context, ziele),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Navigationsleiste extends StatelessWidget {
  const _Navigationsleiste({
    required this.ort,
    required this.eingeklappt,
    required this.umschaltbar,
    required this.onSuchen,
  });

  final String ort;
  final bool eingeklappt;

  /// Öffnet die Schnellsuche.
  final VoidCallback onSuchen;

  /// false, wenn das Fenster zu schmal für die offene Leiste ist.
  final bool umschaltbar;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = AppFarben.von(context);
    // In der Produktentwicklung ihre Bereiche — sonst die des Planers.
    final entwicklung = istEntwicklungsOrt(ort);
    final gruppen = entwicklung ? _entwicklungsGruppen : _gruppen;

    return Container(
      width: eingeklappt ? AppMasse.leisteSchmal : AppMasse.leisteBreit,
      decoration: BoxDecoration(
        color: f.leiste,
        border: Border(right: BorderSide(color: theme.colorScheme.outline)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Kopf(eingeklappt: eingeklappt, entwicklung: entwicklung),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                _SuchEintrag(eingeklappt: eingeklappt, onTap: onSuchen),
                for (final (titel, ziele) in gruppen) ...[
                  if (titel != null)
                    _Gruppentitel(titel: titel, eingeklappt: eingeklappt),
                  for (final z in ziele)
                    _Eintrag(
                      ziel: z,
                      aktiv: z.passt(ort),
                      eingeklappt: eingeklappt,
                    ),
                ],
              ],
            ),
          ),
          Divider(height: 1, color: theme.colorScheme.outline),
          const SizedBox(height: 4),
          if (entwicklung)
            _Eintrag(
              ziel: _zumPlaner,
              aktiv: false,
              eingeklappt: eingeklappt,
            ),
          _Eintrag(
            ziel: _einstellungen,
            aktiv: _einstellungen.passt(ort),
            eingeklappt: eingeklappt,
          ),
          const SizedBox(height: 4),
          _Fensterknoepfe(
            eingeklappt: eingeklappt,
            umschaltbar: umschaltbar,
          ),
        ],
      ),
    );
  }
}

/// Name der App oben in der Leiste — so hoch wie die Kopfzeile der Seiten,
/// damit beide Linien durchlaufen. In der Produktentwicklung steht dort
/// ihr Name.
class _Kopf extends StatelessWidget {
  const _Kopf({required this.eingeklappt, required this.entwicklung});

  final bool eingeklappt;
  final bool entwicklung;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final name = entwicklung ? 'Produktentwicklung' : 'Produktions Planer';
    final marke = Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: theme.colorScheme.primary,
        borderRadius: AppMasse.ecken,
      ),
      child: Text(
        entwicklung ? 'PE' : 'PP',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: theme.colorScheme.onPrimary,
          letterSpacing: 0.5,
        ),
      ),
    );

    return Container(
      height: kToolbarHeight,
      padding: EdgeInsets.symmetric(horizontal: eingeklappt ? 0 : 14),
      alignment: eingeklappt ? Alignment.center : Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: theme.colorScheme.outline),
        ),
      ),
      child: eingeklappt
          ? Tooltip(message: name, child: marke)
          : Row(
              children: [
                marke,
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _Gruppentitel extends StatelessWidget {
  const _Gruppentitel({required this.titel, required this.eingeklappt});

  final String titel;
  final bool eingeklappt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Eingeklappt trennt eine Linie die Gruppen — für Text ist kein Platz.
    if (eingeklappt) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Divider(height: 1, color: theme.colorScheme.outline),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 4),
      child: Text(
        titel.toUpperCase(),
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

/// Ein Eintrag: Symbol und Name. Der aktive hat links einen Balken in der
/// Akzentfarbe und einen hellblauen Grund — wie die Auswahl in Navision.
class _Eintrag extends StatelessWidget {
  const _Eintrag({
    required this.ziel,
    required this.aktiv,
    required this.eingeklappt,
  });

  final _Ziel ziel;
  final bool aktiv;
  final bool eingeklappt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final farben = theme.colorScheme;
    final symbol = Icon(
      ziel.icon,
      size: 19,
      color: aktiv ? farben.primary : farben.onSurfaceVariant,
    );

    final kachel = Material(
      color: aktiv ? farben.primaryContainer : Colors.transparent,
      borderRadius: AppMasse.ecken,
      child: InkWell(
        onTap: () => context.goNamed(ziel.name),
        borderRadius: AppMasse.ecken,
        child: SizedBox(
          height: 36,
          child: eingeklappt
              ? Center(child: symbol)
              : Row(
                  children: [
                    const SizedBox(width: 10),
                    symbol,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        ziel.titel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: aktiv ? FontWeight.w600 : FontWeight.w400,
                          color: aktiv
                              ? farben.onPrimaryContainer
                              : farben.onSurface,
                        ),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );

    final zeile = Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Row(
        children: [
          // Balken am Rand der Leiste für den aktiven Eintrag.
          Container(
            width: 3,
            height: 36,
            color: aktiv ? farben.primary : Colors.transparent,
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                left: eingeklappt ? 4 : 6,
                right: eingeklappt ? 7 : 9,
              ),
              child: kachel,
            ),
          ),
        ],
      ),
    );

    // Eingeklappt steht der Name im Tooltip.
    return eingeklappt
        ? Tooltip(
            message: ziel.titel,
            waitDuration: const Duration(milliseconds: 300),
            child: zeile,
          )
        : zeile;
  }
}

/// „Suchen" ganz oben in der Leiste — öffnet die Schnellsuche und zeigt
/// ihr Tastenkürzel.
class _SuchEintrag extends StatelessWidget {
  const _SuchEintrag({required this.eingeklappt, required this.onTap});

  final bool eingeklappt;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final farben = theme.colorScheme;
    final symbol = Icon(Icons.search, size: 19, color: farben.onSurfaceVariant);
    final grau = TextStyle(fontSize: 12, color: farben.onSurfaceVariant);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        eingeklappt ? 7 : 9,
        1,
        eingeklappt ? 7 : 9,
        5,
      ),
      child: Tooltip(
        message: 'Bereich oder Artikel suchen (Strg+K)',
        waitDuration: const Duration(milliseconds: 300),
        child: Material(
          color: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: AppMasse.ecken,
            side: BorderSide(color: farben.outline),
          ),
          child: InkWell(
            key: const ValueKey('leiste-suchen'),
            onTap: onTap,
            borderRadius: AppMasse.ecken,
            child: SizedBox(
              height: 34,
              child: eingeklappt
                  ? Center(child: symbol)
                  : Row(
                      children: [
                        const SizedBox(width: 10),
                        symbol,
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Suchen',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              color: farben.onSurfaceVariant,
                            ),
                          ),
                        ),
                        Text('Strg+K', style: grau),
                        const SizedBox(width: 10),
                      ],
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fensterknöpfe und Einklappen — unten in der Leiste, auf jeder Seite.
class _Fensterknoepfe extends ConsumerWidget {
  const _Fensterknoepfe({
    required this.eingeklappt,
    required this.umschaltbar,
  });

  final bool eingeklappt;
  final bool umschaltbar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final grau = theme.colorScheme.onSurfaceVariant;

    Widget knopf({
      required IconData icon,
      required String tooltip,
      required VoidCallback onPressed,
    }) =>
        IconButton(
          onPressed: onPressed,
          tooltip: tooltip,
          icon: Icon(icon, size: 19, color: grau),
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
        );

    final einklappen = umschaltbar
        ? knopf(
            icon: eingeklappt
                ? Icons.keyboard_double_arrow_right
                : Icons.keyboard_double_arrow_left,
            tooltip: eingeklappt ? 'Leiste ausklappen' : 'Leiste einklappen',
            onPressed: () =>
                ref.read(navigationEingeklapptProvider.notifier).umschalten(),
          )
        : null;
    final fenster = [
      knopf(
        icon: Icons.minimize,
        tooltip: 'Minimieren',
        onPressed: Vollbild.minimieren,
      ),
      ValueListenableBuilder<bool>(
        valueListenable: Vollbild.aktiv,
        builder: (context, vollbild, _) => knopf(
          icon: vollbild ? Icons.fullscreen_exit : Icons.fullscreen,
          tooltip: vollbild ? 'Vollbild beenden (F11)' : 'Vollbild (F11)',
          onPressed: Vollbild.umschalten,
        ),
      ),
      knopf(
        icon: Icons.power_settings_new,
        tooltip: 'App beenden',
        onPressed: () => beendenFragen(context, ref),
      ),
    ];

    if (eingeklappt) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ...fenster,
            if (einklappen != null) einklappen,
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 6),
      child: Row(
        children: [
          if (einklappen != null) einklappen,
          const Spacer(),
          ...fenster,
        ],
      ),
    );
  }
}

/// Nachfrage vor dem Beenden — ein versehentlicher Klick soll nicht die
/// App schließen. Beim Beenden wird gesichert, was seit dem letzten
/// Backup geändert wurde.
Future<void> beendenFragen(BuildContext context, WidgetRef ref) async {
  // Vor dem Warten holen: Die Datenbank gehört dem Container, nicht dieser
  // Leiste.
  final db = ref.read(databaseProvider);
  final ja = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('App beenden?'),
      content: const Text(
        'Beim Beenden wird automatisch gesichert, was sich seit dem '
        'letzten Backup geändert hat.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Abbrechen'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Beenden'),
        ),
      ],
    ),
  );
  if (ja != true) return;
  // Backup hier — vor dem Exit — schreiben, statt über den Lebenszyklus
  // des Fensters: So läuft nur ein einziger, klar begrenzter Ausstiegsweg
  // (siehe Vollbild.beenden).
  try {
    // Nur, wenn seit dem letzten Auto-Backup etwas geändert wurde — sonst
    // schließt die App ohne Wartezeit.
    if (await BackupService.hatAenderungenSeitLetztemBackup(db)) {
      await BackupService.createAutoBackup(db)
          .timeout(const Duration(seconds: 10));
    }
    await BackupService.cleanupOldAutoBackups()
        .timeout(const Duration(seconds: 5));
  } catch (_) {
    // Das Beenden darf nie blockieren — im Zweifel ohne frisches Backup.
  }
  // Die native SQLite-Verbindung läuft auf einem eigenen Isolate
  // (drift_flutter). Ohne sauberes Schließen kann das Beenden mitten in
  // einer offenen Verbindung erwischen — das hat auf Windows zum Absturz
  // beim Beenden geführt.
  try {
    await db.close().timeout(const Duration(seconds: 5));
  } catch (_) {
    // Auch hier: das Beenden darf nicht hängen bleiben.
  }
  await Vollbild.beenden();
}
