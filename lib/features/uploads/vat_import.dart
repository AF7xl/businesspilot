import 'dart:convert';
import 'package:crypto/crypto.dart';

/// A verified tax breakdown accompanies the accounting expense amount.
/// It never decides whether VAT is recoverable or deductible for the owner.
class VatImportPreview {
  const VatImportPreview(this.rows,this.errors,this.netTotal,this.taxTotal,this.grossTotal,
    this.dateSuggestions);
  final List<Map<String,String>> rows;
  final List<String> errors;
  final double netTotal,taxTotal,grossTotal;
  final Map<int,String> dateSuggestions;
  bool get valid=>errors.isEmpty&&rows.isNotEmpty;
}

const _headers=<String,String>{
  'date':'DATE','category':'EXPENSE','vendor':'WHERE',
  'net':'INV AMT','vat':'VAT','gross':'TOT AMOUNT',
};

bool isVatWorkbook(List<List<String>> grid){
  if(grid.isEmpty)return false;
  final cols=grid.first.map((v)=>v.trim().toUpperCase()).toSet();
  return _headers.values.every(cols.contains);
}

String _normalizeVatDate(String input){
  final s=input.trim();
  DateTime? date;
  if(RegExp(r'^\d{5}(\.0+)?$').hasMatch(s)){
    final n=int.tryParse(s.split('.').first);
    if(n!=null&&n>=36526&&n<80000){
      date=DateTime.utc(1899,12,30).add(Duration(days:n));
    }
  }else if(RegExp(r'^\d{2}/\d{2}/\d{4}$').hasMatch(s)){
    final parts=s.split('/');
    date=DateTime.tryParse('${parts[2]}-${parts[1]}-${parts[0]}');
    if(date==null||date.day!=int.parse(parts[0])||
      date.month!=int.parse(parts[1]))date=null;
  }else if(RegExp(r'^\d{4}-\d{2}-\d{2}
  if(date==null || date.year<2000 ||
      date.isAfter(DateTime.now().toUtc().add(const Duration(days:1)))){
    throw const FormatException('Check the date. We accept dates such as 31/10/2026.');
  }
  return '${date.year.toString().padLeft(4,'0')}-'
      '${date.month.toString().padLeft(2,'0')}-'
      '${date.day.toString().padLeft(2,'0')}';
}

String _amount(String value,String field){
  final s=value.trim();
  // Source may have double representation noise, e.g. 120.00150000000002.
  final parsed=double.tryParse(s);
  if(parsed==null||!parsed.isFinite||parsed<0||parsed>1e12){
    throw FormatException('Check the $field amount.');
  }
  final normalized=(parsed*10000).round()/10000;
  if((parsed-normalized).abs()>0.000051){
    throw FormatException('The $field amount has too many decimal places.');
  }
  return normalized.toStringAsFixed(4);
}

VatImportPreview prepareVatExpenses(List<List<String>> grid,{
  required String worksheet,required String currency,
  required bool includeVatInExpense,
  Map<int,String> dateOverrides=const {},
}){
  final errors=<String>[], result=<Map<String,String>>[];
  final dateSuggestions=<int,String>{};
  final occurrences=<String,int>{};
  if(!isVatWorkbook(grid)){
    return VatImportPreview([],['We could not find the six VAT expense columns.'],0,0,0,{});
  }
  if(!RegExp(r'^[A-Z]{3}$').hasMatch(currency)){
    return VatImportPreview([],['Choose a three-letter currency before importing.'],0,0,0,{});
  }
  final headers=grid.first.map((v)=>v.trim().toUpperCase()).toList();
  final indexes=<String,int>{
    for(final e in _headers.entries)e.key:headers.indexOf(e.value)
  };
  var netSum=0.0,taxSum=0.0,grossSum=0.0;
  for(var i=1;i<grid.length;i++){
    try{
      final r=grid[i];
      String at(String field)=>r[indexes[field]!].trim();
      final rawDate=at('date');
      String date;
      try{
        date=_normalizeVatDate(dateOverrides[i+1]??rawDate);
      }on FormatException{
        final suggestion=suggestVatDateCorrection(rawDate);
        if(suggestion!=null){
          dateSuggestions[i+1]=suggestion;
          throw FormatException('Check the date. It may be $suggestion.');
        }
        rethrow;
      }
      final category=at('category'),vendor=at('vendor');
      if(category.isEmpty||category.length>100) {
        throw const FormatException('The expense description is missing or too long.');
      }
      if(vendor.length>150) {
        throw const FormatException('The location or supplier name is too long.');
      }
      final n=_amount(at('net'),'before VAT');
      final t=_amount(at('vat'),'VAT');
      final g=_amount(at('gross'),'total');
      final net=double.parse(n),tax=double.parse(t),gross=double.parse(g);
      if(gross<=0||net<=0||(net+tax-gross).abs()>0.02) {
        throw const FormatException('Before-VAT amount + VAT does not match the total.');
      }
      // Without invoice numbers, use the occurrence index of the same
      // date/category/vendor combination. Unlike absolute sheet row numbers,
      // this remains stable when unrelated rows are sorted or inserted.
      // Reordering several same-identity rows still needs manual review.
      final base=jsonEncode([worksheet,date,category,vendor]);
      final occurrence=(occurrences[base]??0)+1;
      occurrences[base]=occurrence;
      final key=jsonEncode([worksheet,date,category,vendor,occurrence]);
      final id='VAT-${sha256.convert(utf8.encode(key)).toString().substring(0,28)}';
      result.add({
        'external_id':id,'date':date,'category':category,'vendor':vendor,
        'description':'VAT worksheet ($worksheet)',
        'amount':includeVatInExpense?g:n,'currency':currency,
        'net_amount':n,'vat_amount':t,'gross_amount':g,
      });
      netSum+=net;taxSum+=tax;grossSum+=gross;
    }on FormatException catch(e){
      if(errors.length<20)errors.add('Row ${i+1}: ${e.message}');
    }catch(_){
      if(errors.length<20)errors.add('Row ${i+1}: We could not read this row.');
    }
  }
  if(errors.isNotEmpty)result.clear();
  return VatImportPreview(result,errors,netSum,taxSum,grossSum,dateSuggestions);
}

/// Suggests only a narrowly recognizable missing-separator typo.
/// The user MUST confirm the suggestion; never auto-fix financial dates.
String? suggestVatDateCorrection(String raw){
  final m=RegExp(r'^([0-9]{2})/([0-9]{2})([0-9]{4})$').firstMatch(raw.trim());
  if(m==null)return null;
  final proposal='${m.group(1)}/${m.group(2)}/${m.group(3)}';
  try{
    _normalizeVatDate(proposal);
    return proposal;
  }catch(_){return null;}
}
).hasMatch(s)){
    final parsed=DateTime.tryParse(s);
    if(parsed!=null &&
      parsed.year.toString().padLeft(4,'0')==s.substring(0,4) &&
      parsed.month.toString().padLeft(2,'0')==s.substring(5,7) &&
      parsed.day.toString().padLeft(2,'0')==s.substring(8,10)){
      date=parsed;
    }
  }
  if(date==null || date.year<2000 ||
      date.isAfter(DateTime.now().toUtc().add(const Duration(days:1)))){
    throw const FormatException('Check the date. We accept dates such as 31/10/2026.');
  }
  return '${date.year.toString().padLeft(4,'0')}-'
      '${date.month.toString().padLeft(2,'0')}-'
      '${date.day.toString().padLeft(2,'0')}';
}

String _amount(String value,String field){
  final s=value.trim();
  // Source may have double representation noise, e.g. 120.00150000000002.
  final parsed=double.tryParse(s);
  if(parsed==null||!parsed.isFinite||parsed<0||parsed>1e12){
    throw FormatException('Check the $field amount.');
  }
  final normalized=(parsed*10000).round()/10000;
  if((parsed-normalized).abs()>0.000051){
    throw FormatException('The $field amount has too many decimal places.');
  }
  return normalized.toStringAsFixed(4);
}

VatImportPreview prepareVatExpenses(List<List<String>> grid,{
  required String worksheet,required String currency,
  required bool includeVatInExpense,
  Map<int,String> dateOverrides=const {},
}){
  final errors=<String>[], result=<Map<String,String>>[];
  final dateSuggestions=<int,String>{};
  final occurrences=<String,int>{};
  if(!isVatWorkbook(grid)){
    return VatImportPreview([],['We could not find the six VAT expense columns.'],0,0,0,{});
  }
  if(!RegExp(r'^[A-Z]{3}$').hasMatch(currency)){
    return VatImportPreview([],['Choose a three-letter currency before importing.'],0,0,0,{});
  }
  final headers=grid.first.map((v)=>v.trim().toUpperCase()).toList();
  final indexes=<String,int>{
    for(final e in _headers.entries)e.key:headers.indexOf(e.value)
  };
  var netSum=0.0,taxSum=0.0,grossSum=0.0;
  for(var i=1;i<grid.length;i++){
    try{
      final r=grid[i];
      String at(String field)=>r[indexes[field]!].trim();
      final rawDate=at('date');
      String date;
      try{
        date=_normalizeVatDate(dateOverrides[i+1]??rawDate);
      }on FormatException{
        final suggestion=suggestVatDateCorrection(rawDate);
        if(suggestion!=null){
          dateSuggestions[i+1]=suggestion;
          throw FormatException('Check the date. It may be $suggestion.');
        }
        rethrow;
      }
      final category=at('category'),vendor=at('vendor');
      if(category.isEmpty||category.length>100) {
        throw const FormatException('The expense description is missing or too long.');
      }
      if(vendor.length>150) {
        throw const FormatException('The location or supplier name is too long.');
      }
      final n=_amount(at('net'),'before VAT');
      final t=_amount(at('vat'),'VAT');
      final g=_amount(at('gross'),'total');
      final net=double.parse(n),tax=double.parse(t),gross=double.parse(g);
      if(gross<=0||net<=0||(net+tax-gross).abs()>0.02) {
        throw const FormatException('Before-VAT amount + VAT does not match the total.');
      }
      // Without invoice numbers, use the occurrence index of the same
      // date/category/vendor combination. Unlike absolute sheet row numbers,
      // this remains stable when unrelated rows are sorted or inserted.
      // Reordering several same-identity rows still needs manual review.
      final base=jsonEncode([worksheet,date,category,vendor]);
      final occurrence=(occurrences[base]??0)+1;
      occurrences[base]=occurrence;
      final key=jsonEncode([worksheet,date,category,vendor,occurrence]);
      final id='VAT-${sha256.convert(utf8.encode(key)).toString().substring(0,28)}';
      result.add({
        'external_id':id,'date':date,'category':category,'vendor':vendor,
        'description':'VAT worksheet ($worksheet)',
        'amount':includeVatInExpense?g:n,'currency':currency,
        'net_amount':n,'vat_amount':t,'gross_amount':g,
      });
      netSum+=net;taxSum+=tax;grossSum+=gross;
    }on FormatException catch(e){
      if(errors.length<20)errors.add('Row ${i+1}: ${e.message}');
    }catch(_){
      if(errors.length<20)errors.add('Row ${i+1}: We could not read this row.');
    }
  }
  if(errors.isNotEmpty)result.clear();
  return VatImportPreview(result,errors,netSum,taxSum,grossSum,dateSuggestions);
}

/// Suggests only a narrowly recognizable missing-separator typo.
/// The user MUST confirm the suggestion; never auto-fix financial dates.
String? suggestVatDateCorrection(String raw){
  final m=RegExp(r'^([0-9]{2})/([0-9]{2})([0-9]{4})$').firstMatch(raw.trim());
  if(m==null)return null;
  final proposal='${m.group(1)}/${m.group(2)}/${m.group(3)}';
  try{
    _normalizeVatDate(proposal);
    return proposal;
  }catch(_){return null;}
}
