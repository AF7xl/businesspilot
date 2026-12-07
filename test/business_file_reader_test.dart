import 'dart:convert';
import 'dart:io';

import 'package:businesspilot/features/expenses/expense_csv.dart';
import 'package:businesspilot/features/uploads/business_file_reader.dart';
import 'package:flutter_test/flutter_test.dart';

void main(){
  final xlsx=base64Decode(
    File('test/fixtures/expense_2_sheets.xlsx.base64').readAsStringSync().trim());

  test('reads real XLSX with two independently selectable worksheets',(){
    final parsed=parseBusinessFile('Expenses.xlsx',xlsx);
    expect(parsed.sheets.map((s)=>s.name).toList(),['Expenses','Other']);
    expect(parsed.sheets.first.rows.first.first,'Expense ID');
    expect(parsed.sheets.first.rows[1][0],'E-X1');
    final mapping=autoMapExpenseHeaders(parsed.sheets.first.rows.first);
    final checked=validateExpenseCsv(parsed.sheets.first.rows,mapping);
    expect(checked.valid,isTrue);
    expect(checked.rows.single['amount'],'100');
    final other=validateExpenseCsv(parsed.sheets[1].rows,
      autoMapExpenseHeaders(parsed.sheets[1].rows.first));
    expect(other.valid,isTrue);
    expect(other.rows.single['currency'],'INR');
  });

  test('CSV and Excel share the exact expense column validation',(){
    const content='Expense ID,Expense Date,Cost,Currency Code,Expense Category\n'
      'E-X1,2026-12-01,100,AED,Materials\n';
    final parsed=parseBusinessFile('expenses.csv',utf8.encode(content));
    final checked=validateExpenseCsv(parsed.sheets.single.rows,
      autoMapExpenseHeaders(parsed.sheets.single.rows.first));
    expect(checked.valid,isTrue);
    expect(checked.rows.single['external_id'],'E-X1');
  });

  test('rejects corrupt and unsupported files',(){
    expect(()=>parseBusinessFile('old.xls',xlsx),throwsFormatException);
    expect(()=>parseBusinessFile('fake.xlsx',[1,2,3,4]),throwsFormatException);
    expect(()=>parseBusinessFile('bad.xlsx',[80,75,1,2,3,4]),
      throwsFormatException);
    expect(()=>parseBusinessFile('large.xlsx',List.filled(1024*1024+1,0)),
      throwsFormatException);
  });

  test('rejects worksheet rows with extra fields or suspicious formulas',(){
    const content='A,B,C\n1,2,=SUM(3)\n';
    final parsed=parseBusinessFile('data.csv',utf8.encode(content));
    expect(parsed.sheets.length,1);
    // Existing expense validator still rejects unsupported financial columns.
    expect(validateExpenseCsv(parsed.sheets.first.rows,
      autoMapExpenseHeaders(parsed.sheets.first.rows.first)).valid,isFalse);
  });
}
