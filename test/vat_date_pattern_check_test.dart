import 'package:businesspilot/features/uploads/vat_date_pattern_check.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String,String> row(String date)=>{'date':date};
void main(){
  test('detects October expense sheet misinterpreted as several months',(){
    final rows=<Map<String,String>>[
      for(final month in [2,3,5,6,7,8,9,11])
        for(var i=0;i<5;i++)row('2026-${month.toString().padLeft(2,'0')}-10'),
      for(var day=12;day<=31;day++)row('2026-10-${day.toString().padLeft(2,'0')}'),
    ];
    final check=checkVatDatePattern(rows);
    expect(check.suspicious,isTrue);
    expect(check.day,10);
    expect(check.affectedRows,40);
    expect(check.months,contains('2026-02'));
    expect(check.months,contains('2026-11'));
  });

  test('valid October-only workbook is not blocked',(){
    final rows=<Map<String,String>>[
      for(var day=1;day<=31;day++)row('2026-10-${day.toString().padLeft(2,'0')}'),
    ];
    expect(checkVatDatePattern(rows).suspicious,isFalse);
  });

  test('few matching dates in multi-month legitimate workbook not flagged',(){
    final rows=<Map<String,String>>[
      row('2026-02-10'),row('2026-03-10'),row('2026-04-10'),
      for(var i=0;i<12;i++)row('2026-08-${(i+13).toString()}'),
    ];
    expect(checkVatDatePattern(rows).suspicious,isFalse);
  });

  test('does not guess what a date should be',(){
    final rows=[row('2026-02-10'),row('2026-03-10')];
    final check=checkVatDatePattern(rows);
    expect(check.suspicious,isFalse);
    expect(rows.first['date'],'2026-02-10');
  });
}
