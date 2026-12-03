import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/database_provider.dart';
import '../../core/utils/datum.dart';
import '../auftragsbestand/auftragsbestand_screen.dart'
    show auftragsbestandProvider;
import '../auftragsbestand/lieferfaehigkeit.dart';
import '../bedarf/bedarf_screen.dart' show heuteProvider;
import '../board/board_providers.dart';
import '../planung/planungsvorschlag_service.dart';
import '../statistik/statistik_daten.dart';
import '../statistik/statistik_ueberblick_daten.dart' show wertePlanIstAus;
import 'assistent_antworten.dart';
import 'assistent_fragen.dart';
import 'assistent_historie.dart';
import 'assistent_pflege.dart';

// ═══════════════════════════════════════════════════════════════════════
// Assistent: die Daten zu einer Frage laden und die Antwort rechnen.
//
// Nur lesen. Der Planungsvorschlag ist eine Rechnung, kein Plan — er
// schreibt nichts, solange niemand einen Tag übernimmt.
// ═══════════════════════════════════════════════════════════════════════

/// Nach vorn rechnet der Auftragsbestand höchstens so weit.
const int _vornHoechstens = 60;

/// Die Antwort auf [AssistentAnfrage]. Ohne Tag gilt der nächste
/// Arbeitstag, ohne Zeitraum der der Frage
/// ([AssistentFrage.standardTage]).
final assistentAntwortProvider = FutureProvider.autoDispose
    .family<AssistentAntwort, AssistentAnfrage>((ref, a) async {
  final heute = ref.watch(heuteProvider);
  final tag = tagOhneZeit(a.tag ?? naechsterArbeitstag(heute));
  final tage = a.tage ?? a.frage.standardTage;
  final vorn = tage.clamp(1, _vornHoechstens);
  return switch (a.frage) {
    AssistentFrage.ungedeckt => antwortUngedeckt(
        await ref.watch(auftragsbestandProvider.future),
        heute: heute,
        tage: vorn,
      ),
    AssistentFrage.lieferfaehigkeit => antwortLieferfaehigkeit(
        werteLieferfaehigkeitAus(
          await ref.watch(auftragsbestandProvider.future),
          heute: heute,
          tage: vorn,
        ),
      ),
    AssistentFrage.planungPruefen => antwortPlanungPruefen(
        await ref.watch(auftragsbestandProvider.future),
      ),
    AssistentFrage.tagNochFrei => await _tagNochFrei(ref, tag),
    AssistentFrage.tagPlanen => antwortTagPlanen(
        await ref.watch(dayBoardProvider(tag).future),
        await ref.watch(artikelRegelnProvider.future),
      ),
    AssistentFrage.tagAuslastung => antwortTagAuslastung(
        await ref.watch(dayBoardProvider(tag).future),
        await ref.watch(artikelRegelnProvider.future),
      ),
    AssistentFrage.regelmaessig => antwortRegelmaessig(
        await _rhythmus(ref, heute, tage),
        tage: tage,
      ),
    AssistentFrage.vorrat => await _vorrat(ref, heute, tage),
    AssistentFrage.planIst => await _planIst(ref, heute, tage),
    AssistentFrage.artikelLuecken => await _artikelLuecken(ref, heute, tage),
    AssistentFrage.nichtErfasst => await _nichtErfasst(ref, heute, tage),
    AssistentFrage.bedarfeUeberfaellig => antwortBedarfeUeberfaellig(
        await PlanungsvorschlagService(ref.watch(databaseProvider))
            .ladeOffeneBedarfe(),
        heute: heute,
      ),
  };
});

/// Die Statistik, die [tage] zurück abdeckt — zwölf Monate, darüber
/// alles.
Future<StatistikDaten> _historie(Ref<Object?> ref, int tage) =>
    ref.watch(
      statistikProvider(
        tage <= 364 ? StatistikZeitraum.zwoelfMonate : StatistikZeitraum.alles,
      ).future,
    );

/// Der Rhythmus je Artikel in den letzten [tage] Tagen vor [heute].
Future<List<ArtikelRhythmus>> _rhythmus(
  Ref<Object?> ref,
  DateTime heute,
  int tage,
) async {
  final daten = await _historie(ref, tage);
  final bis = tagOhneZeit(heute);
  // Auch abgehakte Produktionen eingemessener Artikel: Sie liefen, nur
  // gewogen wurde nichts.
  return rhythmusAus(
    daten.mengen,
    daten.artikel,
    von: tagPlus(bis, -tage),
    bisExkl: bis,
  );
}

/// C2: Rhythmus, Lager aus dem Auftragsbestand, Haltbarkeit und was schon
/// eingeplant ist.
Future<AssistentAntwort> _vorrat(
  Ref<Object?> ref,
  DateTime heute,
  int tage,
) async {
  final rhythmus = await _rhythmus(ref, heute, tage);
  final bestand = await ref.watch(auftragsbestandProvider.future);
  final db = ref.watch(databaseProvider);
  final produkte = await (db.select(db.products)
        ..where((p) => p.deletedAt.isNull()))
      .get();
  final kuenftig = await (db.select(db.productionTasks)
        ..where((t) => t.deletedAt.isNull())
        ..where((t) => t.status.isNotIn(const ['storniert']))
        ..where((t) => t.parentTaskId.isNull())
        ..where((t) => t.datum.isBiggerOrEqualValue(tagOhneZeit(heute))))
      .get();
  final naechste = <String, DateTime>{};
  for (final t in kuenftig) {
    final d = tagOhneZeit(t.datum);
    final bisher = naechste[t.productId];
    if (bisher == null || d.isBefore(bisher)) naechste[t.productId] = d;
  }
  return antwortVorrat(
    rhythmus,
    heute: heute,
    tage: tage,
    lagerKg: {
      for (final z in bestand.zeilen) z.artikel.artikelnummer: z.deckung.lagerKg,
    },
    berichtTag: bestand.berichtTag,
    haltbarkeitTage: {for (final p in produkte) p.id: p.haltbarkeitTage},
    naechsteProduktion: naechste,
  );
}

/// C4: Plan gegen Ist der Statistik, nur die letzten [tage] Tage.
Future<AssistentAntwort> _planIst(
  Ref<Object?> ref,
  DateTime heute,
  int tage,
) async {
  final daten = await _historie(ref, tage);
  final von = tagPlus(tagOhneZeit(heute), -tage);
  final auswertung = wertePlanIstAus(
    daten.karten,
    [
      for (final p in daten.produktionen)
        if (!p.datum.isBefore(von)) p,
    ],
    daten.artikel,
    daten.spanne,
  );
  return antwortPlanIst(auswertung, tage: tage);
}

/// B1: der Planungsvorschlag für genau [tag] — dazu, wie viele Artikel
/// des Auftragsbestands noch nicht übergeben sind.
Future<AssistentAntwort> _tagNochFrei(Ref<Object?> ref, DateTime tag) async {
  if (tag.weekday == DateTime.sunday) return antwortKeinArbeitstag(tag);
  final db = ref.watch(databaseProvider);
  final vorschlag = await PlanungsvorschlagService(db).berechne(
    VorschlagEinstellungen(
      startTag: tag,
      maxArbeitstage: 1,
      planeSamstag: tag.weekday == DateTime.saturday,
    ),
  );
  final bestand = await ref.watch(auftragsbestandProvider.future);
  final nichtUebergeben = bestand.zeilen
      .where((z) => z.deckung.tage.any((t) => t.einplanbar))
      .length;
  return antwortTagNochFrei(
    vorschlag,
    tag,
    nichtUebergeben: nichtUebergeben,
  );
}

/// D1: aktiv ist, wer in den letzten [tage] Tagen eine Karte oder eine
/// erfasste Produktion hat.
Future<AssistentAntwort> _artikelLuecken(
  Ref<Object?> ref,
  DateTime heute,
  int tage,
) async {
  final daten = await _historie(ref, tage);
  final bis = tagOhneZeit(heute);
  final von = tagPlus(bis, -tage);
  bool imZeitraum(DateTime d) => !d.isBefore(von) && d.isBefore(bis);
  return antwortArtikelLuecken(
    daten.artikel,
    {
      for (final p in daten.produktionen)
        if (imZeitraum(p.datum)) p.productId,
      for (final k in daten.karten)
        if (imZeitraum(k.datum)) k.productId,
    },
    tage: tage,
  );
}

/// D2: die Karten der Statistik, ohne Erfassung.
Future<AssistentAntwort> _nichtErfasst(
  Ref<Object?> ref,
  DateTime heute,
  int tage,
) async {
  final daten = await _historie(ref, tage);
  return antwortNichtErfasst(
    daten.karten,
    daten.artikel,
    heute: heute,
    tage: tage,
  );
}
