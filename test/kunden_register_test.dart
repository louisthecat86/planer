import 'package:flutter_test/flutter_test.dart';
import 'package:produktion_planer/features/entwicklung/kunden/kunden_modell.dart';

/// Das Register der Kunden: unter welchem Buchstaben ein Kunde steht.
/// Alle Namen erfunden.
void main() {
  test('Buchstaben, Umlaute, Ziffern, ohne Kunden', () {
    expect(kundenBuchstabe('Beispiel Feinkost'), 'B');
    expect(kundenBuchstabe('  muster markt'), 'M');
    expect(kundenBuchstabe('Ölmühle Süd'), 'O');
    expect(kundenBuchstabe('Ärzte-Kantine'), 'A');
    expect(kundenBuchstabe('Übersee Handel'), 'U');
    expect(kundenBuchstabe('3 Sterne Catering'), '#');
    expect(kundenBuchstabe('(Test)'), '#');
    expect(kundenBuchstabe(null), isNull);
    expect(kundenBuchstabe('   '), isNull);
    expect(kRegisterBuchstaben, hasLength(27));
    expect(kRegisterBuchstaben.last, '#');
  });
}
