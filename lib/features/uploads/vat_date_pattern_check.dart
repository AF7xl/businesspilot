/// Detect suspicious XLSX day/month inversions before VAT financial posting.
///
/// This is an anomaly *warning*, never a date correction: e.g. source DD/MM
/// 02/10/2026 may have been decoded as February 10 instead of October 2.
/// It is deliberately conservative; genuine multi-month files require review.
class VatDatePatternCheck {
  const VatDatePatternCheck({
    required this.suspicious,
    required this.months,
    required this.day,
    required this.affectedRows,
  });
  final bool suspicious;
  final List<String> months;
  final int? day;
  final int affectedRows;
}

/// A cluster of the same day-of-month across 4+ different months is a strong
/// signal of a date parser interpreting day/month the wrong way around.
/// Date-only strings carry no proof of intended locale, so never swap them.
VatDatePatternCheck checkVatDatePattern(List<Map<String,String>> rows) {
  final counts=<int,int>{};
  final monthsByDay=<int,Set<String>>{};
  for(final row in rows){
    final date=row['date']??'';
    if(!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date))continue;
    final month=date.substring(0,7);
    final day=int.tryParse(date.substring(8,10));
    if(day==null)continue;
    counts[day]=(counts[day]??0)+1;
    monthsByDay.putIfAbsent(day,()=> <String>{}).add(month);
  }
  int? flagged;
  for(final entry in counts.entries){
    if(entry.value>=8 &&
       entry.value*10>=rows.length*4 &&
       (monthsByDay[entry.key]?.length??0)>=4 &&
       (flagged==null || entry.value>counts[flagged]!)){
      flagged=entry.key;
    }
  }
  final months=flagged==null?<String>[]:
    (monthsByDay[flagged]!.toList()..sort());
  return VatDatePatternCheck(
    suspicious:flagged!=null,months:months,
    day:flagged,affectedRows:flagged==null?0:counts[flagged]!,
  );
}
