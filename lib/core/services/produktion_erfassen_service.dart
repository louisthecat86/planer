import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../database/database.dart';

/// `quelle` einer Kurz-Erfassung: nur Start und „Aufgelegt fertig" eines
/// eingemessenen Artikels, ohne Rohware. Sie zählt für die Dauer (Plan
/// gegen Ist) und ob die Werte noch stimmen — nie für Ausbeute oder
/// Leistung der Planung.
const String kQuelleNurZeiten = 'zeiten';

/// Was sich aus einer erfassten Produktion ableitet.
class ProduktionsKennzahlen {
  const ProduktionsKennzahlen({
    this.produktionszeitMinuten,
    this.verlustAnteil,
    this.kgProStundeRoh,
    this.kgProStundeGegart,
  });

  /// Ende − Start in Minuten; über Mitternacht korrekt.
  final double? produktionszeitMinuten;

  /// 1 − Fertig / Roh.
  final double? verlustAnteil;

  /// Rohware je Stunde Produktionszeit.
  final double? kgProStundeRoh;

  /// Fertigware je Stunde Produktionszeit.
  final double? kgProStundeGegart;
}

/// Erfasst eine Produktion als Zeile in der artikelweiten
/// [ProductionHistory] — derselbe Topf, der auch aus der Excel importiert
/// und wieder dorthin exportiert wird. Es gibt damit nur EINE
/// Historien-Quelle und nur EINE Rechnung dafür: Das Formular im Artikel
/// und die Produktionserfassung nutzen beide diesen Service.
///
/// Aus den Eingaben (Datum, Rohmenge, Fertigmenge, Start-/Endzeit) werden
/// die abgeleiteten Kennzahlen berechnet — mit denselben Formeln wie im
/// Excel-Block „HISTORISCHE DATEN":
///   Verlust      = 1 − Fertig / Roh
///   Produktionszeit (min) = Ende − Start
///   kg/h roh     = Roh    / (Produktionszeit in Stunden)
///   kg/h gegart  = Fertig / (Produktionszeit in Stunden)
/// Die Fleischeinwaage — wie viel von der Rohware Fleisch war — wird nur
/// festgehalten; in keine Kennzahl geht sie ein.
/// Der Folgeschritt einer Produktion mit Zwischenabschluss: wann er lief
/// und seine Zeiten. Leere Zeiten zählen als nicht erfasst.
class FolgeErfassung {
  const FolgeErfassung({
    this.datum,
    this.startzeit,
    this.endzeit,
    this.endeVpk,
  });

  /// Tag des Folgeschritts.
  final DateTime? datum;

  /// Start Auflegen als "HH:MM".
  final String? startzeit;

  /// Ende Auflegen als "HH:MM".
  final String? endzeit;

  /// Ende VPK als "HH:MM".
  final String? endeVpk;

  static String? _leer(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  /// Die Felder für `production_history`.
  ProductionHistoryCompanion get felder {
    final d = datum;
    return ProductionHistoryCompanion(
      folgeDatum: Value(d == null ? null : DateTime(d.year, d.month, d.day)),
      folgeStartzeit: Value(_leer(startzeit)),
      folgeEndzeit: Value(_leer(endzeit)),
      folgeEndeVpk: Value(_leer(endeVpk)),
    );
  }
}

class ProduktionErfassenService {
  const ProduktionErfassenService._();

  /// Wandelt "HH:MM" in Minuten seit Mitternacht. Gibt null bei ungültigem
  /// Format zurück.
  static int? zeitZuMinuten(String? hhmm) {
    if (hhmm == null) return null;
    final teile = hhmm.trim().split(':');
    if (teile.length != 2) return null;
    final h = int.tryParse(teile[0]);
    final m = int.tryParse(teile[1]);
    if (h == null || m == null) return null;
    if (h < 0 || h > 23 || m < 0 || m > 59) return null;
    return h * 60 + m;
  }

  /// Produktionsdauer in Minuten aus Start/Ende. Über-Mitternacht wird
  /// berücksichtigt (Ende < Start ⇒ +24 h).
  static double? produktionszeitMinuten(String? start, String? ende) {
    final s = zeitZuMinuten(start);
    final e = zeitZuMinuten(ende);
    if (s == null || e == null) return null;
    var diff = e - s;
    if (diff < 0) diff += 24 * 60;
    return diff.toDouble();
  }

  /// Länger als so viele Minuten ist ein Nachlauf nicht plausibel — eher
  /// ein Tippfehler in einer der beiden Uhrzeiten: 6 Stunden.
  static const double nachlaufHoechstens = 360;

  /// Nachlauf: Minuten von „Ende Auflegen" bis „Ende VPK" (über
  /// Mitternacht gerechnet) — null ohne beide Uhrzeiten oder über
  /// [nachlaufHoechstens].
  static double? nachlaufMinuten(String? endeAuflegen, String? endeVpk) {
    final m = produktionszeitMinuten(endeAuflegen, endeVpk);
    if (m == null || m < 0 || m > nachlaufHoechstens) return null;
    return m;
  }

  /// Die abgeleiteten Kennzahlen einer Produktion. Fehlt etwas, bleibt die
  /// betroffene Kennzahl leer.
  static ProduktionsKennzahlen kennzahlen({
    required double? kgRohware,
    double? kgFertigware,
    String? startzeit,
    String? endzeit,
  }) {
    final dauerMin = produktionszeitMinuten(startzeit, endzeit);
    final dauerStd = (dauerMin != null && dauerMin > 0) ? dauerMin / 60 : null;
    final roh = (kgRohware != null && kgRohware > 0) ? kgRohware : null;
    return ProduktionsKennzahlen(
      produktionszeitMinuten: dauerMin,
      verlustAnteil:
          (roh != null && kgFertigware != null) ? 1 - kgFertigware / roh : null,
      kgProStundeRoh: (roh != null && dauerStd != null) ? roh / dauerStd : null,
      kgProStundeGegart: (kgFertigware != null && dauerStd != null)
          ? kgFertigware / dauerStd
          : null,
    );
  }

  /// Speichert eine Produktion: neu mit `quelle = 'app'`, oder — mit
  /// [vorhandeneId] — als Änderung einer bestehenden Zeile. Alle
  /// abgeleiteten Werte werden hier berechnet, damit App und Excel
  /// denselben Stand haben. [kgFleischeinwaage]: wie viel von der Rohware
  /// Fleisch war — 0 oder weniger gilt als nicht erfasst.
  static Future<void> speichere({
    required AppDatabase db,
    required String productId,
    required DateTime datum,
    required double kgRohware,
    double? kgFleischeinwaage,
    double? kgFertigware,
    String? startzeit,
    String? endzeit,
    String? endeVpk,
    String? notizen,
    String? vorhandeneId,
    FolgeErfassung? folge,
  }) async {
    // Ohne [folge] bleibt der Folgeschritt einer bestehenden Zeile, wie
    // er ist.
    final f = folge?.felder;
    String? leerZuNull(String? s) {
      final t = s?.trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    final start = leerZuNull(startzeit);
    final ende = leerZuNull(endzeit);
    final vpk = leerZuNull(endeVpk);
    final k = kennzahlen(
      kgRohware: kgRohware,
      kgFertigware: kgFertigware,
      startzeit: start,
      endzeit: ende,
    );
    final tag = DateTime(datum.year, datum.month, datum.day);
    final fleisch = (kgFleischeinwaage != null && kgFleischeinwaage > 0)
        ? kgFleischeinwaage
        : null;

    if (vorhandeneId != null) {
      await (db.update(db.productionHistory)
            ..where((h) => h.id.equals(vorhandeneId)))
          .write(
        ProductionHistoryCompanion(
          datum: Value(tag),
          kgRohware: Value(kgRohware),
          kgFleischeinwaage: Value(fleisch),
          kgFertigware: Value(kgFertigware),
          verlustAnteil: Value(k.verlustAnteil),
          startzeit: Value(start),
          endzeit: Value(ende),
          endeVpk: Value(vpk),
          produktionszeitMinuten: Value(k.produktionszeitMinuten),
          kgProStundeRoh: Value(k.kgProStundeRoh),
          kgProStundeGegart: Value(k.kgProStundeGegart),
          notizen: Value(leerZuNull(notizen)),
          folgeDatum: f?.folgeDatum ?? const Value.absent(),
          folgeStartzeit: f?.folgeStartzeit ?? const Value.absent(),
          folgeEndzeit: f?.folgeEndzeit ?? const Value.absent(),
          folgeEndeVpk: f?.folgeEndeVpk ?? const Value.absent(),
          updatedAt: Value(DateTime.now()),
        ),
      );
      return;
    }

    await db.into(db.productionHistory).insert(
          ProductionHistoryCompanion.insert(
            id: const Uuid().v4(),
            productId: productId,
            datum: tag,
            kgRohware: Value(kgRohware),
            kgFleischeinwaage: Value(fleisch),
            kgFertigware: Value(kgFertigware),
            verlustAnteil: Value(k.verlustAnteil),
            startzeit: Value(start),
            endzeit: Value(ende),
            endeVpk: Value(vpk),
            produktionszeitMinuten: Value(k.produktionszeitMinuten),
            kgProStundeRoh: Value(k.kgProStundeRoh),
            kgProStundeGegart: Value(k.kgProStundeGegart),
            notizen: Value(leerZuNull(notizen)),
            quelle: const Value('app'),
            folgeDatum: f?.folgeDatum ?? const Value.absent(),
            folgeStartzeit: f?.folgeStartzeit ?? const Value.absent(),
            folgeEndzeit: f?.folgeEndzeit ?? const Value.absent(),
            folgeEndeVpk: f?.folgeEndeVpk ?? const Value.absent(),
          ),
        );
  }

  /// Speichert eine Kurz-Erfassung: nur [startzeit] und [endzeit] (Ende
  /// des Auflegens), ohne Mengen — mit `quelle = kQuelleNurZeiten`. Die
  /// Produktion gilt damit als erfasst.
  static Future<void> speichereZeiten({
    required AppDatabase db,
    required String productId,
    required DateTime datum,
    required String startzeit,
    required String endzeit,
    String? endeVpk,
    String? notizen,
  }) async {
    final vpk = endeVpk?.trim();
    final notiz = notizen?.trim();
    await db.into(db.productionHistory).insert(
          ProductionHistoryCompanion.insert(
            id: const Uuid().v4(),
            productId: productId,
            datum: DateTime(datum.year, datum.month, datum.day),
            startzeit: Value(startzeit.trim()),
            endzeit: Value(endzeit.trim()),
            endeVpk: Value(vpk == null || vpk.isEmpty ? null : vpk),
            produktionszeitMinuten: Value(
              produktionszeitMinuten(startzeit, endzeit),
            ),
            notizen: Value(
              [
                'Kurz-Erfassung (nur Zeiten)',
                if (notiz != null && notiz.isNotEmpty) notiz,
              ].join(' · '),
            ),
            quelle: const Value(kQuelleNurZeiten),
          ),
        );
  }

  /// Trägt den Folgeschritt zu der schon erfassten Produktion [historieId]
  /// ein — seine Zeiten ([folge], null: wie sie sind) und die Fertigware
  /// ([kgFertigware], null: wie sie ist). Rohware und Zeiten der Linie
  /// bleiben; Verlust und kg/h werden neu gerechnet. Geht auch bei einer
  /// Kurz-Erfassung, die keine Rohware trägt. [notiz] (etwa „erfasst von
  /// AB") kommt mit „Folgeschritt:" an die Notiz.
  static Future<void> folgeschrittEintragen({
    required AppDatabase db,
    required String historieId,
    double? kgFertigware,
    FolgeErfassung? folge,
    String? notiz,
  }) async {
    final h = await (db.select(db.productionHistory)
          ..where((z) => z.id.equals(historieId)))
        .getSingleOrNull();
    if (h == null) {
      throw StateError('Die Erfassung $historieId gibt es nicht mehr.');
    }
    final fertig = (kgFertigware != null && kgFertigware > 0)
        ? kgFertigware
        : h.kgFertigware;
    final k = kennzahlen(
      kgRohware: h.kgRohware,
      kgFertigware: fertig,
      startzeit: h.startzeit,
      endzeit: h.endzeit,
    );
    final n = notiz?.trim();
    final notizen = [
      if (h.notizen case final alt? when alt.trim().isNotEmpty) alt.trim(),
      if (n != null && n.isNotEmpty) 'Folgeschritt: $n',
    ].join(' · ');
    final f = folge?.felder;
    await (db.update(db.productionHistory)
          ..where((z) => z.id.equals(historieId)))
        .write(
      ProductionHistoryCompanion(
        kgFertigware: Value(fertig),
        verlustAnteil: Value(k.verlustAnteil),
        kgProStundeGegart: Value(k.kgProStundeGegart),
        notizen: Value(notizen.isEmpty ? null : notizen),
        folgeDatum: f?.folgeDatum ?? const Value.absent(),
        folgeStartzeit: f?.folgeStartzeit ?? const Value.absent(),
        folgeEndzeit: f?.folgeEndzeit ?? const Value.absent(),
        folgeEndeVpk: f?.folgeEndeVpk ?? const Value.absent(),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Trägt die Fertigware zu der schon erfassten Produktion [historieId]
  /// nach — für Artikel, deren Fertigware erst später feststeht. Alles
  /// andere bleibt; Verlust und Kennzahlen werden neu gerechnet. [notiz]
  /// (etwa „erfasst von AB") kommt mit „Fertigware:" an die Notiz.
  static Future<void> fertigwareNachtragen({
    required AppDatabase db,
    required String historieId,
    required double kgFertigware,
    String? notiz,
    FolgeErfassung? folge,
  }) async {
    final h = await (db.select(db.productionHistory)
          ..where((z) => z.id.equals(historieId)))
        .getSingleOrNull();
    final roh = h?.kgRohware;
    if (h == null || roh == null || roh <= 0) {
      throw StateError('Die Erfassung $historieId gibt es nicht mehr.');
    }
    final n = notiz?.trim();
    await speichere(
      db: db,
      productId: h.productId,
      datum: h.datum,
      kgRohware: roh,
      kgFleischeinwaage: h.kgFleischeinwaage,
      kgFertigware: kgFertigware,
      startzeit: h.startzeit,
      endzeit: h.endzeit,
      endeVpk: h.endeVpk,
      notizen: [
        if (h.notizen case final alt? when alt.trim().isNotEmpty) alt.trim(),
        if (n != null && n.isNotEmpty) 'Fertigware: $n',
      ].join(' · '),
      vorhandeneId: h.id,
      folge: folge,
    );
  }
}
