import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/pilot_ui.dart';

/// F1 design blueprint — intentionally read-only and disconnected from
/// customer records. This is NOT a Data Doctor implementation or financial UI.
enum BlueprintArea { hub, doctor, analytics, automation, intelligence }

class PlatformBlueprintPage extends StatefulWidget {
  const PlatformBlueprintPage({super.key});
  @override
  State<PlatformBlueprintPage> createState()=>_PlatformBlueprintPageState();
}

class _PlatformBlueprintPageState extends State<PlatformBlueprintPage> {
  BlueprintArea _selected=BlueprintArea.hub;

  static const _names=<BlueprintArea,String>{
    BlueprintArea.hub:'Data Hub',
    BlueprintArea.doctor:'Data Doctor',
    BlueprintArea.analytics:'Analytics',
    BlueprintArea.automation:'Automation',
    BlueprintArea.intelligence:'Intelligence',
  };
  static const _icons=<BlueprintArea,IconData>{
    BlueprintArea.hub:Icons.cloud_upload_outlined,
    BlueprintArea.doctor:Icons.medical_services_outlined,
    BlueprintArea.analytics:Icons.bar_chart_rounded,
    BlueprintArea.automation:Icons.autorenew_rounded,
    BlueprintArea.intelligence:Icons.psychology_outlined,
  };
  static const _descriptions=<BlueprintArea,String>{
    BlueprintArea.hub:'One place for files, POS sources and secure ingestion.',
    BlueprintArea.doctor:'Understand every issue and review complete rows.',
    BlueprintArea.analytics:'Only supported insights from approved data.',
    BlueprintArea.automation:'Reliable scheduling, retries and source freshness.',
    BlueprintArea.intelligence:'Evidence-linked recommendations and scenarios.',
  };

  @override
  Widget build(BuildContext context)=>Column(
    crossAxisAlignment:CrossAxisAlignment.start,
    children:[
      const PilotSectionTitle('Platform Blueprint',
        subtitle:'Preview the BusinessPilot platform before implementation.'),
      const SizedBox(height:12),
      const PilotNotice('Design blueprint only. This screen shows the intended '
        'BusinessPilot experience; it does not upload, clean, approve, post '
        'or analyze real business data.',
        icon:Icons.design_services_outlined),
      const SizedBox(height:17),
      Container(
        width:double.infinity,
        padding:const EdgeInsets.all(24),
        decoration:BoxDecoration(
          gradient:const LinearGradient(colors:[AppColors.deep,AppColors.blue]),
          borderRadius:BorderRadius.circular(24),
        ),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          const Text('FOUNDATION / F1 · PRODUCT EXPERIENCE',
            style:TextStyle(color:Color(0xFFD9C49A),fontWeight:FontWeight.w800,
              fontSize:11,letterSpacing:1.3)),
          const SizedBox(height:10),
          const Text('A clearer way to understand your business',
            style:TextStyle(color:Colors.white,fontSize:27,
              fontWeight:FontWeight.w800,height:1.18)),
          const SizedBox(height:9),
          const Text('Connect data, resolve uncertainty, then make decisions '
            'from evidence—not assumptions.',
            style:TextStyle(color:Color(0xFFE4EEEB),fontSize:14,height:1.5)),
        ]),
      ),
      const SizedBox(height:23),
      const PilotSectionTitle('Platform journey',
        subtitle:'Select a capability to preview the planned user experience.',
        icon:Icons.account_tree_outlined),
      const SizedBox(height:13),
      LayoutBuilder(builder:(context,constraints){
        final compact=constraints.maxWidth<640;
        final itemWidth=compact
          ?(constraints.maxWidth-10)/2
          :(constraints.maxWidth-40)/5;
        return Wrap(spacing:10,runSpacing:10,children:[
          for(final area in BlueprintArea.values)
            SizedBox(width:itemWidth,
              child:Material(
                color:_selected==area?AppColors.softBlue:Colors.white,
                borderRadius:BorderRadius.circular(14),
                child:InkWell(
                  key:ValueKey('blueprint_${area.name}'),
                  onTap:()=>setState(()=>_selected=area),
                  borderRadius:BorderRadius.circular(14),
                  child:Container(
                    padding:const EdgeInsets.symmetric(horizontal:9,vertical:15),
                    decoration:BoxDecoration(
                      borderRadius:BorderRadius.circular(14),
                      border:Border.all(color:_selected==area
                        ?AppColors.blue:AppColors.border)),
                    child:Column(children:[
                      Icon(_icons[area],size:25,color:AppColors.blue),
                      const SizedBox(height:9),
                      Text(_names[area]!,textAlign:TextAlign.center,
                        style:const TextStyle(fontSize:12,
                          fontWeight:FontWeight.w700)),
                    ]),
                  ),
                ),
              ),
            ),
        ]);
      }),
      const SizedBox(height:16),
      PilotCard(child:Column(
        crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Icon(_icons[_selected],color:AppColors.blue,size:26),
            const SizedBox(width:10),
            Expanded(child:Text(_names[_selected]!,
              style:Theme.of(context).textTheme.titleLarge)),
            const Text('PLANNED',style:TextStyle(
              color:AppColors.muted,fontSize:10,fontWeight:FontWeight.w800,
              letterSpacing:1)),
          ]),
          const SizedBox(height:6),
          Text(_descriptions[_selected]!,
            style:Theme.of(context).textTheme.bodyMedium),
          const SizedBox(height:18),
          if(_selected==BlueprintArea.hub) _hub()
          else if(_selected==BlueprintArea.doctor) _doctor()
          else if(_selected==BlueprintArea.analytics) _analytics()
          else if(_selected==BlueprintArea.automation) _automation()
          else _intelligence(),
        ],
      )),
      const SizedBox(height:15),
      const PilotNotice('Financial accuracy gate: an uploaded file is not '
        'approved data. Source evidence, owner review, tenant isolation '
        'and backend reconciliation must pass before financial posting.'),
    ],
  );

  Widget _hub()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _tile(Icons.upload_file_outlined,'Universal upload',
      'Excel, CSV, and later POS/cloud connectors — no early accounting guess.'),
    _tile(Icons.inventory_2_outlined,'Source registry',
      'Versioned originals, file hash, business ownership, and upload history.'),
    _tile(Icons.pending_actions_outlined,'Processing queue',
      'Pending → Inspecting → Needs review → Approved or Rejected.'),
  ]);

  Widget _doctor()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    const Text('Example issue · source row 12 (illustrative)',
      style:TextStyle(fontWeight:FontWeight.w700,color:AppColors.navy)),
    const SizedBox(height:8),
    Container(padding:const EdgeInsets.all(14),
      decoration:BoxDecoration(color:AppColors.canvas,
        borderRadius:BorderRadius.circular(14)),
      child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Date: 02/10/2026    Merchant: Fuel Station',
          style:TextStyle(fontSize:13)),
        SizedBox(height:7),
        Text('Category: PETROL    Amount: AED 105.00',
          style:TextStyle(fontSize:13,fontWeight:FontWeight.w700)),
        SizedBox(height:8),
        Text('Suggestion: standardize PETROL → Petrol. '
          'The date interpretation needs separate source review.',
          style:TextStyle(fontSize:12,color:AppColors.muted)),
      ]),
    ),
    const SizedBox(height:14),
    _tile(Icons.fact_check_outlined,'Review entire row',
      'Approve, edit, keep original, or flag for investigation.'),
    _tile(Icons.history_outlined,'Non-destructive audit',
      'Original value, proposed value, rule version and approver retained.'),
  ]);

  Widget _analytics()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _tile(Icons.verified_user_outlined,'Trusted metrics',
      'Only report values supported by approved, reconciled records.'),
    _tile(Icons.warning_amber_rounded,'Coverage and quality',
      'Show partial, incomplete or unavailable analytics without false zeroes.'),
    _tile(Icons.table_chart_outlined,'Source drill-down',
      'Trace each KPI to source files and the approved dataset version.'),
  ]);

  Widget _automation()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _tile(Icons.schedule_outlined,'Scheduled ingestion',
      'Daily or weekly sync plans with explicit source permissions.'),
    _tile(Icons.restart_alt_outlined,'Reliable jobs',
      'Idempotent retries, worker limits, error handling and audit trail.'),
    _tile(Icons.notifications_active_outlined,'Quality alerts',
      'Notify customers about missing files, schema changes or stale data.'),
  ]);

  Widget _intelligence()=>Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _tile(Icons.question_answer_outlined,'Ask BusinessPilot',
      'Plain-language questions answered from verified calculations.'),
    _tile(Icons.lightbulb_outline_rounded,'Money Recovery Engine',
      'Evidence-based opportunities, never guaranteed savings.'),
    _tile(Icons.tune_outlined,'Decision Simulator',
      'Explainable scenarios with declared assumptions and limitations.'),
  ]);

  Widget _tile(IconData icon,String heading,String detail)=>Padding(
    padding:const EdgeInsets.only(bottom:13),
    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Container(padding:const EdgeInsets.all(9),
        decoration:BoxDecoration(color:AppColors.softBlue,
          borderRadius:BorderRadius.circular(11)),
        child:Icon(icon,size:19,color:AppColors.blue)),
      const SizedBox(width:12),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(heading,style:const TextStyle(fontSize:14,
          fontWeight:FontWeight.w700,color:AppColors.navy)),
        const SizedBox(height:3),
        Text(detail,style:const TextStyle(fontSize:12.5,
          color:AppColors.muted,height:1.4)),
      ])),
    ]),
  );
}
