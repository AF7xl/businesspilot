import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/pilot_ui.dart';
import '../expenses/expense_insights_page.dart';
import 'general_data_page.dart';

/// All customer file workflows in one quiet workspace. Processing is unchanged.
class DataUploadCenter extends StatefulWidget {
  const DataUploadCenter({super.key,required this.businessId});
  final String businessId;
  @override
  State<DataUploadCenter> createState()=>_DataUploadCenterState();
}

class _DataUploadCenterState extends State<DataUploadCenter> {
  String _type='expenses';
  bool _showLegacyTools=false;

  @override
  void didUpdateWidget(covariant DataUploadCenter oldWidget){
    super.didUpdateWidget(oldWidget);
    if(oldWidget.businessId!=widget.businessId){
      _type='expenses';_showLegacyTools=false;
    }
  }

  @override
  Widget build(BuildContext context)=>Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      _header(),
      const SizedBox(height:17),
      PilotCard(child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          const PilotSectionTitle('Unified upload is being built',
            subtitle:'The future workspace accepts business files once and '
              'sends uncertain records to Data Doctor. '
              'No automatic financial posting.',
            icon:Icons.layers_outlined),
          const SizedBox(height:10),
          const PilotNotice('This is the foundation preview. '
            'The existing expense and general-file import tools remain '
            'available separately for staged testing only.'),
          const SizedBox(height:12),
          OutlinedButton.icon(
            key:const ValueKey('toggle_existing_import_tools'),
            onPressed:()=>setState(()=>_showLegacyTools=!_showLegacyTools),
            icon:Icon(_showLegacyTools
              ?Icons.expand_less:Icons.expand_more),
            label:Text(_showLegacyTools
              ?'Hide existing import tools'
              :'Show existing import tools'),
          ),
        ],
      )),
      if(_showLegacyTools)...[
      const SizedBox(height:24),
      const PilotSectionTitle('Existing import tools',
        subtitle:'Choose the kind of file you want to add.',
        icon:Icons.table_rows_outlined),
      const SizedBox(height:13),
      LayoutBuilder(builder:(context,layout){
        final compact=layout.maxWidth<620;
        final width=compact?layout.maxWidth:(layout.maxWidth-14)/2;
        return Wrap(spacing:14,runSpacing:14,children:[
          SizedBox(width:width,child:_choice(
            key:const ValueKey('upload_expenses_tab'),
            selected:_type=='expenses',
            icon:Icons.receipt_long_outlined,
            title:'Expense Records',
            detail:'Spending, bills and VAT expense sheets',
            onTap:()=>setState(()=>_type='expenses'))),
          SizedBox(width:width,child:_choice(
            key:const ValueKey('upload_other_tab'),
            selected:_type=='other',
            icon:Icons.dataset_outlined,
            title:'Other Business Data',
            detail:'Projects, customers and other tables',
            onTap:()=>setState(()=>_type='other'))),
        ]);
      }),
      const SizedBox(height:24),
      AnimatedSwitcher(
        duration:const Duration(milliseconds:220),
        switchInCurve:Curves.easeOutCubic,
        child:KeyedSubtree(
          key:ValueKey('upload_selection_$_type'),
          child:_type=='expenses'
            ?ExpenseInsightsPage(
              key:ValueKey('expense_${widget.businessId}'),
              businessId:widget.businessId)
            :GeneralDataPage(
              key:ValueKey('other_${widget.businessId}'),
              businessId:widget.businessId),
        ),
      ),
      ],
    ],
  );

  Widget _header()=>Container(
    width:double.infinity,
    padding:const EdgeInsets.symmetric(horizontal:26,vertical:27),
    decoration:BoxDecoration(
      gradient:const LinearGradient(colors:[
        AppColors.deep,AppColors.blue],
        begin:Alignment.topLeft,end:Alignment.bottomRight),
      borderRadius:BorderRadius.circular(24),
    ),
    child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        const Row(children:[
          Icon(Icons.cloud_upload_outlined,
            color:Color(0xFFD8C6A4),size:19),
          SizedBox(width:8),
          Text('YOUR BUSINESS DATA',style:TextStyle(
            color:Color(0xFFD8C6A4),fontSize:10,
            letterSpacing:1.4,fontWeight:FontWeight.w800)),
        ]),
        const SizedBox(height:11),
        const Text('Data Workspace',
          style:TextStyle(color:Colors.white,
            fontSize:28,letterSpacing:-0.7,fontWeight:FontWeight.w800)),
        const SizedBox(height:7),
        const Text('One source hub, with Data Doctor review before '
          'trusted analysis. The new upload workflow is in development.',
          style:TextStyle(color:Color(0xFFDCE8E1),
            height:1.45,fontSize:14)),
        const SizedBox(height:16),
        Wrap(spacing:8,runSpacing:8,children:[
          _tag(Icons.file_present_outlined,'CSV & Excel'),
          _tag(Icons.lock_outline_rounded,'Private to your business'),
        ]),
      ],
    ),
  );

  Widget _tag(IconData icon,String label)=>Container(
    padding:const EdgeInsets.symmetric(horizontal:11,vertical:7),
    decoration:BoxDecoration(color:const Color(0x2BFFFFFF),
      borderRadius:BorderRadius.circular(30)),
    child:Row(mainAxisSize:MainAxisSize.min,children:[
      Icon(icon,size:14,color:Colors.white),
      const SizedBox(width:6),
      Flexible(child:Text(label,
        maxLines:1,overflow:TextOverflow.ellipsis,
        style:const TextStyle(
          color:Colors.white,fontSize:11,fontWeight:FontWeight.w600))),
    ]),
  );

  Widget _choice({
    required Key key,
    required bool selected,
    required IconData icon,
    required String title,
    required String detail,
    required VoidCallback onTap,
  })=>Material(
    color:selected?AppColors.softBlue:Colors.white,
    borderRadius:BorderRadius.circular(19),
    child:InkWell(
      key:key,
      onTap:onTap,
      borderRadius:BorderRadius.circular(19),
      child:Container(
        constraints:const BoxConstraints(minHeight:104),
        padding:const EdgeInsets.all(17),
        decoration:BoxDecoration(
          borderRadius:BorderRadius.circular(19),
          border:Border.all(color:selected?AppColors.blue:AppColors.border,
            width:selected?1.6:1),
        ),
        child:Row(children:[
          Container(
            width:43,height:43,
            decoration:BoxDecoration(
              color:selected?AppColors.mint:AppColors.canvas,
              borderRadius:BorderRadius.circular(13)),
            child:Icon(icon,color:AppColors.blue,size:22)),
          const SizedBox(width:13),
          Expanded(child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(title,style:Theme.of(context).textTheme.titleMedium),
              const SizedBox(height:5),
              Text(detail,style:Theme.of(context).textTheme.bodySmall),
            ],
          )),
          const SizedBox(width:5),
          Icon(selected?Icons.check_circle_rounded:Icons.arrow_forward_ios_rounded,
            size:selected?23:15,
            color:selected?AppColors.blue:AppColors.muted),
        ]),
      ),
    ),
  );
}
