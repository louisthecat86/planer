import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/core/utils/datum.dart';

/// Werktage: Samstag und Sonntag zeigt das Board nicht — gerechnet wird
/// deshalb über Montag bis Freitag.
void main() {
  final freitag = DateTime(2026, 12, 11);
  final samstag = DateTime(2026, 12, 12);
  final montag = DateTime(2026, 12, 14);

  test('Wochenende erkannt', () {
    expect(istWochenende(freitag), isFalse);
    expect(istWochenende(samstag), isTrue);
    expect(istWochenende(DateTime(2026, 12, 13)), isTrue);
  });

  test('Werktag ab: das Wochenende springt auf Montag', () {
    expect(werktagAbOder(freitag), freitag);
    expect(werktagAbOder(DateTime(2026, 12, 12, 15)), montag);
    expect(werktagAbOder(DateTime(2026, 12, 13)), montag);
  });

  test('Werktag plus: vom Freitag einen weiter ist Montag', () {
    expect(werktagPlus(freitag, 0), freitag);
    expect(werktagPlus(freitag, 1), montag);
    expect(werktagPlus(freitag, 2), DateTime(2026, 12, 15));
    expect(werktagPlus(montag, -1), freitag);
    expect(werktagPlus(DateTime(2026, 12, 9), 1), DateTime(2026, 12, 10));
    // Über den Jahreswechsel.
    expect(werktagPlus(DateTime(2026, 12, 31), 1), DateTime(2027, 1, 1));
    expect(werktagPlus(DateTime(2027, 1, 1), 1), DateTime(2027, 1, 4));
  });
}
