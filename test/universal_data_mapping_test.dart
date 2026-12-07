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

  test('invalid table shape cannot reach review', () {
    expect(() => reviewMappedRows(['A'], [['1', '2']],
      [DataRole.money], DecimalConvention.dot), throwsFormatException);
  });
}
