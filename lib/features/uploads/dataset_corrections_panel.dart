import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme/pilot_ui.dart';
import 'safe_dataset_insights.dart';

typedef DatasetDetailLoader = Future<Map<String,dynamic>> Function(String reviewId);
typedef DatasetCorrectionSaver = Future<Map<String,dynamic>> Function(
  String reviewId,List<Map<String,dynamic>> corrections);

/// Explicit edit-and-revalidate workflow for reviewed datasets.
///
/// Every correction targets an original source row number and column index.
/// No operation writes to accounting ledgers; the server creates an immutable
/// review revision and recalculates duplicates and invalid numeric values.
class DatasetCorrectionsPanel extends StatefulWidget {
  const DatasetCorrectionsPanel({
    super.key,required this.businessId,required this.reviewId,
    this.loadDetail,this.saveCorrections,this.onReviewChanged,
  });
  final String businessId;
  final String reviewId;
  final DatasetDetailLoader? loadDetail;
  final DatasetCorrectionSaver? saveCorrections;
  final VoidCallback? onReviewChanged;

  @override
  State<DatasetCorrectionsPanel> createState()=>_DatasetCorrectionsPanelState();
}

class _DatasetCorrectionsPanelState extends State<DatasetCorrectionsPanel> {
  bool _loading=false, _saving=false;
  Map<String,dynamic>? _detail;
  final Map<String,String> _edits={};
  String? _error, _notice;

  @override
  void initState(){super.initState();_load();}

  @override
  void didUpdateWidget(covariant DatasetCorrectionsPanel oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.businessId!=widget.businessId ||
       oldWidget.reviewId!=widget.reviewId){
      _detail=null;_edits.clear();_load();
    }
  }

  Future<Map<String,dynamic>> _loadNative(String id)async{
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Not signed in');
    final result=await client.rpc('get_business_dataset_review_detail',params:{
      'p_business_id':widget.businessId,'p_review_id':id,
    });
    if(result is! Map)throw const FormatException('Invalid review detail');
    return Map<String,dynamic>.from(result);
  }

  Future<Map<String,dynamic>> _saveNative(
      String id,List<Map<String,dynamic>> corrections)async{
    final client=Supabase.instance.client;
    if(client.auth.currentSession==null)throw StateError('Not signed in');
    final result=await client.rpc('save_business_dataset_corrections',params:{
      'p_business_id':widget.businessId,'p_review_id':id,
      'p_corrections':corrections,
    });
    if(result is! Map)throw const FormatException('Invalid correction result');
    return Map<String,dynamic>.from(result);
  }

  Future<void> _load()async{
    if(!mounted)return;
    setState((){_loading=true;_error=null;});
    try{
      final result=await (widget.loadDetail??_loadNative)(widget.reviewId);
      if(result['success']!=true || result['read_only']!=true ||
        result['database_writes']!=0 || result['no_financial_posting']!=true ||
        result['rows'] is! List || result['column_names'] is! List ||
        result['current_corrections'] is! List ||
        result['accepted_rows'] is! num || result['quarantined_rows'] is! num){
        throw const FormatException('Unverified review detail');
      }
      final edits=<String,String>{};
      for(final value in result['current_corrections'] as List){
        if(value is! Map ||
          value['row'] is! int || value['column'] is! int ||
          value['value'] is! String){
          throw const FormatException('Unverified corrections');
        }
        edits['${value['row']}:${value['column']}']=value['value'] as String;
      }
      if(!mounted)return;
      setState((){_detail=result;_edits..clear()..addAll(edits);});
    }catch(_){
      if(mounted)setState(()=>_error='Could not load row corrections. Refresh and try again.');
    }finally{
      if(mounted)setState(()=>_loading=false);
    }
  }

  Future<void> _save()async{
    if(_saving||_loading||_detail==null)return;
    final corrections=<Map<String,dynamic>>[];
    for(final entry in _edits.entries){
      final parts=entry.key.split(':');
      if(parts.length!=2)continue;
      corrections.add({'row':int.parse(parts[0]),
        'column':int.parse(parts[1]),'value':entry.value});
    }
    final approved=await showDialog<bool>(context:context,builder:(ctx)=>
      AlertDialog(
        title:const Text('Save corrections?'),
        content:Text('Recheck ${corrections.length} explicitly edited cells. '
          'A new review version will be saved. This will not post '
          'sales, expenses, invoices or other financial transactions.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),
            child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),
            child:const Text('Revalidate corrections')),
        ],
      ));
    if(approved!=true||!mounted)return;
    setState((){_saving=true;_error=null;_notice=null;});
    try{
      final result=await (widget.saveCorrections??_saveNative)(
        widget.reviewId,corrections);
      if(result['success']!=true || result['no_financial_posting']!=true ||
        result['correction_id'] is! String ||
        result['accepted_rows'] is! num ||
        result['quarantined_rows'] is! num){
        throw const FormatException('Correction response was not verified');
      }
      if(!mounted)return;
      setState(()=>_notice='${result['accepted_rows']} reviewed rows · '
        '${result['quarantined_rows']} rows still need correction. '
        'No financial records were posted.');
      await _load();
      widget.onReviewChanged?.call();
    }catch(_){
      if(mounted){
        setState(()=>_error='Corrections were not confirmed. '
          'Review saved versions before retrying.');
      }
    }finally{
      if(mounted)setState(()=>_saving=false);
    }
  }

  @override
  Widget build(BuildContext context){
    final detail=_detail;
    final insights=detail==null?null:SafeDatasetInsights.fromDetail(detail);
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      if(_loading||_saving)const LinearProgressIndicator(minHeight:2),
      if(_error!=null)PilotNotice(_error!,isError:true),
      if(_notice!=null)PilotNotice(_notice!),
      if(detail!=null)...[
        Text('${detail['accepted_rows']} reviewed · '
          '${detail['quarantined_rows']} quarantined',
          style:Theme.of(context).textTheme.titleMedium),
        const SizedBox(height:7),
        const Text('Edit the flagged cells below. Original upload values are '
          'preserved in the source dataset. No accounting totals will change.'),
        if(insights!=null)...[
          const SizedBox(height:10),
          Text('Available analysis: ${insights.kind} record coverage',
            style:Theme.of(context).textTheme.titleSmall),
          Text('${insights.reviewedCount} validated rows, '
            '${insights.quarantinedCount} excluded pending correction.',
            style:Theme.of(context).textTheme.bodySmall),
          if(insights.breakdown.isNotEmpty)...[
            const SizedBox(height:7),
            Text('Counts by ${insights.breakdownLabel}',
              style:Theme.of(context).textTheme.titleSmall),
            for(final entry in insights.breakdown.entries)
              Padding(padding:const EdgeInsets.symmetric(vertical:2),
                child:Text('${entry.key}: ${entry.value} records')),
          ],
          const SizedBox(height:6),
          const Text('Financial totals and cross-file comparisons remain '
            'unavailable until source-specific reconciliation.'),
        ],
        const SizedBox(height:12),
        ..._correctionFields(detail),
        const SizedBox(height:12),
        FilledButton.icon(
          onPressed:_saving||_loading?null:_save,
          icon:const Icon(Icons.fact_check_outlined),
          label:const Text('Save and revalidate corrections')),
      ],
    ]);
  }

  List<Widget> _correctionFields(Map<String,dynamic> detail){
    final rawRows=detail['rows'] as List;
    final headers=(detail['column_names'] as List).map((x)=>x.toString()).toList();
    final items=<Widget>[];
    var shown=0;
    for(final value in rawRows){
      if(value is! Map || value['status']!='quarantined')continue;
      final rowNum=value['source_row'];
      final cells=value['values'];
      if(rowNum is! int || cells is! List || cells.length!=headers.length)continue;
      shown++;
      final rowIssues=<String>[];
      final groups=detail['issues'];
      if(groups is List){
        for(final group in groups){
          if(group is! Map || group['row']!=rowNum || group['issues'] is! List)continue;
          for(final issue in group['issues'] as List){
            if(issue is Map && issue['message'] is String){
              rowIssues.add(issue['message'] as String);
            }
          }
        }
      }
      items.add(Padding(padding:const EdgeInsets.only(bottom:18),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Row $rowNum — requires review',
            style:Theme.of(context).textTheme.titleSmall),
          for(final message in rowIssues)
            Padding(padding:const EdgeInsets.symmetric(vertical:3),
              child:Text('Needs correction: $message',
                style:Theme.of(context).textTheme.bodySmall)),
          const SizedBox(height:8),
          for(var j=0;j<headers.length;j++)
            Padding(padding:const EdgeInsets.only(bottom:8),
              child:TextFormField(
                key:ValueKey('review_cell_${widget.reviewId}_${rowNum}_$j'),
                initialValue:_edits['$rowNum:$j']??cells[j].toString(),
                maxLength:1000,
                decoration:InputDecoration(
                  labelText:headers[j],counterText:'',
                  border:const OutlineInputBorder()),
                onChanged:(v)=>_edits['$rowNum:$j']=v,
              )),
        ])));
    }
    if(shown==0){
      items.add(const Text('All rows passed the current validation. '
        'A manual accounting approval is still required for financial analysis.'));
    }
    return items;
  }
}
