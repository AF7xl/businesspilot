import 'package:businesspilot/features/expenses/expense_csv.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const sample='Expense ID,Expense Date,Cost,Currency Code,Expense Category,Supplier,Notes\n'
    'E-001,2026-12-01,125.50,AED,Materials,ABC Trading,"Nails, bolts"\n'
    'E-002,2026-12-02,20,INR,Travel,Taxi,Taxi ride\n';

  test('CSV mapping and normalization accept valid retail/service/project expenses', () {
    final grid=readExpenseCsv(sample);
    expect(grid.length,3);
    final mapping=autoMapExpenseHeaders(grid.first);
    final result=validateExpenseCsv(grid,mapping);
    expect(result.valid,isTrue);
    expect(result.rows.length,2);
    expect(result.rows.first['description'],'Nails, bolts');
    expect(result.rows.last['currency'],'INR');
  });

  test('CSV quoted line breaks and escaped quotes are parsed correctly', () {
    final grid=readExpenseCsv(
      'external_id,date,amount,currency,category,description\n'
      'A,2026-12-01,1,AED,Office,"Line 1\nLine ""2"""\n');
    expect(grid.length,2);
    expect(grid[1].last,'Line 1\nLine "2"');
  });

  test('rejects invalid amounts without sending partial rows', () {
    final grid=readExpenseCsv(sample.replaceFirst('E-002,2026-12-02,20,','E-002,2026-12-02,-20,'));
    final result=validateExpenseCsv(grid,autoMapExpenseHeaders(grid.first));
    expect(result.valid,isFalse);
    expect(result.rows,isEmpty);
    expect(result.errors.single,contains('Row 3'));
  });

  test('rejects duplicate expense IDs within same file', () {
    final grid=readExpenseCsv(sample.replaceFirst('E-002,2026-12-02','E-001,2026-12-02'));
    final result=validateExpenseCsv(grid,autoMapExpenseHeaders(grid.first));
    expect(result.rows,isEmpty);
    expect(result.errors.single,contains('repeated'));
  });

  test('rejects missing required mappings', () {
    final grid=readExpenseCsv(sample);
    final mapping=autoMapExpenseHeaders(grid.first);
    mapping['amount']=null;
    expect(validateExpenseCsv(grid,mapping).valid,isFalse);
  });

  test('rejects mapping two business fields to the same CSV column', () {
    final grid=readExpenseCsv(sample);
    final mapping=autoMapExpenseHeaders(grid.first);
    mapping['category']=mapping['currency'];
    expect(validateExpenseCsv(grid,mapping).errors.first,contains('different file column'));
  });

  test('rejects malformed row width, unterminated quotes and duplicate headers', () {
    expect(()=>readExpenseCsv('a,b,c\n1,2'),throwsFormatException);
    expect(()=>readExpenseCsv('a,b,c\n1,2,"bad'),throwsFormatException);
    expect(()=>readExpenseCsv('a,a,b\n1,2,3'),throwsFormatException);
  });

  test('rejects mixed or invalid date formats and future dates', () {
    final grid=readExpenseCsv(sample.replaceFirst('2026-12-01','01/12/2026'));
    expect(validateExpenseCsv(grid,autoMapExpenseHeaders(grid.first)).valid,isFalse);
    final impossible=readExpenseCsv(sample.replaceFirst('2026-12-01','2026-02-30'));
    expect(validateExpenseCsv(impossible,autoMapExpenseHeaders(impossible.first)).valid,isFalse);
  });

  test('rejects too many expense rows to preserve atomicity', () {
    final buffer=StringBuffer('external_id,date,amount,currency,category\n');
    for(var i=0;i<101;i++) {
      buffer.writeln('EXP-$i,2026-12-01,1,AED,Office');
    }
    expect(()=>readExpenseCsv(buffer.toString()),throwsFormatException);
  });

  test('rejects malformed UTF-8 and malformed quotes', () {
    expect(()=>decodeExpenseCsv([0xff,0xfe]),throwsFormatException);
    expect(()=>readExpenseCsv('a,b,c\n1,"bad"x,3'),throwsFormatException);
  });
}
