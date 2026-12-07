import 'package:flutter/material.dart';

import '../../core/theme/pilot_ui.dart';
import '../expenses/expense_insights_page.dart';
import 'general_data_page.dart';

/// File-first entry point. Provider integrations are intentionally not
/// part of the primary customer flow in this release.
class DataUploadCenter extends StatefulWidget {
  const DataUploadCenter({super.key,required this.businessId});
  final String businessId;

  @override
  State<DataUploadCenter> createState()=>_DataUploadCenterState();
}

class _DataUploadCenterState extends State<DataUploadCenter> {
  String _type='expenses';

  @override
  void didUpdateWidget(covariant DataUploadCenter oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.businessId!=widget.businessId){
      setState(()=>_type='expenses');
    }
  }

  @override
  Widget build(BuildContext context)=>Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      const PilotSectionTitle('Data Uploads',
        subtitle:'Add your business files. BusinessPilot will help you '
          'check them before saving.',
        icon:Icons.cloud_upload_outlined),
      const SizedBox(height:16),
      Wrap(spacing:9,runSpacing:9,children:[
        ChoiceChip(
          key:const ValueKey('upload_expenses_tab'),
          label:const Text('Expense records'),
          selected:_type=='expenses',
          onSelected:(value){if(value)setState(()=>_type='expenses');},
        ),
        ChoiceChip(
          key:const ValueKey('upload_other_tab'),
          label:const Text('Other business data'),
          selected:_type=='other',
          onSelected:(value){if(value)setState(()=>_type='other');},
        ),
      ]),
      const SizedBox(height:16),
      if(_type=='expenses')
        ExpenseInsightsPage(
          key:ValueKey('expense_${widget.businessId}'),
          businessId:widget.businessId)
      else
        GeneralDataPage(
          key:ValueKey('other_${widget.businessId}'),
          businessId:widget.businessId),
    ]);
}
