/// Converts safe, owner-scoped import preflight candidates into actionable
/// reasons. This function never decides whether a transaction is a duplicate.
String describeExpenseOverlapCandidates(
  List<dynamic> overlaps,List<dynamic> conflicts,
){
  final reasons=<String>[];
  for(final value in overlaps){
    if(value is! Map)continue;
    final row=value['row'];
    if(row is! int || row<2)continue;
    switch(value['code']){
      case 'possible_within_file_overlap':
        final matched=value['matching_source_row'];
        if(matched is int && matched>=2){
          reasons.add('Row $row resembles row $matched of this file '
            '(same date, merchant, currency and amounts).');
        }else{
          reasons.add('Row $row resembles another row in this file.');
        }
      case 'possible_cross_file_overlap':
        final count=value['matching_records'];
        final countText=count is int && count>0?
            '$count existing posted expense(s)':'an existing posted expense';
        reasons.add('Row $row resembles $countText for the same '
          'business, date, merchant, currency and amount.');
    }
  }
  for(final value in conflicts){
    if(value is Map && value['row'] is int){
      reasons.add('Row ${value['row']} has the same expense ID as an '
        'existing entry but conflicting details.');
    }
  }
  if(reasons.isEmpty){
    return 'Potential overlapping records require manual reconciliation.';
  }
  return reasons.take(8).join('\n')+
    (reasons.length>8?'\nMore records also require review.':'');
}
