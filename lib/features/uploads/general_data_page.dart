import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/pilot_ui.dart';
import '../../core/theme/app_theme.dart';
import 'business_file_reader.dart';
import 'universal_data_assessment.dart';
import 'universal_data_mapping.dart';
import 'dataset_corrections_panel.dart';

typedef GenericUploadPicker = Future<({String name,List<int> bytes})?> Function();
typedef GenericDatasetSaver = Future<Map<String,dynamic>> Function(
  String filename,String worksheet,List<String> columns,List<List<String>> rows);
typedef GenericDatasetLister = Future<Map<String,dynamic>> Function();
typedef GenericDatasetDeleter = Future<Map<String,dynamic>> Function(String id);
typedef GenericDatasetReviewer = Future<Map<String,dynamic>> Function(
  String datasetId, DatasetKind kind, DecimalConvention convention,
  List<DataRole> roles);
typedef GenericDatasetReviewLister = Future<Map<String,dynamic>> Function();

class GeneralDataPage extends StatefulWidget {
  const GeneralDataPage({
    super.key,required this.businessId,
    this.picker,this.save,this.list,this.delete,this.review,this.reviewList,
  });
  final String businessId;
  final GenericUploadPicker? picker;
  final GenericDatasetSaver? save;
  final GenericDatasetLister? list;
  final GenericDatasetDeleter? delete;
  final GenericDatasetReviewer? review;
  final GenericDatasetReviewLister? reviewList;

  @override
  State<GeneralDataPage> createState()=>_GeneralDataPageState();
}

class _GeneralDataPageState extends State<GeneralDataPage> {
  ParsedUpload? _file;
  String? _sheet;
  List<Map<String,dynamic>> _saved=[];
  List<Map<String,dynamic>> _reviews=[];
  bool _reviewUnavailable=false;
  bool _loading=false, _saving=false;
  String? _error,_notice;
  DatasetKind? _confirmedKind;
  DecimalConvention _decimalConvention=DecimalConvention.dot;
  final Map<int,DataRole> _roles={};

  @override
  void initState(){super.initState();_refresh();}
  @override
  void didUpdateWidget(covariant GeneralDataPage old){
    super.didUpdateWidget(old);
    if(old.businessId!=widget.businessId){
      _file=null;_sheet=null;_saved=[];_reviews=[];
      _reviewUnavailable=false;
      _confirmedKind=null;_roles.clear();
      _decimalConvention=DecimalConvention.dot;
      _refresh();
    }
  }

  Future<({String name,List<int> bytes})?> _pickNative()async{
    final selection=await FilePicker.pickFiles(
      type:FileType.custom,allowedExtensions:['csv','xlsx'],
      allowMultiple:false,withData:true);
    if(selection==null||selection.files.isEmpty)return null;
    final file=selection.files.single;
    if(file.bytes==null) {
      throw const FormatException('We could not read this file on your device.');
    }
    return (name:file.name,bytes:file.bytes!);
  }

  Future<Map<String,dynamic>> _listNative()async{
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Not signed in');
    final data=await client.rpc('get_business_uploaded_datasets',
      params:{'p_business_id':widget.businessId});
    if(data is! Map)throw const FormatException('Invalid list response');
    return Map<String,dynamic>.from(data);
  }

  Future<Map<String,dynamic>> _saveNative(
      String file,String sheet,List<String> names,List<List<String>> rows)async{
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Not signed in');
    final data=await client.rpc('save_business_uploaded_dataset',params:{
      'p_business_id':widget.businessId,'p_file_name':file,
      'p_sheet_name':sheet,'p_columns':names,'p_rows':rows,
    });
    if(data is! Map)throw const FormatException('Invalid save response');
    return Map<String,dynamic>.from(data);
  }

  Future<Map<String,dynamic>> _reviewNative(
      String id,DatasetKind kind,DecimalConvention decimal,
      List<DataRole> roles)async{
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Not signed in');
    final data=await client.rpc('save_business_dataset_review',params:{
      'p_business_id':widget.businessId,'p_dataset_id':id,
      'p_dataset_kind':kind.name,'p_decimal_convention':decimal.name,
      'p_column_roles':roles.map((r)=>r.name).toList(),
    });
    if(data is! Map)throw const FormatException('Invalid review response');
    return Map<String,dynamic>.from(data);
  }

  Future<Map<String,dynamic>> _reviewListNative()async{
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Not signed in');
    final data=await client.rpc('get_business_dataset_reviews',params:{
      'p_business_id':widget.businessId,
    });
    if(data is! Map)throw const FormatException('Invalid review list');
    return Map<String,dynamic>.from(data);
  }

  Future<Map<String,dynamic>> _deleteNative(String id)async{
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Not signed in');
    final data=await client.rpc('delete_business_uploaded_dataset',params:{
      'p_business_id':widget.businessId,'p_dataset_id':id,
    });
    if(data is! Map)throw const FormatException('Invalid delete response');
    return Map<String,dynamic>.from(data);
  }

  Future<void> _refresh({bool preserveMessage=false})async{
    if(!mounted)return;
    setState((){
      _loading=true;
      if(!preserveMessage)_error=null;
    });
    try{
      final raw=await (widget.list??_listNative)();
      if(raw['success']!=true||raw['read_only']!=true||
        raw['database_writes']!=0||raw['datasets'] is! List){
        throw const FormatException('Invalid upload list');
      }
      final datasets=<Map<String,dynamic>>[];
      for(final value in raw['datasets'] as List){
        if(value is! Map)throw const FormatException('Invalid upload');
        final item=Map<String,dynamic>.from(value);
        if(item['id'] is! String||item['file_name'] is! String||
           item['row_count'] is! num||item['column_profile'] is! List||
           item['column_names'] is! List||item['sample'] is! List){
          throw const FormatException('Invalid upload fields');
        }
        datasets.add(item);
      }
      final reviewed=<Map<String,dynamic>>[];
      var reviewUnavailable=false;
      if(widget.list==null || widget.reviewList!=null){
        try{
          final rawReviews=await (widget.reviewList??_reviewListNative)();
          if(rawReviews['success']!=true || rawReviews['read_only']!=true ||
             rawReviews['database_writes']!=0 || rawReviews['reviews'] is! List){
            throw const FormatException('Invalid reviewed data list');
          }
          for(final value in rawReviews['reviews'] as List){
            if(value is! Map)throw const FormatException('Invalid reviewed data');
            final item=Map<String,dynamic>.from(value);
            if(item['id'] is! String || item['dataset_kind'] is! String ||
               item['accepted_rows'] is! int || item['quarantined_rows'] is! int ||
               item['file_name'] is! String){
              throw const FormatException('Invalid reviewed data fields');
            }
            reviewed.add(item);
          }
        }catch(_){
          // The review RPC may not exist in an older environment.
          // Never hide previously saved original files as a result.
          reviewUnavailable=true;
        }
      }
      if(mounted){
        setState((){
          _saved=datasets;_reviews=reviewed;
          _reviewUnavailable=reviewUnavailable;
        });
      }
    }catch(_){
      if(mounted){
        setState((){
          _saved=[];_reviews=[];_reviewUnavailable=false;
          _error='We could not load your saved files. Try Refresh.';
        });
      }
    }finally{
      if(mounted)setState(()=>_loading=false);
    }
  }

  Future<void> _pick()async{
    if(_saving||_loading)return;
    try{
      final result=await (widget.picker??_pickNative)();
      if(result==null)return;
      final file=parseBusinessFile(result.name,result.bytes);
      if(!mounted)return;
      setState((){
        _file=file;_sheet=file.sheets.first.name;
        _confirmedKind=null;_roles.clear();
        _decimalConvention=DecimalConvention.dot;
        _error=null;_notice='Check this file before saving it.';
      });
    }catch(e){
      if(!mounted)return;
      setState((){
        _file=null;_sheet=null;
        _confirmedKind=null;_roles.clear();
        _error=e is FormatException?e.message:
          'We could not open this file. Please try another CSV or Excel file.';
      });
    }
  }

  UploadSheet? get _selected{
    final file=_file;
    if(file==null)return null;
    for(final sheet in file.sheets){
      if(sheet.name==_sheet)return sheet;
    }
    return null;
  }

  Future<void> _save()async{
    if(_saving||_loading)return;
    final file=_file, sheet=_selected;
    if(file==null||sheet==null)return;
    final columns=sheet.rows.first;
    final values=sheet.rows.skip(1).toList(growable:false);
    if(values.isEmpty)return;
    final assessment=assessDataset(columns,values);
    final roles=List<DataRole>.generate(columns.length,
      (i)=>_roles[i]??assessment.columns[i].role);
    if(!validColumnRoles(roles)){
      setState(()=>_error='Resolve conflicting column roles before saving.');
      return;
    }
    final selectedKind=_confirmedKind;
    final decimal=_decimalConvention;
    // Only save the selected worksheet, never every sheet silently.
    final approved=await showDialog<bool>(context:context,builder:(context)=>
      AlertDialog(
        title:const Text('Save this data?'),
        content:Text('Save ${values.length} rows from "${sheet.name}"? '
          'These records will not be added to sales, expenses or profit. '
          'If a data type was confirmed, a separate versioned review will be '
          'saved. No financial records are posted. You can delete this file later.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(context,false),
            child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(context,true),
            child:const Text('Save data')),
        ],
      ));
    if(approved!=true||!mounted)return;
    setState((){
      _saving=true;_error=null;_notice=null;
    });
    try{
      final result=await (widget.save??_saveNative)(
        file.filename,sheet.name,columns,values);
      if(result['success']!=true||result['already_saved'] is! bool||
        result['row_count']!=values.length||
        result['dataset_id'] is! String){
        throw const FormatException('Upload response could not be verified');
      }
      String? reviewMessage;
      if(selectedKind!=null){
        try{
          final review=await (widget.review??_reviewNative)(
            result['dataset_id'] as String,selectedKind,decimal,roles);
          if(review['success']!=true || review['already_reviewed'] is! bool ||
             review['review_id'] is! String ||
             review['accepted_rows'] is! num ||
             review['quarantined_rows'] is! num ||
             review['duplicate_rows'] is! num){
            throw const FormatException('Unverified review response');
          }
          reviewMessage='Mapped review saved: '
            '${review['accepted_rows']} reviewed, '
            '${review['quarantined_rows']} quarantined. '
            'No accounting entries were posted.';
        }catch(_){
          reviewMessage='Original data was saved, but the mapping review '
            'was not confirmed. Upload the same file to retry safely.';
        }
      }
      if(!mounted)return;
      setState((){
        _file=null;_sheet=null;
        _confirmedKind=null;_roles.clear();
        _notice=reviewMessage ?? (result['already_saved']==true
          ?'This data is already saved. Nothing was copied twice.'
          :'Your data has been saved. It is ready for review.');
      });
      await _refresh(preserveMessage:true);
    }catch(_){
      if(mounted){
        setState((){
          _error='We could not confirm the save. Check your saved files before trying again.';
        });
      }
      await _refresh(preserveMessage:true);
    }finally{
      if(mounted)setState(()=>_saving=false);
    }
  }

  Future<void> _delete(String id,String name)async{
    if(_saving||_loading)return;
    final approved=await showDialog<bool>(context:context,builder:(context)=>
      AlertDialog(
        title:const Text('Delete this uploaded file?'),
        content:Text('Remove "$name" from BusinessPilot? '
          'This cannot be undone. It will not change your approved sales.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(context,false),
            child:const Text('Keep file')),
          FilledButton(onPressed:()=>Navigator.pop(context,true),
            child:const Text('Delete file')),
        ],
      ));
    if(approved!=true||!mounted)return;
    setState(()=>_saving=true);
    try{
      final result=await (widget.delete??_deleteNative)(id);
      if(result['success']!=true||result['deleted']!=true){
        throw const FormatException('Delete failed');
      }
      if(!mounted)return;
      setState(()=>_notice='The uploaded data was deleted.');
      await _refresh(preserveMessage:true);
    }catch(_){
      if(mounted){
        setState(()=>
          _error='We could not delete this file. Refresh and try again.');
      }
    }finally{
      if(mounted)setState(()=>_saving=false);
    }
  }

  Widget _preview(){
    final file=_file,sheet=_selected;
    if(file==null||sheet==null)return const SizedBox.shrink();
    final columns=sheet.rows.first;
    final rows=sheet.rows.skip(1).toList(growable:false);
    final assessment=assessDataset(columns,rows);
    final mappedRoles=List<DataRole>.generate(columns.length,
      (i)=>_roles[i]??assessment.columns[i].role);
    final mappingValid=validColumnRoles(mappedRoles);
    final review=mappingValid
      ?reviewMappedRows(columns,rows,mappedRoles,_decimalConvention)
      :null;
    final proposedExamples=<String>[];
    if(review!=null){
      for(var i=0;i<rows.length;i++){
        for(var j=0;j<columns.length;j++){
          if(rows[i][j]!=review.normalizedRows[i][j] &&
             proposedExamples.length<20){
            proposedExamples.add('Row ${i+2} · ${columns[j]}: '
              '"${rows[i][j]}" → "${review.normalizedRows[i][j]}"');
          }
        }
      }
    }
    final missing=List<int>.generate(columns.length,(index)=>
      rows.where((row)=>row[index].trim().isEmpty).length);
    return PilotCard(child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        const PilotSectionTitle('Review Your Data',
          subtitle:'A quick look before you save. No financial numbers are assumed.',
          icon:Icons.fact_check_outlined),
        const SizedBox(height:12),
        if(file.sheets.length>1)
          DropdownButtonFormField<String>(
            value:_sheet,
            isExpanded:true,
            decoration:const InputDecoration(labelText:'Worksheet'),
            items:[
              for(final option in file.sheets)
                DropdownMenuItem(value:option.name,child:Text(option.name)),
            ],
            onChanged:_saving?null:(name)=>setState((){
              _sheet=name;
              _confirmedKind=null;_roles.clear();
              _decimalConvention=DecimalConvention.dot;
            }),
          ),
        const SizedBox(height:12),
        Wrap(spacing:9,runSpacing:9,children:[
          Chip(label:Text('${rows.length} rows')),
          Chip(label:Text('${columns.length} columns')),
          Chip(label:Text('${missing.where((count)=>count>0).length} fields with gaps')),
        ]),
        const SizedBox(height:12),
        Container(
          width:double.infinity,
          padding:const EdgeInsets.all(15),
          decoration:BoxDecoration(
            color:AppColors.softBlue,
            borderRadius:BorderRadius.circular(14)),
          child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('Detected: ${assessment.kindLabel}',
                style:Theme.of(context).textTheme.titleMedium),
              const SizedBox(height:5),
              Text(assessment.confident
                ?'Suggested from column names — confirm the file purpose before financial analysis.'
                :'This file could represent several types of business records. Its purpose is not yet confirmed.',
                style:Theme.of(context).textTheme.bodySmall),
              const SizedBox(height:9),
              Text('Safe to examine now',
                style:Theme.of(context).textTheme.labelLarge),
              for(final item in assessment.eligibleAnalyses)
                Text('• $item',style:Theme.of(context).textTheme.bodySmall),
              const SizedBox(height:9),
              Text('Not calculated yet',
                style:Theme.of(context).textTheme.labelLarge),
              for(final item in assessment.blockedAnalyses)
                Text('• $item',style:Theme.of(context).textTheme.bodySmall),
              if(assessment.issues.isNotEmpty)...[
                const SizedBox(height:9),
                Text('Needs review',
                  style:Theme.of(context).textTheme.labelLarge),
                for(final issue in assessment.issues.take(8))
                  Text('• ${issue.message} (${issue.count})',
                    style:Theme.of(context).textTheme.bodySmall),
                if(assessment.issues.length>8)
                  Text('Plus ${assessment.issues.length-8} other checks',
                    style:Theme.of(context).textTheme.bodySmall),
              ],
            ]),
        ),
        if(columns.contains('VAT') &&
           columns.contains('INV AMT') &&
           columns.contains('TOT AMOUNT'))...[
          const SizedBox(height:12),
          const PilotNotice('VAT expense worksheet detected. '
            'This generic preview does not verify that before-VAT '
            '+ VAT equals the total or determine tax recoverability. '
            'Review the VAT cell values below and use the dedicated '
            'VAT Expense Report for financial posting.'),
        ],
        if(columns.any((c)=>c=='DATE') &&
            rows.any((r)=>r.isNotEmpty &&
              RegExp(r'^\d{4}-\d{2}-\d{2}T').hasMatch(r.first)))...[
          const SizedBox(height:8),
          const PilotNotice('Dates contain timestamps. Select a date '
            'interpretation and timezone before using time-based analysis.'),
        ],
        const SizedBox(height:18),
        Text('Confirm what this file contains',
          style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:8),
        DropdownButtonFormField<DatasetKind>(
          key:ValueKey('dataset_kind_${sheet.name}'),
          value:_confirmedKind,
          isExpanded:true,
          decoration:const InputDecoration(
            labelText:'Dataset type (your confirmation)',
            helperText:'Detected type is a suggestion, not a final classification.'),
          hint:const Text('Choose the record type'),
          items:[
            for(final kind in DatasetKind.values)
              DropdownMenuItem(value:kind,child:Text(kind.name)),
          ],
          onChanged:_saving?null:(value)=>setState(()=>_confirmedKind=value),
        ),
        const SizedBox(height:12),
        DropdownButtonFormField<DecimalConvention>(
          key:ValueKey('decimal_convention_${sheet.name}'),
          value:_decimalConvention,
          isExpanded:true,
          decoration:const InputDecoration(
            labelText:'Number format (review only)'),
          items:const [
            DropdownMenuItem(value:DecimalConvention.dot,
              child:Text('1,234.50 — dot decimal')),
            DropdownMenuItem(value:DecimalConvention.comma,
              child:Text('1.234,50 — comma decimal')),
          ],
          onChanged:_saving?null:(value){
            if(value!=null)setState(()=>_decimalConvention=value);
          },
        ),
        const SizedBox(height:12),
        ExpansionTile(
          title:const Text('Review column meanings'),
          subtitle:const Text('Check suggested roles; nothing is changed in the uploaded file'),
          tilePadding:EdgeInsets.zero,
          children:[
            for(var i=0;i<columns.length;i++)
              Padding(
                padding:const EdgeInsets.only(bottom:10),
                child:Row(children:[
                  Expanded(flex:2,child:Text(columns[i],
                    overflow:TextOverflow.ellipsis)),
                  const SizedBox(width:10),
                  Expanded(flex:3,child:DropdownButtonFormField<DataRole>(
                    key:ValueKey('column_role_${sheet.name}_$i'),
                    value:mappedRoles[i],
                    isExpanded:true,
                    decoration:const InputDecoration(isDense:true),
                    items:[
                      for(final role in DataRole.values)
                        DropdownMenuItem(value:role,
                          child:Text(role.name)),
                    ],
                    onChanged:_saving?null:(value){
                      if(value!=null)setState(()=>_roles[i]=value);
                    },
                  )),
                ]),
              ),
          ],
        ),
        const SizedBox(height:10),
        PilotNotice(_confirmedKind==null
          ?'Select a dataset type to confirm its meaning. This does not post financial records.'
          :'Selected: ${_confirmedKind!.name}. Your choice is saved as a '
           'separate review only when you select Save original data. '
           'No financial records are posted.'),
        const SizedBox(height:9),
        if(!mappingValid)
          const PilotNotice('Conflicting column roles: only one date, currency, customer, supplier and status column can be assigned.',
            isError:true)
        else if(review!=null)...[
          Text('Proposed cleanup: ${review.changedCells} trimmed or normalized cells · ${review.issues.length} issues',
            style:Theme.of(context).textTheme.bodyMedium),
          if(review.issues.isNotEmpty)
            ExpansionTile(
              initiallyExpanded:true,
              title:const Text('Values needing correction'),
              subtitle:Text('${review.issues.length} flagged cells. '
                'Showing the first ${min(review.issues.length,20)} '
                'with exact source values; no automatic changes.'),
              children:[
                for(final issue in review.issues.take(20))
                  Padding(padding:const EdgeInsets.symmetric(vertical:5),
                    child:Column(
                      crossAxisAlignment:CrossAxisAlignment.start,
                      children:[
                        Text('Row ${issue.rowNumber} · ${issue.column}',
                          style:Theme.of(context).textTheme.labelLarge),
                        Text('Source value: "${issue.originalValue}"',
                          maxLines:2,overflow:TextOverflow.ellipsis),
                        Text(issue.message,
                          style:Theme.of(context).textTheme.bodySmall),
                      ],
                    )),
              ],
            ),
          if(review.changedCells>0)
            ExpansionTile(
              title:const Text('Preview proposed values'),
              subtitle:Text('Showing the first ${proposedExamples.length} '
                'of ${review.changedCells} changes. Original file unchanged.'),
              children:[
                for(final proposal in proposedExamples)
                  Padding(padding:const EdgeInsets.symmetric(vertical:4),
                    child:Text(proposal)),
                if(review.changedCells>proposedExamples.length)
                  Text('And ${review.changedCells-proposedExamples.length} '
                    'more proposed changes'),
              ],
            ),
        ],
        const SizedBox(height:12),
        ExpansionTile(
          title:const Text('Preview and data quality'),
          subtitle:const Text('Blank-cell counts only; these do not confirm that values are valid'),
          initiallyExpanded:false,
          tilePadding:EdgeInsets.zero,
          children:[
            for(var i=0;i<min(columns.length,15);i++)
              Padding(padding:const EdgeInsets.symmetric(vertical:6),
                child:Row(children:[
                  Expanded(child:Text(columns[i],
                    overflow:TextOverflow.ellipsis)),
                  Text(missing[i]==0?'No blanks':'${missing[i]} blank',
                    style:Theme.of(context).textTheme.bodySmall),
                ])),
            if(columns.length>15)
              Text('And ${columns.length-15} more columns',
                style:Theme.of(context).textTheme.bodySmall),
            const SizedBox(height:12),
            Text('Sample rows',style:Theme.of(context).textTheme.titleMedium),
            for(final row in rows.take(3))
              Padding(padding:const EdgeInsets.only(top:7),
                child:Text(row.take(3).join(' · '),
                  overflow:TextOverflow.ellipsis,
                  style:Theme.of(context).textTheme.bodySmall)),
            const SizedBox(height:10),
          ],
        ),
        const SizedBox(height:16),
        FilledButton.icon(
          onPressed:_saving?null:_save,
          icon:const Icon(Icons.save_outlined,size:18),
          label:const Text('Save original data (not cleaned)')),
      ],
    ));
  }

  /// One dataset may have several immutable mapping versions. Count only
  /// the latest review for each dataset, not every historical review.
  Widget _reviewSummary(){
    final unique=<String,Map<String,dynamic>>{};
    for(final entry in _reviews){
      final id=entry['dataset_id'];
      if(id is String && !unique.containsKey(id)) unique[id]=entry;
    }
    final types=<String,int>{};
    var needingCorrection=0;
    for(final entry in unique.values){
      final kind=entry['dataset_kind'] as String;
      types[kind]=(types[kind]??0)+1;
      if((entry['quarantined_rows'] as int)>0) needingCorrection++;
    }
    return PilotCard(child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Data Coverage',style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:4),
        Text('${unique.length} distinct reviewed datasets · '
          '$needingCorrection with rows needing correction',
          style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:12),
        Wrap(spacing:8,runSpacing:8,children:[
          for(final entry in types.entries)
            Chip(label:Text('${entry.key}: ${entry.value} file(s)')),
        ]),
        const SizedBox(height:10),
        Text('These are source counts, not sales, spending or profit. '
          'Overlapping files are not added together.',
          style:Theme.of(context).textTheme.bodySmall),
      ],
    ));
  }

  Widget _dataset(Map<String,dynamic> item){
    final id=item['id'] as String;
    final name=item['file_name'] as String;
    final profile=item['column_profile'] as List;
    return Container(
      padding:const EdgeInsets.symmetric(vertical:12),
      decoration:const BoxDecoration(border:Border(
        bottom:BorderSide(color:AppColors.border))),
      child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          const Icon(Icons.table_chart_outlined,size:20,color:AppColors.blue),
          const SizedBox(width:10),
          Expanded(child:Text(name,
            style:Theme.of(context).textTheme.titleMedium,
            maxLines:1,overflow:TextOverflow.ellipsis)),
          IconButton(
            tooltip:'Delete uploaded data',
            onPressed:_saving||_loading?null:()=>_delete(id,name),
            icon:const Icon(Icons.delete_outline,size:19)),
        ]),
        Text('${item['row_count']} rows · ${(item['column_names'] as List).length} columns · '
          '${item['sheet_name']}',
          style:Theme.of(context).textTheme.bodySmall),
        const SizedBox(height:6),
        for(final p in profile.take(5))
          if(p is Map)
            Text('${p['column']}: ${p['filled_rows']} filled, '
              '${p['missing_rows']} missing',
              style:Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }

  @override
  Widget build(BuildContext context)=>Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      const PilotSectionTitle('Explore Other Business Data',
        subtitle:'Upload a table from your business, even if it is not a list '
          'of expenses. We will check missing information and keep it separate '
          'from your financial totals.',
        icon:Icons.table_view_outlined),
      const SizedBox(height:14),
      PilotCard(child:Padding(
        padding:const EdgeInsets.symmetric(vertical:12),
        child:Column(children:[
          Container(
            padding:const EdgeInsets.all(13),
            decoration:const BoxDecoration(
              color:AppColors.softBlue,shape:BoxShape.circle),
            child:const Icon(Icons.file_upload_outlined,
              color:AppColors.blue,size:26),
          ),
          const SizedBox(height:13),
          Text('Choose your business file',
            style:Theme.of(context).textTheme.titleLarge),
          const SizedBox(height:6),
          Text('CSV or Excel · up to 100 rows per sheet · 1 MB',
            textAlign:TextAlign.center,
            style:Theme.of(context).textTheme.bodySmall),
          const SizedBox(height:17),
          FilledButton.icon(
            onPressed:_saving||_loading?null:_pick,
            icon:const Icon(Icons.upload_file_outlined,size:18),
            label:const Text('Choose CSV or Excel')),
        ]),
      )),
      if(_loading||_saving)...[
        const SizedBox(height:10),
        const LinearProgressIndicator(minHeight:2),
      ],
      if(_error!=null)...[
        const SizedBox(height:10),PilotNotice(_error!,isError:true),
      ],
      if(_notice!=null)...[
        const SizedBox(height:10),PilotNotice(_notice!),
      ],
      if(_reviewUnavailable)...[
        const SizedBox(height:10),
        const PilotNotice(
          'Original uploaded files are still available, but cleaned '
          'review history is not available in this environment.'),
      ],
      if(_file!=null)...[
        const SizedBox(height:14),_preview(),
      ],
      const SizedBox(height:18),
      if(_reviews.isNotEmpty)...[
        _reviewSummary(),
        const SizedBox(height:12),
        PilotCard(child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('Reviewed Datasets',style:Theme.of(context).textTheme.titleLarge),
            const SizedBox(height:8),
            for(final item in _reviews.take(10))
              Padding(padding:const EdgeInsets.symmetric(vertical:8),
                child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text('${item['file_name']} · ${item['dataset_kind']}',
                    style:Theme.of(context).textTheme.titleMedium),
                  Text('${item['accepted_rows']} reviewed · '
                    '${item['quarantined_rows']} quarantined · '
                    '${item['duplicate_rows']} exact duplicates',
                    style:Theme.of(context).textTheme.bodySmall),
                  ExpansionTile(
                    key:ValueKey('correct_review_${item['id']}'),
                    tilePadding:EdgeInsets.zero,
                    title:const Text('Inspect and correct rows'),
                    subtitle:const Text('Revalidate without changing source data'),
                    children:[
                      DatasetCorrectionsPanel(
                        key:ValueKey('correction_panel_${item['id']}'),
                        businessId:widget.businessId,
                        reviewId:item['id'] as String,
                        onReviewChanged:()=>_refresh(preserveMessage:true)),
                    ],
                  ),
                ])),
            const PilotNotice('Reviewed data is isolated from accounting totals until validation and reconciliation.'),
          ],
        )),
        const SizedBox(height:18),
      ],
      PilotCard(child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Expanded(child:Text('Saved Data Files',
              style:Theme.of(context).textTheme.titleLarge)),
            TextButton.icon(
              onPressed:_saving||_loading?null:_refresh,
              icon:const Icon(Icons.refresh,size:17),
              label:const Text('Refresh')),
          ]),
          const SizedBox(height:5),
          if(_saved.isEmpty)
            const Text('No other files saved yet.')
          else for(final item in _saved)_dataset(item),
        ],
      )),
    ]);
}
