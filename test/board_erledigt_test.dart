// `show Value` statt eines vollen drift-Imports: drift bringt eine eigene
// Klasse `Column` mit, die sich sonst mit der von Flutter beißen kann.
import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/database/database.dart';
import 'package:produktion_planer/core/providers/database_provider.dart';
import 'package:produktion_planer/core/services/erledigt_service.dart';
import 'package:produktion_planer/features/board/board_providers.dart';

import 'helpers/test_db.dart';

/// Tests für „erledigt" an den Karten des Wochenboards — so, wie das Board
/// sie lädt: Die Teile EINER Produktion in derselben Abteilung am selben
/// Tag sind eine Karte; zwei Produktionen desselben Artikels zwei. Alle
/// Daten sind erfunden.
void main() {
  late AppDatabase db;
  late ProviderContainer container;

  final freitag = DateTime(2026, 10, 2);
  final montag = DateTime(2026, 10, 5);

  setUp(() async {
    db = testDatenbank();
    container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    await seedArtikel(db, id: 'p1', nummer: '6001');
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<void> auftrag(
    String id, {
    required DateTime tag,
    String abteilung = 'zerlegung',
    String? vorgaenger,
    String status = 'geplant',
  }) =>
      db.into(db.productionTasks).insert(
            ProductionTasksCompanion.insert(
              id: id,
              productId: 'p1',
              mengeKg: 100,
              datum: tag,
              abteilung: abteilung,
              geplanteDauerMinuten: 60,
              geplanteMitarbeiter: 2,
              status: Value(status),
              parentTaskId: Value(vorgaenger),
            ),
          );

  var erfassungen = 0;
  Future<void> erfasse(DateTime tag) =>
      db.into(db.productionHistory).insert(
            ProductionHistoryCompanion.insert(
              id: 'h${++erfassungen}',
              productId: 'p1',
              datum: tag,
              kgRohware: const Value(100),
            ),
          );

  /// Alle Karten der Woche, frisch geladen.
  Future<List<BoardTask>> karten() async {
    container.invalidate(weekBoardProvider(montag));
    final abo = container.listen(weekBoardProvider(montag), (_, __) {});
    try {
      final board = await container.read(weekBoardProvider(montag).future);
      return board.cells.values.expand((c) => c.tasks).toList();
    } finally {
      abo.close();
    }
  }

  /// Die eine Karte der Zerlegung am Montag.
  Future<BoardTask> karte() async => (await karten()).single;

  test('eine gebündelte Karte ist erst erledigt, wenn alle Aufträge es sind',
      () async {
    await auftrag('a', tag: montag, status: 'fertig');
    // Ein Teil derselben Produktion — etwa aufgeteilt.
    await auftrag('b', tag: montag, vorgaenger: 'a');

    final halb = await karte();
    expect(halb.mitgliederIds.toSet(), {'a', 'b'});
    expect(halb.erledigt, isNull);

    await ErledigtService.abhaken(db, ['b'], erledigt: true);

    expect((await karte()).erledigt, Erledigt.abgehakt);
  });

  test('zwei Produktionen desselben Artikels am selben Tag: zwei Karten',
      () async {
    await auftrag('a', tag: montag);
    await auftrag('b', tag: montag, status: 'fertig');

    final alle = await karten();
    expect(
      {for (final k in alle) k.mitgliederIds.single: k.erledigt},
      {'a': null, 'b': Erledigt.abgehakt},
    );

    await erfasse(montag);
    expect(
      (await karten()).every((k) => k.erledigt == Erledigt.erfasst),
      isTrue,
    );
  });

  test('ein Auftrag einer Kette aus der Vorwoche bleibt erledigt, wie er ist',
      () async {
    // „b" gehört zu einer Kette, die schon am Freitag davor in der
    // Wurstküche begann — außerhalb der Woche. Erfasst ist sie mit dem Tag
    // ihrer Wurzel.
    await auftrag('w', tag: freitag, abteilung: 'wurstkueche');
    await auftrag('b', tag: montag, vorgaenger: 'w', status: 'fertig');
    await erfasse(montag);

    expect((await karte()).erledigt, Erledigt.abgehakt);

    await erfasse(freitag);

    expect((await karte()).erledigt, Erledigt.erfasst);
  });
}
