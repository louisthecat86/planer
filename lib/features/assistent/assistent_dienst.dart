import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/database_provider.dart';
import '../../core/utils/datum.dart';
import '../auftragsbestand/auftragsbestand_screen.dart'
    show auftragsbestandProvider;
import '../auftragsbestand/lieferfaehigkeit.dart';
import '../bedarf/bedarf_screen.dart' show heuteProvider;
import '../board/board_providers.dart';
import '../planung/planungsvorschlag_service.dart';
import 'assistent_antworten.dart';
import 'assistent_fragen.dart';

// ═══════════════════════════════════════════════════════════════════════
// Assistent: die Daten zu einer Frage laden und die Antwort rechnen.
//
// Nur lesen. Der Planungsvorschlag ist eine Rechnung, kein Plan — er
// schreibt nichts, solange niemand einen Tag übernimmt.
// ═══════════════════════════════════════════════════════════════════════

/// Die Antwort auf [AssistentAnfrage]. Ohne Tag gilt der nächste
/// Arbeitstag, ohne Zeitraum [kAssistentStandardTage].
final assistentAntwortProvider = FutureProvider.autoDispose
    .family<AssistentAntwort, AssistentAnfrage>((ref, a) async {
  final heute = ref.watch(heuteProvider);
  final tag = tagOhneZeit(a.tag ?? naechsterArbeitstag(heute));
  final tage = a.tage ?? kAssistentStandardTage;
  return switch (a.frage) {
    AssistentFrage.ungedeckt => antwortUngedeckt(
        await ref.watch(auftragsbestandProvider.future),
        heute: heute,
        tage: tage,
      ),
    AssistentFrage.lieferfaehigkeit => antwortLieferfaehigkeit(
        werteLieferfaehigkeitAus(
          await ref.watch(auftragsbestandProvider.future),
          heute: heute,
          tage: tage,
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
  };
});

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
