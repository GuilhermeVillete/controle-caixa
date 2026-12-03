import 'package:controle_caixa/util.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formata reais', () {
    expect(brl(31299), 'R\$ 312,99');
    expect(brl(123456789), 'R\$ 1.234.567,89');
    expect(paraCentavos('312,99'), 31299);
    expect(paraCentavos('R\$ 1.234,50'), 123450);
    expect(paraCentavos('12.49'), 1249);
  });
}
