import 'package:flutter_test/flutter_test.dart';
import 'package:businesspilot/features/uploads/universal_data_assessment.dart';
import 'package:businesspilot/features/uploads/universal_data_mapping.dart';

void main() {
  test('dot decimal recognizes grouped amounts after explicit selection', () {
    final source = <List<String>>[[' 1,234.50 ', '  item  ']];
    final review = reviewMappedRows(['Total', 'Description'], source,
      [DataRole.money, DataRole.description], DecimalConvention.dot);
    expect(review.valid, isTrue);
    expect(review.normalizedRows.single, ['1234.50', 'item']);
    expect(review.changedCells, 2);
    expect(source.single, [' 1,234.50 ', '  item  ']);
  });

  test('comma decimal uses confirmed convention and preserves original', () {
    final source = <List<String>>[['1.234,50']];
    final review = reviewMappedRows(['Total'], source,
      [DataRole.money], DecimalConvention.comma);
    expect(review.valid, isTrue);
    expect(review.normalizedRows.single.single, '1234.50');
    expect(source.single.single, '1.234,50');
  });

  test('mismatched grouping and currency symbols are flagged', () {
    final review = reviewMappedRows(['Amount'],
      [['12,34.50'], ['AED 100'], ['1.2.3']],
      [DataRole.money], DecimalConvention.dot);
    expect(review.valid, isFalse);
    expect(review.issues.length, 3);
    expect(review.issues.first.rowNumber, 2);
  });

  test('unknown data fields stay as text', () {
    final review = reviewMappedRows(['Field'], [['1,234.50']],
      [DataRole.unknown], DecimalConvention.comma);
    expect(review.valid, isTrue);
    expect(review.normalizedRows.single.single, '1,234.50');
  });

  test('date remains untouched without date locale confirmation', () {
    final review = reviewMappedRows(['Date'], [['01/02/2026']],
      [DataRole.date], DecimalConvention.dot);
    expect(review.normalizedRows.single.single, '01/02/2026');
  });

  test('conflicting unique role assignments are rejected', () {
    expect(validColumnRoles([DataRole.date, DataRole.date]), isFalse);
    expect(() => reviewMappedRows(['A', 'B'], [['x', 'y']],
      [DataRole.currency, DataRole.currency], DecimalConvention.dot),
      throwsFormatException);
    expect(validColumnRoles([DataRole.money, DataRole.money]), isTrue);
  });

  test('VAT numeric errors expose original values without changing them', () {
    final source=<List<String>>[
      ['10.00','-','10.00'],
      ['20.00','5%','21.00'],
    ];
    final result=reviewMappedRows(
      ['INV AMT','VAT','TOT AMOUNT'],source,
      [DataRole.money,DataRole.money,DataRole.money],
      DecimalConvention.dot);
    expect(result.issues.length,2);
    expect(result.issues.map((issue)=>issue.originalValue).toList(),
      ['-','5%']);
    expect(result.issues.first.column,'VAT');
    expect(source.first[1],'-');
  });

  test('Excel VAT calculation tails normalize exactly to four decimals', () {
    final originals=<List<String>>[
      ['5.952499999999997','180.00150000000002'],
      ['2.549999999999998','0.9525000000000001'],
      ['8.571500000000003','20.002500000000001'],
    ];
    final review=reviewMappedRows(['VAT','TOT AMOUNT'],originals,
      [DataRole.money,DataRole.money],DecimalConvention.dot);
    expect(review.valid,isTrue);
    expect(review.normalizedRows,[
      ['5.9525','180.0015'],
      ['2.5500','0.9525'],
      ['8.5715','20.0025'],
    ]);
    expect(review.changedCells,6);
    expect(originals.first.first,'5.952499999999997');
  });

  test('meaningful fifth decimal remains an explicit correction error', () {
    final review=reviewMappedRows(['VAT'],[
      ['5.95251'],['180.00150001'],['-'],
      ['5.952499999999997'],
    ],[DataRole.money],DecimalConvention.dot);
    expect(review.issues.length,3);
    expect(review.normalizedRows.last.single,'5.9525');
  });

  test('comma decimal permits tiny Excel tails but not significant digits', () {
    final review=reviewMappedRows(['VAT'],[
      ['1.234,4999999999999'],
      ['1.234,50001'],
    ],[DataRole.money],DecimalConvention.comma);
    expect(review.normalizedRows.first.single,'1234.5000');
    expect(review.issues.length,1);
  });

  test('invalid table shape cannot reach review', () {
    expect(() => reviewMappedRows(['A'], [['1', '2']],
      [DataRole.money], DecimalConvention.dot), throwsFormatException);
  });
}
