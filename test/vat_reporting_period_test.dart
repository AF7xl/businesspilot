import 'package:businesspilot/features/uploads/vat_reporting_period.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String,String> item(String date)=>{'date':date};

void main(){
  test('a declared October file rejects misinterpreted February dates',(){
    final rows=[item('2026-10-02'),item('2026-02-10'),
      item('2026-10-13')];
    final result=checkVatReportingPeriod(rows,
      kind:VatPeriodKind.singleMonth,declaredMonth:'2026-10');
    expect(result.ready,isFalse);
    expect(result.mismatchedRows,[3]);
    expect(result.message,contains('outside 2026-10'));
    expect(rows[1]['date'],'2026-02-10');
  });

  test('approved single-month file passes without changing source dates',(){
    final rows=[item('2026-10-02'),item('2026-10-13')];
    final result=checkVatReportingPeriod(rows,
      kind:VatPeriodKind.singleMonth,declaredMonth:'2026-10');
    expect(result.ready,isTrue);
    expect(result.mismatchedRows,isEmpty);
  });

  test('unknown period fails closed',(){
    final result=checkVatReportingPeriod([item('2026-10-02')],
      kind:null,declaredMonth:null);
    expect(result.ready,isFalse);
  });

  test('multi-month declaration is explicit, not a date correction',(){
    final rows=[item('2026-02-10'),item('2026-03-10')];
    final result=checkVatReportingPeriod(rows,
      kind:VatPeriodKind.multipleMonths,declaredMonth:null);
    expect(result.ready,isTrue);
    expect(rows.first['date'],'2026-02-10');
  });

  test('reject malformed claimed reporting month',(){
    for(final value in ['2026-13','2026-00','10/2026','']){
      expect(checkVatReportingPeriod([item('2026-10-02')],
        kind:VatPeriodKind.singleMonth,declaredMonth:value).ready,isFalse);
    }
  });
}
