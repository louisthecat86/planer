import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Die Plattenerkennung lebt in core/, weil auch Generator und Importer sie
// brauchen. Hier weitergereicht, damit alle bisherigen Nutzer dieser Datei
// unverändert weiterlaufen.
export '../../core/constants/parameter_namen.dart'
    show istDampftunnelMaschine, istPlattenMaschine, istVerstecktesPlattenParam;
import '../../core/database/database.dart';
import '../../core/providers/database_provider.dart';
import '../../core/ui/bausteine.dart';
import '../../core/utils/format.dart';
import '../../core/utils/zeit.dart';
import '../erfassung/einmessung.dart';

// Provider, Konstanten und gemeinsame Helfer der Artikel-Detailansicht.
//
// Bewusst eine ECHTE Datei, kein `part`: Diese Symbole werden auch
// außerhalb des Screens gebraucht — `article_print_service.dart` und
// `data_management_screen.dart` greifen darauf zu. Ein `part` würde nur
// so tun, als wäre hier eine Grenze; ein eigener Import ist die ehrliche
// Variante. Deshalb sind neun vormals dateiprivate Helfer hier öffentlich
// geworden.

// ---------------------------------------------------------------------------
// Plattentemperatur-Schema: Konstanten + Helfer
// ---------------------------------------------------------------------------

/// dbValue der Abteilung Bratstraße (Schema nur dort anbieten).
const String kAbteilungBratstrasseDb = 'bratstrasse';

bool istBratstrasseMaschine(String maschineName) =>
    maschineName.toLowerCase().contains('bratstra');

// ---------------------------------------------------------------------------
// Provider
// ---------------------------------------------------------------------------

/// Lädt ein Produkt per ID.
final productProvider =
    FutureProvider.family<Product?, String>((ref, productId) async {
  final db = ref.watch(databaseProvider);
  return (db.select(db.products)
        ..where((p) => p.id.equals(productId))
        ..where((p) => p.deletedAt.isNull()))
      .getSingleOrNull();
});

/// Lädt alle Schritte eines Produkts, sortiert nach Reihenfolge.
final productStepsProvider =
    FutureProvider.family<List<ProductStep>, String>((ref, productId) async {
  final db = ref.watch(databaseProvider);
  return (db.select(db.productSteps)
        ..where((s) => s.productId.equals(productId))
        ..where((s) => s.deletedAt.isNull())
        ..orderBy([(s) => OrderingTerm.asc(s.reihenfolge)]))
      .get();
});

/// Lädt alle Parameter eines Schritts, sortiert nach Reihenfolge.
final stepParametersProvider =
    FutureProvider.family<List<ProductStepParameter>, String>(
        (ref, stepId) async {
  final db = ref.watch(databaseProvider);
  return (db.select(db.productStepParameters)
        ..where((p) => p.stepId.equals(stepId))
        ..where((p) => p.deletedAt.isNull())
        ..orderBy([(p) => OrderingTerm.asc(p.reihenfolge)]))
      .get();
});

/// Lädt eine Maschine per ID.
final machineProvider =
    FutureProvider.family<Machine?, String>((ref, machineId) async {
  final db = ref.watch(databaseProvider);
  return (db.select(db.machines)
        ..where((m) => m.id.equals(machineId))
        ..where((m) => m.deletedAt.isNull()))
      .getSingleOrNull();
});

/// Lädt alle angelegten Maschinen (Produktionsmittel-Katalog), nach Name
/// sortiert. Basis für die Produktionsmittel-Sidebar.
final alleMaschinenProvider = FutureProvider<List<Machine>>((ref) async {
  final db = ref.watch(databaseProvider);
  return (db.select(db.machines)
        ..where((m) => m.deletedAt.isNull())
        ..orderBy([(m) => OrderingTerm.asc(m.name)]))
      .get();
});

/// Lädt die historischen Produktionen eines Artikels (neueste zuerst).
/// Steckbrief-Parameter der Maschine eines Schritts (aus dem
/// Maschinen-Katalog). Bestimmt, welche Eingabefelder am Schritt erscheinen.
final steckbriefDefsProvider =
    FutureProvider.family<List<MachineParameterDef>, String>(
        (ref, maschineId) async {
  final db = ref.watch(databaseProvider);
  return (db.select(db.machineParameterDefs)
        ..where((d) => d.maschineId.equals(maschineId))
        ..where((d) => d.deletedAt.isNull())
        ..orderBy([
          (d) => OrderingTerm.asc(d.sortierung),
          (d) => OrderingTerm.asc(d.parameterName),
        ]))
      .get();
});

/// Grenz-Definition für einen Parameter suchen: zuerst maschinenspezifisch
/// (kontext = Anlagen-Name), dann gruppenweit (kontext = Parametergruppe).
Future<ParameterGrenzenData?> _grenzeFuer(
  AppDatabase db, {
  String? maschinenName,
  required String gruppe,
  required String parameterName,
}) async {
  Future<ParameterGrenzenData?> such(String kontext) async {
    final rows = await (db.select(db.parameterGrenzen)
          ..where((g) => g.kontext.equals(kontext))
          ..where((g) => g.parameterName.equals(parameterName))
          ..where((g) => g.deletedAt.isNull())
          ..limit(1))
        .get();
    return rows.isEmpty ? null : rows.first;
  }

  if (maschinenName != null && maschinenName.trim().isNotEmpty) {
    final m = await such(maschinenName.trim());
    if (m != null) return m;
  }
  return such(gruppe);
}

/// Prüfergebnis der Grenzen-Prüfung.
enum _GrenzenStatus { ok, warnung, blockiert }

({_GrenzenStatus status, String? meldung}) _pruefeWert(
  ParameterGrenzenData? grenze,
  String wert,
) {
  if (grenze == null) return (status: _GrenzenStatus.ok, meldung: null);
  final zahl = double.tryParse(wert.replaceAll(',', '.'));
  // Nicht-numerische Werte werden nicht geprüft.
  if (zahl == null) return (status: _GrenzenStatus.ok, meldung: null);

  String z(double v) =>
      v == v.roundToDouble() ? v.round().toString() : v.toString();

  if (grenze.hartMin != null && zahl < grenze.hartMin!) {
    return (
      status: _GrenzenStatus.blockiert,
      meldung: 'Unter der technischen Untergrenze (${z(grenze.hartMin!)}).',
    );
  }
  if (grenze.hartMax != null && zahl > grenze.hartMax!) {
    return (
      status: _GrenzenStatus.blockiert,
      meldung: 'Über der technischen Obergrenze (${z(grenze.hartMax!)}).',
    );
  }
  if (grenze.weichMin != null && zahl < grenze.weichMin!) {
    return (
      status: _GrenzenStatus.warnung,
      meldung: 'Ungewöhnlich niedrig — üblich ist ab ${z(grenze.weichMin!)}.',
    );
  }
  if (grenze.weichMax != null && zahl > grenze.weichMax!) {
    return (
      status: _GrenzenStatus.warnung,
      meldung: 'Ungewöhnlich hoch — üblich ist bis ${z(grenze.weichMax!)}.',
    );
  }
  return (status: _GrenzenStatus.ok, meldung: null);
}

/// Wert-Dialog mit Grenzen-Prüfung: harte Verstöße blockieren das
/// Speichern, weiche zeigen eine Warnung (Speichern trotzdem möglich).
Future<String?> wertDialogMitPruefung(
  BuildContext context, {
  required AppDatabase db,
  required String titel,
  required String initial,
  required String gruppe,
  required String parameterName,
  String? maschinenName,
  String? einheit,
}) async {
  final grenze = await _grenzeFuer(
    db,
    maschinenName: maschinenName,
    gruppe: gruppe,
    parameterName: parameterName,
  );
  if (!context.mounted) return null;

  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      String? fehlerText;
      String? warnText;
      return StatefulBuilder(
        builder: (ctx, setState) {
          void pruefen(String v) {
            final r = _pruefeWert(grenze, v.trim());
            setState(() {
              fehlerText =
                  r.status == _GrenzenStatus.blockiert ? r.meldung : null;
              warnText = r.status == _GrenzenStatus.warnung ? r.meldung : null;
            });
          }

          void speichern() {
            final v = ctrl.text.trim();
            final r = _pruefeWert(grenze, v);
            if (r.status == _GrenzenStatus.blockiert) {
              setState(() => fehlerText = r.meldung);
              return;
            }
            Navigator.of(ctx).pop(v);
          }

          return AlertDialog(
            title: Text(titel),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: 'Wert',
                    suffixText: einheit,
                    errorText: fehlerText,
                  ),
                  onChanged: pruefen,
                  onSubmitted: (_) => speichern(),
                ),
                if (warnText != null) ...[
                  const SizedBox(height: 8),
                  // Dieselbe Hinweisfläche wie überall in der App — vorher
                  // ein oranger Text, der auf Weiß kaum zu lesen war.
                  HinweisBox(warnText!, art: StatusArt.warnung),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Abbrechen'),
              ),
              FilledButton(
                onPressed: speichern,
                child: const Text('Speichern'),
              ),
            ],
          );
        },
      );
    },
  ).whenComplete(ctrl.dispose);
}

/// Wo der Artikel beim Einmessen steht — aus seiner Historie, wie in der
/// Produktionserfassung.
final einmessStandProvider =
    FutureProvider.family<EinmessStand, String>((ref, productId) async {
  final db = ref.watch(databaseProvider);
  final historie = await ref.watch(productionHistoryProvider(productId).future);
  final neuAb = await einmessenNeuAbLaden(db);
  return einmessStandAusHistorie(historie, neuAb: neuAb[productId]);
});

final productionHistoryProvider =
    FutureProvider.family<List<ProductionHistoryData>, String>(
        (ref, productId) async {
  final db = ref.watch(databaseProvider);
  return (db.select(db.productionHistory)
        ..where((h) => h.productId.equals(productId))
        ..where((h) => h.deletedAt.isNull())
        // Dieselbe Reihenfolge wie in der Planung — so zeigen die
        // Kennzahlen genau die Produktionen, mit denen sie rechnet.
        ..orderBy([
          (h) => OrderingTerm.desc(h.datum),
          (h) => OrderingTerm.desc(h.createdAt),
        ]))
      .get();
});

// ---------------------------------------------------------------------------
// Anzeige-Helfer
// ---------------------------------------------------------------------------

String _pad(int n) => n.toString().padLeft(2, '0');

String fmtDatum(DateTime d) => '${_pad(d.day)}.${_pad(d.month)}.${d.year}';

/// „1.250", „12,5" — ganze Kilo ohne Nachkommastelle; „—" ohne Wert.
String fmtKg(double? v) {
  if (v == null) return '—';
  return Format.zahl(v, nachkomma: v == v.roundToDouble() ? 0 : 1);
}

/// „89,7 %" — [anteil] als Bruchteil.
String fmtProzent(double anteil) => Format.prozent(anteil);

String fmtDauer(double? minuten) => Zeit.lang(minuten);
