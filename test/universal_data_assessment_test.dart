import 'package:flutter_test/flutter_test.dart';
import 'package:businesspilot/features/uploads/universal_data_assessment.dart';

void main() {
  test('quotation is not recognized as completed income', () {
    final a = assessDataset(
      ['Quotation No', 'Quotation Date', 'Quotation Amount'],
      [['Q-01', '2026-12-01', '1500.00']],
    );
    expect(a.kind, DatasetKind.quotations);
    expect(a.confident, isTrue);
    expect(a.eligibleAnalyses, isNot(contains('Revenue')));
    expect(a.blockedAnalyses.join(' '), contains('Financial totals'));
  });

  test('expense data yields quality profile without adding to sales', () {
    final a = assessDataset(
      ['Expense ID', 'Expense Amount', 'Expense Category'],
      [['E1', '25.00', 'Travel'], ['E1', '25.00', 'Travel'],
       ['E2', '25,00', '']],
    );
    expect(a.kind, DatasetKind.expenses);
    expect(a.duplicateRows, 1);
    expect(a.issues.any((i) => i.code == 'invalid_number'), isTrue);
    expect(a.issues.any((i) => i.code == 'missing'), isTrue);
  });

  test('ambiguous generic columns remain unclassified', () {
    final a = assessDataset(['Date', 'Amount', 'Status'],
      [['01/02/2026', '200', 'Open']]);
    expect(a.kind, DatasetKind.unknown);
    expect(a.confident, isFalse);
    expect(a.blockedAnalyses.join(' '), contains('uncertain'));
  });

  test('mixed invoice and quotation signals require owner confirmation', () {
    final a = assessDataset(
      ['Invoice No', 'Invoice Date', 'Quote No', 'Quote Date'],
      [['I1', '2026-12-01', 'Q1', '2026-11-30']],
    );
    expect(a.kind, DatasetKind.unknown);
  });

  test('handles inventory, customers and projects separately', () {
    expect(assessDataset(['SKU', 'Stock On Hand', 'Product Name'],
      [['A1', '4', 'Chair']]).kind, DatasetKind.inventory);
    expect(assessDataset(['Customer ID', 'Customer Name', 'Currency'],
      [['C1', 'A', 'AED']]).kind, DatasetKind.customers);
    expect(assessDataset(['Project ID', 'Project Name', 'Status'],
      [['P1', 'Villa', 'Open']]).kind, DatasetKind.projects);
  });

  test('invalid shape and duplicate headings are rejected', () {
    expect(() => assessDataset(['Name', 'name'], [['A','B']]),
      throwsFormatException);
    expect(() => assessDataset(['Name', 'Amount'], [['A']]),
      throwsFormatException);
  });

  test('VAT headings are classified as monetary columns', () {
    final assessed=assessDataset(
      ['DATE','EXPENSE','WHERE','INV AMT','VAT','TOT AMOUNT'],
      [['2026-02-10T00:18:48.000','Petrol','Station','100','5','105']],
    );
    expect(assessed.columns[3].role,DataRole.money);
    expect(assessed.columns[4].role,DataRole.money);
    expect(assessed.columns[5].role,DataRole.money);
  });

  test('empty dataset never produces a financial figure', () {
    final a = assessDataset(['Sale ID', 'Sale Date', 'Amount'], []);
    expect(a.rowCount, 0);
    expect(a.eligibleAnalyses, isNot(contains('Financial totals')));
  });
}
