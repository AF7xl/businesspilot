/// The business owner's reporting-period declaration is a validation
/// constraint, not permission to rewrite date values. An inconsistent month
/// fails closed and must be corrected at source.
enum VatPeriodKind { singleMonth, multipleMonths }

class VatPeriodCheck {
  const VatPeriodCheck(this.ready,this.message,this.mismatchedRows);
  final bool ready;
  final String message;
  final List<int> mismatchedRows;
}

VatPeriodCheck checkVatReportingPeriod(
  List<Map<String,String>> rows,{
  required VatPeriodKind? kind,
  required String? declaredMonth,
}){
  if(rows.isEmpty){
    return const VatPeriodCheck(false,'No validated VAT rows.',[]);
  }
  if(kind==null){
    return const VatPeriodCheck(false,
      'Confirm whether this file covers one month or several months.',[]);
  }
  if(kind==VatPeriodKind.multipleMonths){
    return const VatPeriodCheck(true,
      'Multiple-month source declared. Individual dates still need validation.',[]);
  }
  final month=(declaredMonth??'').trim();
  if(!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month)){
    return const VatPeriodCheck(false,
      'Enter the intended reporting month as YYYY-MM (for example 2026-10).',[]);
  }
  final mismatched=<int>[];
  for(var i=0;i<rows.length;i++){
    final date=rows[i]['date']??'';
    if(!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) ||
       date.substring(0,7)!=month){
      mismatched.add(i+2);
    }
  }
  if(mismatched.isNotEmpty){
    return VatPeriodCheck(false,
      '${mismatched.length} rows are outside $month. '
      'Check source dates and their day/month interpretation. '
      'Do not change the declared period merely to bypass this warning.',
      mismatched);
  }
  return VatPeriodCheck(true,'All row dates fall within $month.',[]);
}
