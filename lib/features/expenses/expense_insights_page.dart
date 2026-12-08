import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'expense_csv.dart';
import 'expense_findings.dart';
import 'expense_overlap_explanations.dart';
import 'vat_overlap_decision_dialog.dart';
import '../uploads/business_file_reader.dart';
import '../uploads/vat_import.dart';
import '../uploads/vat_date_pattern_check.dart';
import '../uploads/vat_reporting_period.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/pilot_ui.dart';

class ExpenseFile {
  const ExpenseFile(this.name,this.bytes);
  final String name;
  final List<int> bytes;
}

/// Optional dependencies permit widget tests without a real backend.
class ExpenseInsightsPage extends StatefulWidget {
  const ExpenseInsightsPage({
    super.key,required this.businessId,
    this.insightsLoader,this.fileSelector,this.importer,this.vatImporter,
    this.vatSummaryLoader,this.vatPreflight,this.expensePreflight,
    this.vatDecisionSaver,this.vatDecisionLoader,this.vatReviewedImporter,
  });
  final String businessId;
  final Future<Map<String,dynamic>> Function()? insightsLoader;
  final Future<Map<String,dynamic>> Function()? vatSummaryLoader;
  final Future<ExpenseFile?> Function()? fileSelector;
  final Future<Map<String,dynamic>> Function(String batchId,String filename,
    List<Map<String,String>> rows)? importer;
  final Future<Map<String,dynamic>> Function(String batchId,String filename,
    List<Map<String,String>> rows,String basis)? vatImporter;
  /// Read-only, owner-scoped server check, required before a VAT import.
  final Future<Map<String,dynamic>> Function(
    List<Map<String,String>> rows,String basis)? vatPreflight;
  final Future<Map<String,dynamic>> Function(
    List<Map<String,String>> rows)? expensePreflight;
  final Future<Map<String,dynamic>> Function(
    List<Map<String,String>> rows,String basis,int row,int matchRow,
    String decision,String reason,String? reference)? vatDecisionSaver;
  final Future<Map<String,dynamic>> Function(
    List<Map<String,String>> rows,String basis)? vatDecisionLoader;
  final Future<Map<String,dynamic>> Function(String batchId,String filename,
    List<Map<String,String>> rows,String basis)? vatReviewedImporter;

  @override
  State<ExpenseInsightsPage> createState() => _ExpenseInsightsPageState();
}

class _ExpenseInsightsPageState extends State<ExpenseInsightsPage> {
  bool _working = false, _loading = false;
  String? _error, _notice, _filename, _batchId;
  List<List<String>>? _grid;
  ParsedUpload? _parsedUpload;
  String? _selectedSheet;
  Map<String,int?> _mapping = {};
  ExpenseCsvValidation? _validation;
  Map<String,dynamic>? _insights;
  Map<String,dynamic>? _vatSummary;
  String? _vatCurrency;
  bool _vatGross=true;
  VatImportPreview? _vatPreview;
  VatDatePatternCheck? get _vatDateWarning=>_vatPreview?.valid==true
    ?checkVatDatePattern(_vatPreview!.rows):null;
  VatPeriodKind? _vatPeriodKind;
  String _vatReportingMonth='';
  bool get _vatIsExcel=>_filename?.toLowerCase().endsWith('.xlsx')??false;
  VatPeriodCheck? get _vatPeriodCheck{
    if(!_vatIsExcel||_vatPreview?.valid!=true)return null;
    return checkVatReportingPeriod(_vatPreview!.rows,
      kind:_vatPeriodKind,declaredMonth:_vatReportingMonth);
  }
  bool get _vatPeriodBlocked=>_vatIsExcel&&_vatPeriodCheck?.ready!=true;
  Map<int,String> _vatDateCorrections={};
  Map<int,String> _vatManualDateDrafts={};
  List<Map<String,dynamic>> _vatOverlapCandidates=[];
  List<Map<String,dynamic>> _vatSavedDecisions=[];

  @override
  void initState() { super.initState(); _refresh(); }

  @override
  void didUpdateWidget(covariant ExpenseInsightsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) {
      _grid=null; _parsedUpload=null; _selectedSheet=null;
      _vatCurrency=null;_vatPreview=null;_vatDateCorrections={};
      _vatPeriodKind=null;_vatReportingMonth='';
      _vatManualDateDrafts={};_vatOverlapCandidates=[];_vatSavedDecisions=[];
      _mapping={}; _validation=null; _batchId=null;
      _refresh();
    }
  }

  String _newUuid() {
    final r=Random.secure();
    final b=List<int>.generate(16,(_)=>r.nextInt(256));
    b[6]=(b[6]&0x0f)|0x40;
    b[8]=(b[8]&0x3f)|0x80;
    final h=b.map((v)=>v.toRadixString(16).padLeft(2,'0')).join();
    return '${h.substring(0,8)}-${h.substring(8,12)}-${h.substring(12,16)}-${h.substring(16,20)}-${h.substring(20)}';
  }

  Future<void> _refresh({bool preserveMessage=false}) async {
    if (widget.businessId.isEmpty) return;
    setState(() { _loading=true; if (!preserveMessage) _error=null; });
    try {
      final dynamic raw;
      if (widget.insightsLoader != null) {
        raw=await widget.insightsLoader!();
      } else {
        final client=Supabase.instance.client;
        if (client.auth.currentSession==null) throw StateError('Sign in again.');
        raw=await client.rpc('get_business_expense_insights',
          params:{'p_business_id':widget.businessId});
      }
      if (raw is! Map || raw['success']!=true ||
        raw['read_only']!=true || raw['database_writes']!=0 ||
        raw['currency_totals'] is! List ||
        raw['categories'] is! List || raw['months'] is! List ||
        raw['recent_imports'] is! List) {
        throw const FormatException('Analytics response failed validation.');
      }
      Map<String,dynamic>? vat;
      try{
        final dynamic vr;
        if(widget.vatSummaryLoader!=null){
          vr=await widget.vatSummaryLoader!();
        }else if(widget.insightsLoader!=null){
          vr=null; // Existing widget tests have no backend.
        }else{
          vr=await Supabase.instance.client.rpc(
            'get_business_vat_expense_summary',
            params:{'p_business_id':widget.businessId});
        }
        if(vr is Map && vr['success']==true &&
          vr['read_only']==true && vr['database_writes']==0 &&
          vr['totals'] is List){
          vat=Map<String,dynamic>.from(vr);
        }
      }catch(_){
        // Expense totals must remain available even if VAT detail is offline.
      }
      if (!mounted) return;
      setState((){
        _insights=Map<String,dynamic>.from(raw);
        _vatSummary=vat;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _insights=null;_vatSummary=null;
        _error='We could not show your spending right now. Check your internet and try Refresh.';
      });
    } finally { if (mounted) setState(()=>_loading=false); }
  }

  Future<void> _pick() async {
    if (_working) return;
    setState(() { _error=null; _notice=null; });
    try {
      ExpenseFile? file;
      if (widget.fileSelector != null) {
        file=await widget.fileSelector!();
      } else {
        final result=await FilePicker.pickFiles(
          type:FileType.custom,allowedExtensions:['csv','xlsx'],
          withData:true,allowMultiple:false);
        if (result!=null && result.files.isNotEmpty) {
          final item=result.files.single;
          if (item.bytes!=null) file=ExpenseFile(item.name,item.bytes!);
        }
      }
      if (file==null) return;
      final parsed=parseBusinessFile(file.name,file.bytes);
      final first=parsed.sheets.first;
      if (!mounted) return;
      setState(() {
        _filename=parsed.filename;
        _parsedUpload=parsed;
        _selectedSheet=first.name;
        _grid=first.rows;
        _mapping=autoMapExpenseHeaders(first.rows.first);
        _batchId=_newUuid();
        _validation=null;
        _vatCurrency=null;_vatPreview=null;_vatGross=true;
        _vatPeriodKind=null;_vatReportingMonth='';
        _vatDateCorrections={};_vatManualDateDrafts={};
        _vatOverlapCandidates=[];_vatSavedDecisions=[];
        _notice='File ready. Check the columns, then check your data.';
      });
      _validate();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _grid=null;_parsedUpload=null;_selectedSheet=null;
        _vatCurrency=null;_vatPreview=null;_vatManualDateDrafts={};
        _vatPeriodKind=null;_vatReportingMonth='';
        _vatOverlapCandidates=[];_vatSavedDecisions=[];
        _mapping={};_validation=null;_batchId=null;
        _error=e is FormatException?e.message:'We could not open this file.';
      });
    }
  }

  void _validate() {
    final grid=_grid;
    if (grid==null) return;
    setState(() {
      _vatOverlapCandidates=[];_vatSavedDecisions=[];
      if(isVatWorkbook(grid)) {
        _validation=null;
        _vatPreview=_vatCurrency==null?null:prepareVatExpenses(grid,
          worksheet:_selectedSheet??'CSV file',currency:_vatCurrency!,
          includeVatInExpense:_vatGross,dateOverrides:_vatDateCorrections);
      }else{
        _vatPreview=null;
        _validation=validateExpenseCsv(grid,_mapping);
      }
      _error=null;
      _notice=null;
    });
  }

  Future<Map<String,dynamic>> _checkVatImport(
      List<Map<String,String>> rows,String basis) async{
    if(widget.vatPreflight!=null){
      return widget.vatPreflight!(rows,basis);
    }
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Sign in again');
    final data=await client.rpc('preview_business_vat_expense_import',
      params:{
        'p_business_id':widget.businessId,'p_rows':rows,'p_basis':basis,
      });
    if(data is! Map){
      throw const FormatException('Invalid VAT preflight response');
    }
    return Map<String,dynamic>.from(data);
  }

  Future<Map<String,dynamic>> _saveVatDecision(
    List<Map<String,String>> rows,String basis,int sourceRow,int matchRow,
    String decision,String reason,String? evidence) async{
    if(widget.vatDecisionSaver!=null){
      return widget.vatDecisionSaver!(
        rows,basis,sourceRow,matchRow,decision,reason,evidence);
    }
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Sign in again');
    final result=await client.rpc('save_business_vat_overlap_decision',params:{
      'p_business_id':widget.businessId,'p_rows':rows,'p_basis':basis,
      'p_row':sourceRow,'p_match_row':matchRow,'p_decision':decision,
      'p_reason':reason,'p_evidence_reference':evidence,
    });
    if(result is! Map)throw const FormatException('Invalid review response');
    return Map<String,dynamic>.from(result);
  }

  Future<Map<String,dynamic>> _loadVatDecisionData(
    List<Map<String,String>> rows,String basis)async{
    if(widget.vatDecisionLoader!=null){
      return widget.vatDecisionLoader!(rows,basis);
    }
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Sign in again');
    final data=await client.rpc('get_business_vat_overlap_decisions',params:{
      'p_business_id':widget.businessId,'p_rows':rows,'p_basis':basis,
    });
    if(data is! Map)throw const FormatException('Invalid decisions list');
    return Map<String,dynamic>.from(data);
  }

  Future<bool> _refreshVatDecisions(
    List<Map<String,String>> rows,String basis)async{
    if(widget.vatPreflight!=null&&widget.vatDecisionLoader==null)return false;
    try{
      final data=await _loadVatDecisionData(rows,basis);
      if(data['success']!=true||data['read_only']!=true||
        data['database_writes']!=0||data['financial_records_posted']!=0||
        data['decisions'] is! List) {
        throw const FormatException('Unverified audit decisions');
      }
      final items=<Map<String,dynamic>>[];
      for(final raw in data['decisions'] as List){
        if(raw is! Map||raw['source_row'] is! int||
          raw['matching_source_row'] is! int||raw['decision'] is! String){
          throw const FormatException('Invalid audit decision');
        }
        items.add(Map<String,dynamic>.from(raw));
      }
      if(mounted)setState(()=>_vatSavedDecisions=items);
      return true;
    }catch(_){
      if(mounted)setState(()=>_vatSavedDecisions=[]);
      return false;
    }
  }

  bool get _vatReadyForReviewedImport{
    final pairs=_vatOverlapCandidates;
    if(pairs.isEmpty||_vatSavedDecisions.isEmpty)return false;
    for(final p in pairs){
      if(p['code']!='possible_within_file_overlap')return false;
      var found=false;
      for(final d in _vatSavedDecisions){
        if(d['source_row']==p['row']&&
          d['matching_source_row']==p['matching_source_row']&&
          (d['decision']=='separate_purchase'||
           d['decision']=='confirmed_duplicate')){
          found=true;break;
        }
      }
      if(!found)return false;
    }
    return true;
  }

  Future<void> _reviewVatOverlap(Map<String,dynamic> match)async{
    final preview=_vatPreview;
    if(preview==null||!preview.valid||_working||
       match['code']!='possible_within_file_overlap'){return;}
    final row=match['row'],first=match['matching_source_row'];
    if(row is! int||first is! int||row<2||first<2||
       row>preview.rows.length+1||first>preview.rows.length+1||
       row==first){return;}
    final result=await showVatOverlapDecisionDialog(context,
      sourceRow:row,matchingRow:first,
      source:preview.rows[row-2],matching:preview.rows[first-2]);
    if(result==null||!mounted)return;
    setState((){_working=true;_error=null;});
    try{
      final saved=await _saveVatDecision(
        preview.rows,_vatGross?'gross':'net',row,first,
        result.decision,result.reason,result.evidenceReference);
      if(saved['success']!=true||saved['decision_id'] is! String||
         saved['financial_records_posted']!=0||
         saved['source_row']!=row||saved['matching_source_row']!=first){
        throw const FormatException('Unverified reconciliation decision');
      }
      await _refreshVatDecisions(preview.rows,_vatGross?'gross':'net');
      if(mounted){
        setState(()=>_notice='Review decision saved for rows $first '
          'and $row: ${saved['decision']}. No expenses were posted. '
          'Review the saved decision before any separate import approval.');
      }
    }catch(_){
      if(mounted){
        setState(()=>_error='Reconciliation decision could not '
          'be saved. No financial records were posted.');
      }
    }finally{
      if(mounted)setState(()=>_working=false);
    }
  }

  Future<void> _importVatAfterReview()async{
    final preview=_vatPreview;
    final batch=_batchId;
    final file=_filename;
    if(preview==null||!preview.valid||batch==null||file==null||
       _working||!_vatReadyForReviewedImport){return;}
    if(_vatPeriodBlocked){
      setState(()=>_error='Import blocked: reporting period not verified '
        'or dates fall outside it. Nothing was posted.');
      return;
    }
    if(_vatDateWarning?.suspicious==true){
      setState(()=>_error='Import blocked: possible day/month date swap. '
        'Compare the original Excel dates and correct the file first. '
        'No financial records were posted.');
      return;
    }
    final basis=_vatGross?'gross':'net';
    setState((){_working=true;_error=null;_notice=null;});
    try{
      final status=await _checkVatImport(preview.rows,basis);
      if(status['success']!=true || status['read_only']!=true ||
         status['database_writes']!=0 ||
         status['id_conflicts'] is! List ||
         status['possible_overlaps'] is! List ||
         (status['id_conflicts'] as List).isNotEmpty) {
        throw const FormatException('Preflight requires another review');
      }
      final checked=await _refreshVatDecisions(preview.rows,basis);
      if(!checked||!mounted||!_vatReadyForReviewedImport||
         (status['possible_overlaps'] as List).length!=
           _vatOverlapCandidates.length){
        throw const FormatException('Reconciliation decisions changed');
      }
      // Do not leave an indeterminate loader running behind the owner
      // confirmation dialog; it prevents widget animations from settling.
      if(mounted)setState(()=>_working=false);
      final excluded=_vatSavedDecisions.where((d)=>
        d['decision']=='confirmed_duplicate').length;
      final separate=_vatSavedDecisions.where((d)=>
        d['decision']=='separate_purchase').length;
      final approved=await showDialog<bool>(
        context:context,builder:(ctx)=>AlertDialog(
          title:const Text('Approve reconciled VAT import?'),
          content:Text('File has ${preview.rows.length} validated rows. '
            '$separate possible matches have evidence supporting separate '
            'purchases. $excluded confirmed duplicate record(s) will be '
            'excluded from posting, not deleted from the source. '
            'Only BusinessPilot expenses have been checked; bank, POS and '
            'external accounting sources may still overlap. '
            'Accounting treatment and VAT recoverability are not assumed. '
            'Only continue with the business owner\'s approval.'),
          actions:[
            TextButton(onPressed:()=>Navigator.pop(ctx,false),
              child:const Text('Cancel')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),
              child:const Text('Confirm reviewed import')),
          ],
        ));
      if(approved!=true||!mounted)return;
      setState(()=>_working=true);
      final source=_selectedSheet==null||_selectedSheet=='CSV file'
        ?file:'$file [${_selectedSheet!}]';
      final dynamic response;
      if(widget.vatReviewedImporter!=null){
        response=await widget.vatReviewedImporter!(
          batch,source,preview.rows,basis);
      }else{
        final client=Supabase.instance.client;
        if(client.auth.currentSession==null)throw StateError('Sign in again');
        response=await client.rpc('import_business_vat_expenses_reviewed',
          params:{
            'p_business_id':widget.businessId,'p_batch_id':batch,
            'p_file_name':source,'p_rows':preview.rows,'p_basis':basis,
          });
      }
      if(response is! Map || response['success']!=true ||
         response['reconciled']!=true||
         response['vat_breakdown_saved']!=true||
         response['batch_id']!=batch||
         response['submitted']!=preview.rows.length ||
         response['excluded'] is! num||
         response['imported'] is! num||
         response['skipped'] is! num||
         response['reviewed_decisions'] is! List){
        throw const FormatException('Reviewed import result uncertain');
      }
      if(!mounted)return;
      setState((){
        _notice='Reviewed VAT import: ${response['imported']} added, '
          '${response['excluded']} confirmed duplicate(s) excluded, '
          '${response['skipped']} previously posted. '
          'The original file and review history are preserved.';
        _grid=null;_parsedUpload=null;_selectedSheet=null;
        _mapping={};_validation=null;_vatPreview=null;_vatCurrency=null;
        _vatOverlapCandidates=[];_vatSavedDecisions=[];
        _batchId=null;_filename=null;
      });
      await _refresh(preserveMessage:true);
    }catch(_){
      if(mounted){
        setState(()=>_error='The reviewed import was not confirmed. '
          'Check saved expense history before retrying; never submit a '
          'different batch to bypass reconciliation.');
      }
    }finally{
      if(mounted)setState(()=>_working=false);
    }
  }

  Future<void> _importVat() async {
    final preview=_vatPreview;
    final id=_batchId;
    final filename=_filename;
    final sheet=_selectedSheet;
    if(preview==null||!preview.valid||id==null||filename==null||_working)return;
    if(_vatPeriodBlocked){
      setState(()=>_error='Import blocked: confirm the intended reporting '
        'period and resolve dates outside it. Nothing was imported.');
      return;
    }
    if(_vatDateWarning?.suspicious==true){
      setState(()=>_error='Import blocked: possible day/month reversal in '
        'Excel dates. Check the original file and correct dates before '
        'importing. No financial records were posted.');
      return;
    }
    // Preview does not replace the server-side lock-and-check at posting.
    // Fail closed if the data is stale, unauthorized or uncertain.
    final Map<String,dynamic> preflight;
    setState((){_working=true;_error=null;_notice=null;});
    try{
      preflight=await _checkVatImport(
        preview.rows,_vatGross?'gross':'net');
      if(preflight['success']!=true || preflight['read_only']!=true ||
        preflight['database_writes']!=0 ||
        preflight['submitted']!=preview.rows.length ||
        preflight['new_rows'] is! num ||
        preflight['already_posted'] is! num ||
        preflight['possible_overlaps'] is! List ||
        preflight['id_conflicts'] is! List ||
        preflight['requires_manual_review'] is! bool){
        throw const FormatException('Unverified VAT preflight');
      }
      if(preflight['requires_manual_review']==true){
        final overlaps=preflight['possible_overlaps'] as List;
        final conflicts=preflight['id_conflicts'] as List;
        final rows=<String>{};
        for(final candidate in [...overlaps,...conflicts]){
          if(candidate is Map && candidate['row'] is int){
            rows.add('${candidate['row']}');
          }
        }
        if(mounted){
          setState((){
            _vatOverlapCandidates=[
              for(final item in overlaps)
                if(item is Map)Map<String,dynamic>.from(item),
            ];
            _error='Import blocked for review: '
              '${overlaps.length} possible overlaps, '
              '${conflicts.length} conflicting IDs. '
              '${rows.isEmpty?'':'Affected source rows: ${rows.join(', ')}. '}'
              '\n${describeExpenseOverlapCandidates(overlaps,conflicts)}'
              '\nCompare these source records with their original '
              'invoices or receipts. No financial records were imported.';
          });
        }
        await _refreshVatDecisions(
          preview.rows,_vatGross?'gross':'net');
        return;
      }
    }catch(_){
      if(mounted){
        setState(()=>_error='We could not verify the VAT import against '
          'existing posted expenses. Nothing was imported.');
      }
      return;
    }finally{
      if(mounted)setState(()=>_working=false);
    }
    if(!mounted)return;
    final approved=await showDialog<bool>(context:context,builder:(ctx)=>
      AlertDialog(
        title:const Text('Import VAT expenses?'),
        content:Text('Validated: ${preview.rows.length} rows. '
          'New: ${preflight['new_rows']}, '
          'already posted by ID: ${preflight['already_posted']}. '
          'Before VAT: ${preview.netTotal.toStringAsFixed(2)}, '
          'VAT: ${preview.taxTotal.toStringAsFixed(2)}, '
          'Total: ${preview.grossTotal.toStringAsFixed(2)} '
          '(${_vatCurrency??''}). Your spending will use '
          '${_vatGross?'the total including VAT':'the amount before VAT'}. '
          'The preflight checked existing BusinessPilot expense records only. '
          'POS, bank and external accounting data are NOT reconciled; '
          'this is partial data and VAT reclaimability is not assumed. '
          'Only confirm after independently checking overlapping sources.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm import')),
        ],
      ));
    if(approved!=true||!mounted)return;
    setState((){_working=true;_error=null;_notice=null;});
    try{
      final source=sheet==null||sheet=='CSV file'?filename:'$filename [$sheet]';
      final dynamic result;
      if(widget.vatImporter!=null){
        result=await widget.vatImporter!(id,source,preview.rows,_vatGross?'gross':'net');
      }else{
        final client=Supabase.instance.client;
        if(client.auth.currentSession==null)throw StateError('Sign in again');
        result=await client.rpc('import_business_vat_expenses',params:{
          'p_business_id':widget.businessId,'p_batch_id':id,'p_file_name':source,
          'p_rows':preview.rows,'p_basis':_vatGross?'gross':'net',
        });
      }
      if(result is! Map||result['success']!=true||
        result['vat_breakdown_saved']!=true||result['batch_id']!=id||
        result['submitted']!=preview.rows.length||
        result['imported'] is! num||result['skipped'] is! num){
        throw const FormatException('Uncertain import');
      }
      if(!mounted)return;
      setState((){
        _notice='VAT expense import saved: ${result['imported']} added, '
          '${result['skipped']} already saved. VAT stays separate in the records.';
        _grid=null;_parsedUpload=null;_selectedSheet=null;
        _mapping={};_validation=null;_vatPreview=null;_vatCurrency=null;
        _batchId=null;_filename=null;
      });
      await _refresh();
    }catch(_){
      if(mounted) {
        setState(()=>_error='This VAT file could not be confirmed. '
          'Check saved totals and history before trying again.');
      }
      await _refresh(preserveMessage:true);
    }finally{if(mounted)setState(()=>_working=false);}
  }

  Future<Map<String,dynamic>> _checkExpenseImport(
      List<Map<String,String>> rows)async{
    if(widget.expensePreflight!=null){
      return widget.expensePreflight!(rows);
    }
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Sign in again');
    final result=await client.rpc('preview_business_expense_import',params:{
      'p_business_id':widget.businessId,'p_rows':rows,
    });
    if(result is! Map){
      throw const FormatException('Invalid expense preflight');
    }
    return Map<String,dynamic>.from(result);
  }

  Future<void> _import() async {
    final validation=_validation;
    final batchId=_batchId;
    final filename=_filename;
    final sheet=_selectedSheet;
    final sourceFileName=(sheet!=null&&sheet!='CSV file')
      ?'${filename??''} [$sheet]':filename;
    if (_working || validation==null || !validation.valid ||
      batchId==null || filename==null || sourceFileName==null) {
      return;
    }
    final Map<String,dynamic> preflight;
    setState((){_working=true;_error=null;_notice=null;});
    try{
      preflight=await _checkExpenseImport(validation.rows);
      if(preflight['success']!=true || preflight['read_only']!=true ||
        preflight['database_writes']!=0 ||
        preflight['submitted']!=validation.rows.length ||
        preflight['new_rows'] is! num ||
        preflight['already_posted'] is! num ||
        preflight['possible_overlaps'] is! List ||
        preflight['id_conflicts'] is! List ||
        preflight['requires_manual_review'] is! bool){
        throw const FormatException('Unverified expense preflight');
      }
      if(preflight['requires_manual_review']==true){
        final overlaps=preflight['possible_overlaps'] as List;
        final conflicts=preflight['id_conflicts'] as List;
        final affected=<String>{};
        for(final item in [...overlaps,...conflicts]){
          if(item is Map && item['row'] is int){
            affected.add('${item['row']}');
          }
        }
        if(mounted){
          setState(()=>_error='Expense import blocked for review: '
            '${overlaps.length} possible overlaps, '
            '${conflicts.length} conflicting IDs. '
            '${affected.isEmpty?'':'Source rows: ${affected.join(', ')}. '}'
            '\n${describeExpenseOverlapCandidates(overlaps,conflicts)}'
            '\nCompare the original source receipts before posting. '
            'Nothing was imported.');
        }
        return;
      }
    }catch(_){
      if(mounted){
        setState(()=>_error='We could not verify these expenses against '
          'existing posted records. Nothing was imported.');
      }
      return;
    }finally{
      if(mounted)setState(()=>_working=false);
    }
    if(!mounted)return;
    final confirm=await showDialog<bool>(
      context:context,
      builder:(ctx)=>AlertDialog(
        title:const Text('Add these expenses?'),
        content:Text(
          '${validation.rows.length} validated rows: '
          '${preflight['new_rows']} new, '
          '${preflight['already_posted']} previously posted by ID. '
          'The check covers posted BusinessPilot expenses only; '
          'other bank, POS and accounting sources may be missing. '
          'Expenses already saved will not be counted twice. '
          'If any amount conflicts, nothing will be added.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),
            child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),
            child:const Text('Yes, add expenses')),
        ],
      ));
    if (confirm!=true || !mounted) return;
    setState(() { _working=true; _error=null;_notice=null; });
    try {
      final dynamic result;
      if(widget.importer != null) {
        result=await widget.importer!(batchId,sourceFileName,validation.rows);
      } else {
        final client=Supabase.instance.client;
        if (client.auth.currentSession==null) throw StateError('Sign in again.');
        result=await client.rpc('import_business_expenses',params:{
          'p_business_id':widget.businessId,
          'p_batch_id':batchId,
          'p_file_name':sourceFileName,
          'p_rows':validation.rows,
        });
      }
      if (result is! Map || result['success']!=true ||
          result['batch_id']!=batchId ||
          result['submitted']!=validation.rows.length ||
          result['imported'] is! num || result['skipped'] is! num) {
        throw const FormatException('Import result is uncertain.');
      }
      if (!mounted) return;
      setState(() {
        _notice='Added ${result['imported']} expenses. '
          '${result['skipped']} were already saved. Your spending is updated.';
        _grid=null;_parsedUpload=null;_selectedSheet=null;
        _mapping={};_validation=null;_batchId=null;_filename=null;
      });
      await _refresh();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error='We could not confirm this upload. Check the saved files and '
          'totals below before trying again. No expense will be counted twice.';
      });
      await _refresh(preserveMessage:true);
    } finally { if (mounted) setState(()=>_working=false); }
  }

  static const _fieldNames=<String,String>{
    'external_id':'Expense ID',
    'date':'Date',
    'amount':'Amount',
    'currency':'Currency',
    'category':'What was it for?',
    'vendor':'Paid to (optional)',
    'description':'Notes (optional)',
  };

  String _money(Object? amount,String currency) {
    final n=num.tryParse('$amount');
    return '$currency ${n?.toStringAsFixed(2) ?? amount}';
  }

  Widget _preview() {
    final grid=_grid;
    if(grid==null) return const SizedBox.shrink();
    final validation=_validation;
    final workbook=_parsedUpload;
    final matchingSheets=workbook?.sheets.where(
      (candidate)=>candidate.name==_selectedSheet).toList();
    final chosen=matchingSheets!=null&&matchingSheets.isNotEmpty
      ?matchingSheets.first:null;
    final dateIndex=grid.first.indexWhere(
      (v)=>v.trim().toUpperCase()=='DATE');
    var dateColumn='';
    if(dateIndex>=0){
      var col=dateIndex+1;
      while(col>0){
        col--;
        dateColumn=String.fromCharCode(65+col%26)+dateColumn;
        col=col~/26;
      }
    }
    final originalDateEvidence=dateColumn.isEmpty?[]:
      (chosen?.dateEvidence.entries.where((item)=>
        RegExp('^$dateColumn[0-9]+').hasMatch(item.key))
        .take(4).toList()??[]);
    return PilotCard(child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,
      children:[
        const PilotSectionTitle('2. Check your file',
          subtitle:'Tell us what each column means. We will check every row.',
          icon:Icons.tune_rounded),
        const SizedBox(height:18),
        PilotNotice('${_filename ?? 'Your file'} · ${grid.length-1} rows. '
          'Nothing has been saved yet.',icon:Icons.insert_drive_file_outlined),
        if(workbook!=null&&workbook.sheets.length>1)...[
          const SizedBox(height:12),
          DropdownButtonFormField<String>(
            key:const ValueKey('upload_sheet_choice'),
            value:_selectedSheet,
            decoration:const InputDecoration(labelText:'Choose a worksheet'),
            isExpanded:true,
            items:[
              for(final sheet in workbook.sheets)
                DropdownMenuItem(value:sheet.name,
                  child:Text(sheet.name,overflow:TextOverflow.ellipsis)),
            ],
            onChanged:_working?null:(name){
              final selected=workbook.sheets.where((s)=>s.name==name);
              if(selected.isEmpty)return;
              setState((){
                _selectedSheet=selected.first.name;
                _grid=selected.first.rows;
                _mapping=autoMapExpenseHeaders(selected.first.rows.first);
                _validation=null;_vatPreview=null;_vatCurrency=null;
                _vatPeriodKind=null;_vatReportingMonth='';
                _vatDateCorrections={};_vatManualDateDrafts={};
                _batchId=_newUuid();
              });
              _validate();
            },
          ),
        ],
        const SizedBox(height:18),
        if(isVatWorkbook(grid))...[
          const PilotSectionTitle('VAT Expense Report',
            subtitle:'We found date, description, location, amounts before VAT, VAT and total.'),
          const SizedBox(height:12),
          DropdownButtonFormField<String>(
            key:const ValueKey('vat_currency'),
            value:_vatCurrency,
            decoration:const InputDecoration(labelText:'Choose the currency *'),
            items:const [
              DropdownMenuItem(value:'AED',child:Text('AED — UAE dirham')),
              DropdownMenuItem(value:'INR',child:Text('INR — Indian rupee')),
              DropdownMenuItem(value:'USD',child:Text('USD — US dollar')),
              DropdownMenuItem(value:'SAR',child:Text('SAR — Saudi riyal')),
              DropdownMenuItem(value:'EUR',child:Text('EUR — Euro')),
              DropdownMenuItem(value:'GBP',child:Text('GBP — British pound')),
            ],
            onChanged:_working?null:(v){
              setState(()=>_vatCurrency=v);
              _validate();
            },
          ),
          const SizedBox(height:10),
          if(_vatIsExcel)...[
            const SizedBox(height:12),
            Text('Verify dates from the original Excel file',
              style:Theme.of(context).textTheme.titleMedium),
            const SizedBox(height:6),
            const Text('Excel date formats can vary. Confirm which '
              'reporting period this worksheet represents. Dates are '
              'never swapped automatically.'),
            if(originalDateEvidence.isNotEmpty)...[
              const SizedBox(height:8),
              const Text('Original Excel date-cell evidence'),
              const Text('These are source values and number formats, '
                'not proof of the intended transaction date.'),
              for(final item in originalDateEvidence)
                Padding(padding:const EdgeInsets.only(top:4),
                  child:Text('${item.key}: raw "${item.value.rawValue}"'
                    ' · format "${item.value.numberFormat}"',
                    style:Theme.of(context).textTheme.bodySmall)),
            ],
            const SizedBox(height:8),
            DropdownButtonFormField<VatPeriodKind>(
              key:const ValueKey('vat_period_kind'),
              value:_vatPeriodKind,isExpanded:true,
              decoration:const InputDecoration(
                labelText:'What period does this worksheet cover? *'),
              items:const [
                DropdownMenuItem(value:VatPeriodKind.singleMonth,
                  child:Text('One reporting month')),
                DropdownMenuItem(value:VatPeriodKind.multipleMonths,
                  child:Text('Multiple reporting months')),
              ],
              onChanged:_working?null:(value){
                setState((){
                  _vatPeriodKind=value;
                  _vatOverlapCandidates=[];_vatSavedDecisions=[];
                });
              },
            ),
            if(_vatPeriodKind==VatPeriodKind.singleMonth)...[
              const SizedBox(height:8),
              TextFormField(
                key:const ValueKey('vat_reporting_month'),
                initialValue:_vatReportingMonth,
                decoration:const InputDecoration(
                  labelText:'Intended month (YYYY-MM)',hintText:'2026-10'),
                onChanged:(value){
                  setState((){
                    _vatReportingMonth=value;
                    _vatOverlapCandidates=[];_vatSavedDecisions=[];
                  });
                },
              ),
            ],
            if(_vatPeriodCheck!=null)...[
              const SizedBox(height:8),
              PilotNotice(_vatPeriodCheck!.message,
                isError:!_vatPeriodCheck!.ready),
            ],
          ],
          Text('Which amount should count in your spending?',
            style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:6),
          Wrap(spacing:8,children:[
            ChoiceChip(label:const Text('Including VAT'),
              selected:_vatGross,onSelected:_working?null:(v){
                if(v){setState(()=>_vatGross=true);_validate();}
              }),
            ChoiceChip(label:const Text('Before VAT'),
              selected:!_vatGross,onSelected:_working?null:(v){
                if(v){setState(()=>_vatGross=false);_validate();}
              }),
          ]),
          const SizedBox(height:7),
          Text('BusinessPilot keeps VAT separate. Whether VAT is recoverable '
            'depends on your tax circumstances.',
            style:Theme.of(context).textTheme.bodySmall),
          const SizedBox(height:12),
          if(_vatCurrency==null)const PilotNotice('Choose the currency to check this VAT report.')
          else if(_vatPreview!=null)...[
            PilotNotice(_vatPreview!.valid
              ?'All ${_vatPreview!.rows.length} VAT rows match their totals.'
              :'Some VAT rows need checking. Nothing was saved.',
              isError:!_vatPreview!.valid),
            if(_vatDateWarning?.suspicious==true)...[
              const SizedBox(height:10),
              PilotNotice('Possible day/month date mix-up: '
                '${_vatDateWarning!.affectedRows} records share day '
                '${_vatDateWarning!.day} across '
                '${_vatDateWarning!.months.length} months '
                '(${_vatDateWarning!.months.join(', ')}). '
                'For example, 02/10 may mean 2 October rather than '
                'February 10. Financial import is blocked until you '
                'verify the source Excel dates and correct the file. '
                'No automatic date swapping is performed.',
                isError:true),
            ],
            if(_vatPreview!.dateSuggestions.length>1)
              Padding(padding:const EdgeInsets.only(top:10),
                child:OutlinedButton.icon(
                  onPressed:_working?null:()async{
                    final suggestions=Map<int,String>.from(
                      _vatPreview!.dateSuggestions);
                    final confirmed=await showDialog<bool>(
                      context:context,builder:(ctx)=>AlertDialog(
                        title:const Text('Confirm date-only interpretations?'),
                        content:Text('Use the proposed calendar dates for '
                          '${suggestions.length} rows? These timestamps '
                          'contain no confirmed timezone. Only confirm if '
                          'their displayed dates match your source records. '
                          'No expense will be imported by this action.'),
                        actions:[
                          TextButton(onPressed:()=>Navigator.pop(ctx,false),
                            child:const Text('Cancel')),
                          FilledButton(onPressed:()=>Navigator.pop(ctx,true),
                            child:const Text('Confirm date suggestions')),
                        ],
                      ));
                    if(confirmed!=true||!mounted)return;
                    setState(()=>_vatDateCorrections.addAll(suggestions));
                    _validate();
                  },
                  icon:const Icon(Icons.event_available_outlined,size:17),
                  label:Text('Review all ${_vatPreview!.dateSuggestions.length} '
                    'suggested dates'),
                )),
            if(_vatPreview!.errors.isNotEmpty)
              ExpansionTile(
                key:ValueKey('vat_validation_errors_${_selectedSheet ?? 'sheet'}'),
                initiallyExpanded:true,
                tilePadding:EdgeInsets.zero,
                title:Text('${_vatPreview!.errors.length} item(s) need review',
                  style:Theme.of(context).textTheme.titleMedium),
                subtitle:const Text('Open to see the affected rows'),
                children:[
                  for(final e in _vatPreview!.errors.take(20))
                    Padding(
                      padding:const EdgeInsets.only(bottom:8),
                      child:Row(crossAxisAlignment:CrossAxisAlignment.start,
                        children:[
                          const Icon(Icons.info_outline_rounded,
                            color:AppColors.danger,size:16),
                          const SizedBox(width:8),
                          Expanded(child:Text(e,
                            style:Theme.of(context).textTheme.bodySmall)),
                        ]),
                    ),
                ],
              ),
            for(final suggestion in _vatPreview!.dateSuggestions.entries.take(5))
              Padding(padding:const EdgeInsets.only(top:8),
                child:OutlinedButton.icon(
                  onPressed:_working?null:(){
                    setState(()=>_vatDateCorrections[suggestion.key]=suggestion.value);
                    _validate();
                  },
                  icon:const Icon(Icons.event_available_outlined,size:17),
                  label:Text('Use ${suggestion.value} for row ${suggestion.key}'),
                )),
            if(_vatPreview!.dateErrors.isNotEmpty)
              Padding(
                padding:const EdgeInsets.only(top:12,bottom:8),
                child:Column(
                  crossAxisAlignment:CrossAxisAlignment.start,
                  children:[
                    Text('Correct unrecognized dates',
                      style:Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height:5),
                    Text('These rows have no safe automatic date suggestion. '
                      'Check the original Excel DATE cell and enter the '
                      'correct calendar date manually. No source cells '
                      'are changed.',
                      style:Theme.of(context).textTheme.bodySmall),
                    for(final entry in _vatPreview!.dateErrors.entries)
                      Padding(padding:const EdgeInsets.only(top:12),
                        child:Column(
                          crossAxisAlignment:CrossAxisAlignment.start,
                          children:[
                            Text('Row ${entry.key} — original: '
                              '"${entry.value}"',
                              style:Theme.of(context).textTheme.bodyMedium),
                            const SizedBox(height:5),
                            Wrap(spacing:8,runSpacing:8,
                              crossAxisAlignment:WrapCrossAlignment.center,
                              children:[
                                SizedBox(width:230,child:TextFormField(
                                  key:ValueKey('vat_manual_date_${entry.key}'),
                                  initialValue:_vatManualDateDrafts[entry.key]??'',
                                  decoration:const InputDecoration(
                                    labelText:'Correct date',
                                    hintText:'YYYY-MM-DD',
                                    border:OutlineInputBorder()),
                                  onChanged:(value)=>
                                    _vatManualDateDrafts[entry.key]=value,
                                )),
                                OutlinedButton.icon(
                                  onPressed:_working?null:()async{
                                    final proposed=
                                      (_vatManualDateDrafts[entry.key]??'').trim();
                                    if(!isValidVatDateOverride(proposed)){
                                      setState(()=>_error=
                                        'Row ${entry.key}: enter a valid '
                                        'YYYY-MM-DD date from the original file.');
                                      return;
                                    }
                                    final confirmed=await showDialog<bool>(
                                      context:context,builder:(dialogContext)=>
                                        AlertDialog(
                                          title:Text('Confirm row ${entry.key} date?'),
                                          content:Text('Original source: '
                                            '"${entry.value}"\n'
                                            'Your corrected date: $proposed\n'
                                            'Confirm only if it matches the '
                                            'original business record. This '
                                            'does not import expenses.'),
                                          actions:[
                                            TextButton(
                                              onPressed:()=>Navigator.pop(
                                                dialogContext,false),
                                              child:const Text('Cancel')),
                                            FilledButton(
                                              onPressed:()=>Navigator.pop(
                                                dialogContext,true),
                                              child:const Text('Confirm date')),
                                          ],
                                        ));
                                    if(confirmed!=true||!mounted)return;
                                    setState((){
                                      _vatDateCorrections[entry.key]=proposed;
                                      _vatManualDateDrafts.remove(entry.key);
                                    });
                                    _validate();
                                  },
                                  icon:const Icon(Icons.edit_calendar_outlined),
                                  label:Text('Confirm row ${entry.key}')),
                              ],
                            ),
                          ],
                        )),
                  ],
                ),
              ),
            if(_vatPreview!.dateSuggestions.length>5)
              Padding(padding:const EdgeInsets.only(top:8,bottom:8),
                child:Text('Showing 5 individual date suggestions. '
                  'Use Review all above to confirm the rest together '
                  'after checking the original worksheet.',
                  style:Theme.of(context).textTheme.bodySmall)),
            if(_vatPreview!.valid)...[
              const SizedBox(height:12),
              Text('Before VAT: ${_vatPreview!.netTotal.toStringAsFixed(2)} '
                '· VAT: ${_vatPreview!.taxTotal.toStringAsFixed(2)} '
                '· Including VAT: ${_vatPreview!.grossTotal.toStringAsFixed(2)}'),
              const SizedBox(height:12),
              FilledButton.icon(
                onPressed:_working||_vatPeriodBlocked?null:_importVat,
                icon:const Icon(Icons.check_circle_outline),
                label:const Text('Import VAT expenses'),
              ),
            ],
          ],
        ]else...[
        LayoutBuilder(builder:(context,constraints){
          final width=constraints.maxWidth<490
            ?constraints.maxWidth
            :(constraints.maxWidth-12)/2;
          return Wrap(spacing:12,runSpacing:12,children:[
            for(final field in expenseFields)
              SizedBox(width:width,child:DropdownButtonFormField<int>(
                key:ValueKey('map_$field'),
                value:_mapping[field],
                isExpanded:true,
                decoration:InputDecoration(
                  labelText: '${_fieldNames[field]}'
                    '${requiredExpenseFields.contains(field)?' *':''}',
                ),
                items:[
                  const DropdownMenuItem<int>(
                    value:-1,child:Text('I do not have this column')),
                  for(var i=0;i<grid.first.length;i++)
                    DropdownMenuItem<int>(value:i,
                      child:Text(grid.first[i],overflow:TextOverflow.ellipsis)),
                ],
                onChanged:_working?null:(value){
                  setState((){
                    _mapping[field]=value==-1?null:value;
                    _validation=null;
                  });
                },
              )),
          ]);
        }),
        ],
        if(!isVatWorkbook(grid))...[
        const SizedBox(height:16),
        OutlinedButton.icon(
          onPressed:_working?null:_validate,
          icon:const Icon(Icons.fact_check_outlined,size:18),
          label:const Text('Check my data'),
        ),
        if(validation!=null)...[
          const SizedBox(height:16),
          PilotNotice(validation.valid
            ? 'Your ${validation.rows.length} ${validation.rows.length == 1 ? 'row looks' : 'rows look'} good. Ready to add.'
            : 'Some rows need fixing. Nothing has been added.',
            isError:!validation.valid,
            icon:validation.valid?Icons.check_circle_outline:Icons.info_outline),
          if(validation.errors.isNotEmpty)...[
            const SizedBox(height:8),
            ExpansionTile(
              initiallyExpanded:false,
              tilePadding:EdgeInsets.zero,
              title:Text('${validation.errors.length} issue(s) to review',
                style:Theme.of(context).textTheme.titleMedium),
              subtitle:const Text('Open the affected rows'),
              children:[
                for(final error in validation.errors.take(20))
                  Padding(padding:const EdgeInsets.only(bottom:8),
                    child:Text(error,
                      style:const TextStyle(
                        fontSize:12.5,color:AppColors.danger))),
              ],
            ),
          ],
          if(validation.valid)...[
            const SizedBox(height:18),
            Text('A quick look',style:Theme.of(context).textTheme.titleMedium),
            const SizedBox(height:8),
            for(final row in validation.rows.take(3))
              Padding(
                padding:const EdgeInsets.only(bottom:7),
                child:Row(children:[
                  Container(width:7,height:7,decoration:const BoxDecoration(
                    color:AppColors.gold,shape:BoxShape.circle)),
                  const SizedBox(width:9),
                  Expanded(child:Text('${row['category']} · ${row['date']}',
                    overflow:TextOverflow.ellipsis)),
                  Text(_money(row['amount'],row['currency']??''),
                    style:const TextStyle(fontWeight:FontWeight.w700)),
                ]),
              ),
            if(validation.rows.length>3)
              Text('And ${validation.rows.length-3} more rows.',
                style:Theme.of(context).textTheme.bodySmall),
            const SizedBox(height:14),
            FilledButton.icon(
              onPressed:_working?null:_import,
              icon:const Icon(Icons.arrow_forward_rounded,size:18),
              label:const Text('Add these expenses'),
            ),
          ],
        ],
        ],
      ],
    ));
  }

  Widget _analytics() {
    final data=_insights;
    if(data==null) return const SizedBox.shrink();
    final currencies=data['currency_totals'] as List;
    final categories=data['categories'] as List;
    final months=data['months'] as List;
    final dateQuality=data['date_quality'];
    final suspiciousDates=dateQuality is Map &&
      dateQuality['suspected_day_month_inversion']==true;
    final history=data['recent_imports'] as List;
    final findings=deriveExpenseFindings(data);
    return Column(
      crossAxisAlignment:CrossAxisAlignment.start,
      children:[
        const SizedBox(height:26),
        const PilotSectionTitle('Recorded spending, at a glance',
          subtitle:'Only expenses posted to this BusinessPilot workspace.',
          icon:Icons.insights_rounded),
        const SizedBox(height:10),
        const PilotNotice('Partial coverage: these amounts include only '
          'posted BusinessPilot expense records, grouped by currency. '
          'Uploaded files awaiting accounting approval, external accounting '
          'systems, banks and POS records may be missing. Do not interpret '
          'these figures as complete business spending, cash flow or profit.'),
        const SizedBox(height:14),
        if(currencies.isEmpty)
          PilotCard(child:Column(children:[
            const Icon(Icons.stacked_bar_chart_rounded,
              size:34,color:AppColors.gold),
            const SizedBox(height:12),
            Text('No expenses here yet',
              style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:5),
            Text('Add a file above to see where your money went.',
              textAlign:TextAlign.center,
              style:Theme.of(context).textTheme.bodySmall),
          ]))
        else...[
          LayoutBuilder(builder:(context,constraints){
            final width=constraints.maxWidth<520
              ?constraints.maxWidth
              :(constraints.maxWidth-12)/2;
            return Wrap(spacing:12,runSpacing:12,children:[
              for(final item in currencies)
                SizedBox(width:width,child:PilotMetric(
                  label:'Total spent · ${item['count']} expenses',
                  value:_money(item['total'],'${item['currency']}'),
                  note:'Based on the files you added',
                  icon:Icons.account_balance_wallet_outlined)),
            ]);
          }),
          const SizedBox(height:8),
          Text('Different currencies are shown separately. '
            'This is spending, not profit.',
            style:Theme.of(context).textTheme.bodySmall),
          if(_vatSummary!=null && (_vatSummary!['totals'] as List).isNotEmpty)...[
            const SizedBox(height:16),
            PilotCard(child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                const PilotSectionTitle('VAT Breakdown',
                  subtitle:'VAT is shown separately from the amount used in spending reports.'),
                const SizedBox(height:12),
                for(final t in _vatSummary!['totals'] as List)...[
                  Text('${t['currency']} · ${t['count']} VAT expenses',
                    style:Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height:4),
                  Text('Before VAT: ${_money(t['net_total'],'${t['currency']}')}'),
                  Text('VAT: ${_money(t['vat_total'],'${t['currency']}')}'),
                  Text('Including VAT: ${_money(t['gross_total'],'${t['currency']}')}'),
                  Text('Spending uses: ${t['basis']=='gross'?'Including VAT':'Before VAT'}',
                    style:Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height:12),
                ],
                Text('These totals do not determine whether VAT can be reclaimed.',
                  style:Theme.of(context).textTheme.bodySmall),
              ],
            )),
          ],
          const SizedBox(height:23),
          PilotCard(background:AppColors.softBlue,child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              const PilotSectionTitle('What stands out',
                subtitle:'Simple things worth a closer look.',
                icon:Icons.lightbulb_outline_rounded),
              const SizedBox(height:10),
              if(findings.isEmpty)
                const Text('Add more expense records to see useful patterns.')
              else for(final finding in findings)...[
                const SizedBox(height:9),
                Text(finding.heading,style:Theme.of(context).textTheme.titleMedium),
                const SizedBox(height:4),
                Text(finding.explanation,style:Theme.of(context).textTheme.bodyMedium),
              ],
            ],
          )),
          const SizedBox(height:16),
          PilotCard(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              const PilotSectionTitle('What you spent money on',
                subtitle:'Your biggest spending categories first.'),
              const SizedBox(height:12),
              for(final item in categories.take(25))...[
                Padding(padding:const EdgeInsets.symmetric(vertical:9),
                  child:Row(children:[
                    Expanded(child:Column(
                      crossAxisAlignment:CrossAxisAlignment.start,
                      children:[
                        Text('${item['category']}',
                          style:const TextStyle(fontWeight:FontWeight.w700)),
                        Text('${item['count']} expenses · ${item['currency']}',
                          style:Theme.of(context).textTheme.bodySmall),
                      ])),
                    Text(_money(item['total'],'${item['currency']}'),
                      style:const TextStyle(fontWeight:FontWeight.w700)),
                  ])),
                const Divider(),
              ],
            ],
          )),
          const SizedBox(height:16),
          PilotCard(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              const PilotSectionTitle('Spending by month',
                subtitle:'Posted expense dates only; coverage and dates '
                  'are not independently verified.'),
              if(suspiciousDates)...[
                const SizedBox(height:10),
                const PilotNotice('Date quality warning: these recorded '
                  'expenses show a possible day/month inversion. '
                  'Some October purchases may have been stored as '
                  'February, March or other months. Monthly figures '
                  'are not reliable until the original Excel dates '
                  'have been checked and an audited correction approved.',
                  isError:true),
              ],
              const SizedBox(height:12),
              for(final item in months.take(36))
                Padding(padding:const EdgeInsets.symmetric(vertical:8),
                  child:Row(children:[
                    Expanded(child:Text('${item['month']}',
                      style:const TextStyle(fontWeight:FontWeight.w600))),
                    Text(_money(item['total'],'${item['currency']}'),
                      style:const TextStyle(fontWeight:FontWeight.w700)),
                  ])),
            ],
          )),
        ],
        const SizedBox(height:16),
        PilotCard(child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            const PilotSectionTitle('Files you have added',
              subtitle:'Your recent uploads and their results.'),
            const SizedBox(height:10),
            if(history.isEmpty)
              Text('No files added yet.',
                style:Theme.of(context).textTheme.bodySmall)
            else for(final item in history)
              Padding(padding:const EdgeInsets.symmetric(vertical:8),
                child:Row(children:[
                  const Icon(Icons.description_outlined,
                    color:AppColors.gold,size:19),
                  const SizedBox(width:10),
                  Expanded(child:Text('${item['file_name']}',
                    maxLines:1,overflow:TextOverflow.ellipsis)),
                  const SizedBox(width:8),
                  Text('+${item['imported']}',
                    style:const TextStyle(fontWeight:FontWeight.w700)),
                ])),
          ],
        )),
      ],
    );
  }

  Widget _progressPill(String number,String text,bool active)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:12,vertical:8),
    decoration:BoxDecoration(
      color:active?AppColors.softBlue:Colors.white,
      borderRadius:BorderRadius.circular(30),
      border:Border.all(color:active?AppColors.mint:AppColors.border),
    ),
    child:Row(mainAxisSize:MainAxisSize.min,children:[
      Text(number,style:TextStyle(
        color:active?AppColors.blue:AppColors.muted,
        fontWeight:FontWeight.w800,fontSize:12)),
      const SizedBox(width:7),
      Text(text,style:TextStyle(
        color:active?AppColors.navy:AppColors.muted,
        fontWeight:FontWeight.w600,fontSize:12)),
    ]),
  );

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const PilotSectionTitle('Expense Analysis',
        subtitle:'Import expenses safely and understand where the money goes.',
        icon:Icons.receipt_long_outlined),
      const SizedBox(height:18),
      Row(children:[
        _progressPill('1', 'Upload',true),
        const SizedBox(width:8),
        const Icon(Icons.arrow_forward_ios_rounded,
          size:12,color:AppColors.muted),
        const SizedBox(width:8),
        _progressPill('2','Review',_grid!=null),
      ]),
      const SizedBox(height:18),
      PilotCard(child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,
        children:[
          const PilotSectionTitle('1. Add your expense file',
            subtitle:'Choose an Excel (.xlsx) or CSV (.csv) file with expenses. '
              'Up to 100 rows per worksheet.',
            icon:Icons.cloud_upload_outlined),
          const SizedBox(height:16),
          Wrap(spacing:10,runSpacing:10,children:[
            FilledButton.icon(
              onPressed:_working?null:_pick,
              icon:const Icon(Icons.add_rounded,size:19),
              label:const Text('Choose a file')),
            OutlinedButton.icon(
              onPressed:_working||_loading?null:_refresh,
              icon:const Icon(Icons.refresh_rounded,size:18),
              label:const Text('Refresh')),
          ]),
        ],
      )),
      if(_loading||_working)...[
        const SizedBox(height:12),
        const LinearProgressIndicator(minHeight:2),
      ],
      if(_error!=null)...[
        const SizedBox(height:12),
        PilotNotice(_error!,isError:true),
      ],
      if(_notice!=null)...[
        const SizedBox(height:12),
        PilotNotice(_notice!),
      ],
      if(_grid!=null && _vatPreview?.valid==true &&
          _vatOverlapCandidates.isNotEmpty)...[
        const SizedBox(height:12),
        PilotCard(child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,
          children:[
            const PilotSectionTitle('Resolve possible duplicate purchases',
              subtitle:'The import is paused. Compare the matching '
                'receipts here before proceeding.',
              icon:Icons.fact_check_outlined),
            const SizedBox(height:8),
            for(final candidate in _vatOverlapCandidates)
              if(candidate['code']=='possible_within_file_overlap' &&
                 candidate['row'] is int &&
                 candidate['matching_source_row'] is int)
                Padding(padding:const EdgeInsets.only(top:8),
                  child:OutlinedButton.icon(
                    key:ValueKey('vat_review_row_${candidate['row']}'),
                    onPressed:_working?null:()=>_reviewVatOverlap(candidate),
                    icon:const Icon(Icons.receipt_long_outlined),
                    label:Text('Compare row ${candidate['row']} with '
                      'row ${candidate['matching_source_row']}'),
                  )),
            if(_vatReadyForReviewedImport)
              Padding(padding:const EdgeInsets.only(top:12),
                child:OutlinedButton.icon(
                  key:const ValueKey('vat_import_after_reconciliation'),
                  onPressed:_working||_vatDateWarning?.suspicious==true||
                    _vatPeriodBlocked?null:_importVatAfterReview,
                  icon:const Icon(Icons.verified_user_outlined),
                  label:const Text('Review approved import'),
                )),
            const SizedBox(height:8),
            const Text('Mark purchases as separate only with supporting '
              'receipts or references. Saving a review decision never '
              'posts financial records.'),
          ],
        )),
      ],
      if(_grid!=null)...[
        const SizedBox(height:16),
        _preview(),
      ],
      _analytics(),
    ]);
  }
}
