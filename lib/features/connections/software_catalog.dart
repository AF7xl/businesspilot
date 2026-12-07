/// Read-only product catalog. A documented third-party API does NOT mean
/// BusinessPilot has a tested integration with that provider.
enum ConnectorAvailability { pilot, planned, fileExport }

class SoftwareConnector {
  const SoftwareConnector({
    required this.code,
    required this.name,
    required this.category,
    required this.availability,
    required this.guidance,
  });
  final String code;
  final String name;
  final String category;
  final ConnectorAvailability availability;
  final String guidance;
}

const softwareCatalog=<SoftwareConnector>[
  SoftwareConnector(
    code:'loyverse',name:'Loyverse',category:'POS',
    availability:ConnectorAvailability.pilot,
    guidance:'The secure account link is in Staging. Live approval and syncing still need testing.'),
  SoftwareConnector(
    code:'zoho_books',name:'Zoho Books',category:'Accounting',
    availability:ConnectorAvailability.planned,
    guidance:'Direct accounting connection not yet available. You can start from an expense CSV export.'),
  SoftwareConnector(
    code:'quickbooks',name:'QuickBooks Online',category:'Accounting',
    availability:ConnectorAvailability.planned,
    guidance:'Direct accounting connection not yet available. Use an expense CSV export in the meantime.'),
  SoftwareConnector(
    code:'xero',name:'Xero',category:'Accounting',
    availability:ConnectorAvailability.planned,
    guidance:'Direct accounting connection not yet available. Use an expense CSV export in the meantime.'),
  SoftwareConnector(
    code:'shopify',name:'Shopify',category:'Online stores',
    availability:ConnectorAvailability.planned,
    guidance:'Shopify orders are not yet synced. Expense files can be uploaded separately.'),
  SoftwareConnector(
    code:'woocommerce',name:'WooCommerce',category:'Online stores',
    availability:ConnectorAvailability.planned,
    guidance:'Store orders are not yet synced. Expense CSV uploads are available.'),
  SoftwareConnector(
    code:'square',name:'Square',category:'POS',
    availability:ConnectorAvailability.planned,
    guidance:'Square account connections are not yet available.'),
  SoftwareConnector(
    code:'odoo',name:'Odoo',category:'Business software',
    availability:ConnectorAvailability.planned,
    guidance:'Odoo has different versions and deployment types. Direct integration needs setup per version.'),
  SoftwareConnector(
    code:'tallyprime',name:'TallyPrime',category:'Accounting',
    availability:ConnectorAvailability.fileExport,
    guidance:'TallyPrime can export data. Start with a compatible expense CSV; automatic sync is not available.'),
  SoftwareConnector(
    code:'foodics',name:'Foodics',category:'Restaurant POS',
    availability:ConnectorAvailability.planned,
    guidance:'Restaurant integration may require vendor developer access. Not connected yet.'),
  SoftwareConnector(
    code:'sapaad',name:'Sapaad',category:'Restaurant POS',
    availability:ConnectorAvailability.planned,
    guidance:'A direct integration needs approved API access. Not available yet.'),
  SoftwareConnector(
    code:'petpooja',name:'Petpooja',category:'Restaurant POS',
    availability:ConnectorAvailability.planned,
    guidance:'API access varies by customer plan and permission. We have not built this connection.'),
  SoftwareConnector(
    code:'gofrugal',name:'GOFRUGAL',category:'Retail POS',
    availability:ConnectorAvailability.planned,
    guidance:'Some integrations depend on product edition and add-ons. Not yet available.'),
  SoftwareConnector(
    code:'busy',name:'BUSY Accounting',category:'Accounting',
    availability:ConnectorAvailability.fileExport,
    guidance:'Export compatible expense records as CSV to start. Automatic sync is not available.'),
  SoftwareConnector(
    code:'vyapar',name:'Vyapar',category:'Accounting',
    availability:ConnectorAvailability.planned,
    guidance:'A general BusinessPilot direct connection has not been verified. Use compatible exports when available.'),
  SoftwareConnector(
    code:'google_sheets',name:'Google Sheets',category:'Spreadsheets',
    availability:ConnectorAvailability.fileExport,
    guidance:'Export your expense sheet as CSV. Automatic Sheets access is not yet available.'),
  SoftwareConnector(
    code:'microsoft_excel',name:'Microsoft Excel',category:'Spreadsheets',
    availability:ConnectorAvailability.fileExport,
    guidance:'Export an expense sheet as UTF-8 CSV. Excel workbook upload is not yet available.'),
];

List<SoftwareConnector> searchSoftwareCatalog(String query){
  final q=query.trim().toLowerCase();
  if(q.isEmpty) return List.unmodifiable(softwareCatalog);
  return softwareCatalog.where((item)=>
    item.name.toLowerCase().contains(q) ||
    item.category.toLowerCase().contains(q) ||
    item.code.replaceAll('_',' ').contains(q)).toList(growable:false);
}
