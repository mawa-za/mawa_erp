import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/reseller_portal_service.dart';
import '../services/recurring_proration_preview.dart';
import '../../../core/errors/app_error.dart';
import '../../bank_transactions/widgets/bank_deposit_id_field.dart';

class ResellerClientManagementScreen extends StatefulWidget {
  const ResellerClientManagementScreen({super.key});
  @override State<ResellerClientManagementScreen> createState() => _ResellerClientManagementScreenState();
}

class _ResellerClientManagementScreenState extends State<ResellerClientManagementScreen> {
  final _service = ResellerPortalService();
  late Future<List<dynamic>> _data;
  @override void initState() { super.initState(); _refresh(); }
  void _refresh() => setState(() => _data = Future.wait([_service.profile(), _service.clients(), _service.sessions(), _service.tickets()]));

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Reseller Client Management'), actions: [IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh_rounded))]),
    body: FutureBuilder<List<dynamic>>(future: _data, builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) return const Center(child: CircularProgressIndicator());
      if (snapshot.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.admin_panel_settings_outlined, size: 48), const SizedBox(height: 12),
        const Text('Reseller access is not configured for this tenant.', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8), Text(_friendly(snapshot.error), textAlign: TextAlign.center), const SizedBox(height: 16),
        FilledButton(onPressed: _refresh, child: const Text('Retry')),
      ])));
      final profile = Map<String, dynamic>.from(snapshot.data![0] as Map);
      final clients = List<Map<String, dynamic>>.from(snapshot.data![1] as List);
      final sessions = List<Map<String, dynamic>>.from(snapshot.data![2] as List);
      final tickets = List<Map<String, dynamic>>.from(snapshot.data![3] as List);
      return RefreshIndicator(onRefresh: () async => _refresh(), child: ListView(padding: const EdgeInsets.all(20), children: [
        _header(profile, clients.length, sessions.length, tickets.length), const SizedBox(height: 20),
        Row(children: [Expanded(child: Text('Support queue', style: Theme.of(context).textTheme.titleLarge)),
          Text('${tickets.where((item) => !['RESOLVED','CLOSED'].contains(item['status'])).length} open')]),
        const SizedBox(height: 6), const Text('Only tickets for client tenants assigned to your signed-in employee account are shown.'),
        const SizedBox(height: 12),
        if (tickets.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(24), child: Text('No support tickets are assigned to your client access.')))
        else ...tickets.map((ticket) => _ticketCard(ticket, clients, sessions)),
        const SizedBox(height: 20),
        Row(children: [Expanded(child: Text('MAWA tenant clients', style: Theme.of(context).textTheme.titleLarge)),
          if (profile['mayProvisionTenants'] == true) FilledButton.icon(
            onPressed: _createTenant, icon: const Icon(Icons.add_business_rounded), label: const Text('Create tenant'))]),
        const SizedBox(height: 6),
        const Text('External clients and non-MAWA services remain under Customers and Service Management in this tenant.'), const SizedBox(height: 12),
        if (clients.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(24), child: Text('No MAWA tenants are assigned to this reseller.')))
        else ...clients.map((client) => _clientCard(client, sessions, profile['mayInvoiceClients'] == true)),
      ]));
    }),
  );

  Widget _header(Map<String, dynamic> profile, int clients, int sessions, int tickets) => Card(child: Padding(
    padding: const EdgeInsets.all(20), child: Wrap(spacing: 32, runSpacing: 16, children: [
      _metric(Icons.handshake_rounded, profile['brandingName']?.toString() ?? profile['tenantName']?.toString() ?? 'Reseller', 'Support provider'),
      _metric(Icons.business_rounded, '$clients', 'Assigned tenants'),
      _metric(Icons.schedule_rounded, '${profile['slaResponseHours'] ?? 8}h', 'Response SLA'),
      _metric(Icons.lock_clock_rounded, '$sessions', 'Active support sessions'),
      _metric(Icons.confirmation_number_outlined, '$tickets', 'Visible tickets'),
    ]),
  ));
  Widget _metric(IconData icon, String value, String label) => SizedBox(width: 180, child: Row(children: [Icon(icon, size: 30), const SizedBox(width: 12), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(value, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)), Text(label)]))]));

  Widget _clientCard(Map<String, dynamic> client, List<Map<String, dynamic>> sessions, bool mayInvoice) {
    final active = sessions.where((session) => session['clientTenantId'] == client['clientTenantId']).toList();
    final tenantStatus = client['clientTenantStatus']?.toString() ?? 'ACTIVE';
    return Card(margin: const EdgeInsets.only(bottom: 12), child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
      const CircleAvatar(child: Icon(Icons.business_rounded)), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(client['clientTenantName']?.toString() ?? 'Tenant', style: const TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 4), Text(client['clientTenantHost']?.toString() ?? ''),
        Text('${_label(client['supportLevel'])} • ${_label(client['billingResponsibility'])}'),
        if (tenantStatus != 'ACTIVE') Text(_label(tenantStatus), style: TextStyle(
          color: tenantStatus == 'PROVISIONING_FAILED' ? Colors.red : Colors.orange, fontWeight: FontWeight.bold)),
        if (tenantStatus == 'PROVISIONING_FAILED' && client['clientTenantProvisioningError'] != null)
          Text(client['clientTenantProvisioningError'].toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
      ])),
      Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
        if (tenantStatus == 'PROVISIONING_FAILED') TextButton.icon(
          onPressed: () => _retryProvisioning(client), icon: const Icon(Icons.refresh_rounded), label: const Text('Retry setup')),
        if (tenantStatus == 'ACTIVE' && active.isNotEmpty) Row(mainAxisSize: MainAxisSize.min, children: [
          TextButton.icon(onPressed: () => _openSession(active.first), icon: const Icon(Icons.open_in_new_rounded), label: const Text('Open tenant')),
          IconButton(onPressed: () => _revokeSession(active.first), icon: const Icon(Icons.cancel_outlined), tooltip: 'Revoke support session'),
        ]),
        if (mayInvoice && tenantStatus == 'ACTIVE' && client['billingResponsibility'] == 'RESELLER_TO_CLIENT' && client['primaryReseller'] == true)
          TextButton.icon(onPressed: () => _retailBilling(client), icon: const Icon(Icons.receipt_long), label: const Text('Recurring billing terms')),
        if (mayInvoice && tenantStatus == 'ACTIVE' && client['billingResponsibility'] == 'RESELLER_TO_CLIENT' && client['primaryReseller'] == true)
          TextButton.icon(onPressed: () => _reviewRetailBilling(client), icon: const Icon(Icons.fact_check_outlined), label: const Text('Review billing mapping')),
        if (mayInvoice && tenantStatus == 'ACTIVE' && client['billingResponsibility'] == 'RESELLER_TO_CLIENT' && client['primaryReseller'] == true)
          TextButton.icon(onPressed: () => _agreementBilling(client), icon: const Icon(Icons.assignment_turned_in_outlined), label: const Text('Billing agreement')),
        const Text('Start support access from an active ticket.', style: TextStyle(fontSize: 12)),
      ]),
    ])));
  }

  Future<void> _retailBilling(Map<String, dynamic> client) async {
    try {
      final id = client['clientTenantId'].toString();
      final existing = await _service.recurringBilling(id);
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (_) => _RetailBillingDialog(
        existing: Map<String, dynamic>.from(existing['proposal'] as Map? ?? const {}),
        save: (body) => _service.saveRecurringBilling(id, body),
      ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendly(error))));
    }
  }

  Future<void> _reviewRetailBilling(Map<String, dynamic> client) async {
    final id = client['clientTenantId'].toString();
    try {
      final review = await _service.recurringBillingMappingReview(id);
      if (!mounted) return;
      await showDialog<void>(context: context, barrierDismissible: false,
        builder: (_) => _RetailMappingReviewDialog(
          clientName: client['clientTenantName']?.toString() ?? id,
          review: review,
          verify: (revision, body) => _service.verifyRecurringBillingMapping(id, revision, body),
          preview: (revision, body) => _service.previewRecurringBillingVat(id, revision, body),
        ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendly(error))));
    }
  }

  Future<void> _agreementBilling(Map<String, dynamic> client) async {
    final id = client['clientTenantId'].toString();
    try {
      final agreement = await _service.recurringBillingAgreement(id);
      final mapping = await _service.recurringBillingMappingReview(id);
      if (!mounted) return;
      await showDialog<void>(context: context, barrierDismissible: false,
        builder: (_) => _RetailAgreementDialog(
          agreement: agreement, mapping: mapping,
          preview: (revision, body) => _service.previewRecurringBillingVat(id, revision, body),
          approve: (revision, body) => _service.approveRecurringBillingAgreement(id, revision, body),
          prepare: () => _service.prepareRecurringBillingPeriod(id),
          loadLifecycle: () => _service.recurringLifecycle(id),
          lifecycleAction: (action, body) => _service.recurringLifecycleAction(id, action, body),
          loadPriceChanges: () => _service.recurringPriceChanges(id),
          proposePriceChange: (body) => _service.proposeRecurringPriceChange(id, body),
          approvePriceChange: (body) => _service.approveRecurringPriceChange(id, body),
          setAutoDraft: (body) => _service.setRecurringAutomaticDraft(id, body),
          createDraft: (index) => _service.createRecurringBillingDraft(id, index),
          issueLocal: (index, body) => _service.issueRecurringBillingLocal(id, index, body),
          reloadAgreement: () => _service.recurringBillingAgreement(id),
          xeroAction: (index, action, body) => _service.recurringXeroAction(id, index, action, body),
        ));
    } catch (error) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendly(error))));
    }
  }

  Widget _ticketCard(Map<String, dynamic> ticket, List<Map<String, dynamic>> clients, List<Map<String, dynamic>> sessions) {
    final breached = ticket['slaBreached'] == true;
    final activeSession = sessions.where((item) => item['ticketReference'] == ticket['ticketNo']).toList();
    return Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(
      leading: CircleAvatar(backgroundColor: breached ? Colors.red.shade50 : null,
        child: Icon(breached ? Icons.warning_amber_rounded : Icons.support_agent_rounded, color: breached ? Colors.red : null)),
      title: Text(ticket['subject']?.toString() ?? 'Support ticket'),
      subtitle: Text('${ticket['ticketNo'] ?? ''} • ${ticket['clientTenantName'] ?? ''}\n${_label(ticket['priority'])} • ${_label(ticket['status'])}${breached ? ' • SLA overdue' : ''}'),
      isThreeLine: true, onTap: () => _openTicket(ticket),
      trailing: activeSession.isNotEmpty
        ? IconButton(onPressed: () => _openSession(activeSession.first), icon: const Icon(Icons.open_in_new_rounded), tooltip: 'Open tenant')
        : IconButton(onPressed: ['RESOLVED','CLOSED'].contains(ticket['status']) ? null : () => _startTicketSession(ticket, clients),
            icon: const Icon(Icons.lock_clock_rounded), tooltip: 'Start support access'),
    ));
  }

  Future<void> _startTicketSession(Map<String, dynamic> ticket, List<Map<String, dynamic>> clients) async {
    Map<String, dynamic>? client;
    for (final item in clients) { if (item['clientTenantId'] == ticket['clientTenantId']) { client = item; break; } }
    if (client == null) { _showError('The client assignment for this ticket is not active.'); return; }
    await _startSession(client, ticketReference: ticket['ticketNo']?.toString());
  }

  Future<void> _startSession(Map<String, dynamic> client, {String? ticketReference}) async {
    final form = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _SupportSessionDialog(
      clientName: client['clientTenantName']?.toString() ?? 'tenant', ticketReference: ticketReference));
    if (form == null) return;
    form['assignmentId'] = client['id'];
    try { await _service.startSession(form); _refresh(); if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Time-limited support session started.'))); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendly(e)), backgroundColor: Colors.red.shade700)); }
  }

  Future<void> _openTicket(Map<String, dynamic> ticket) async {
    try {
      final detail = await _service.ticketDetail(ticket['id'].toString());
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (_) => _TicketDialog(ticket: detail, service: _service, onChanged: _refresh));
    } catch (e) { _showError(_friendly(e)); }
  }

  void _showError(String message) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: Colors.red.shade700));
  }

  Future<void> _openSession(Map<String, dynamic> session) async {
    try {
      final handoff = await _service.openSession(session['id'].toString());
      final target = handoff['targetUrl']?.toString();
      if (target == null || target.isEmpty) throw AppException('The support handoff did not return a destination.');
      final opened = await launchUrl(Uri.parse(target), webOnlyWindowName: '_blank');
      if (!opened) throw AppException('The tenant window could not be opened.');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendly(e)), backgroundColor: Colors.red.shade700));
    }
  }

  Future<void> _revokeSession(Map<String, dynamic> session) async {
    try { await _service.revokeSession(session['id'].toString()); _refresh(); }
    catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendly(e)), backgroundColor: Colors.red.shade700)); }
  }

  Future<void> _retryProvisioning(Map<String, dynamic> client) async {
    try {
      await _service.retryClientProvisioning(client['clientTenantId'].toString());
      _refresh();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tenant provisioning restarted.')));
    } catch (e) { _showError(_friendly(e)); }
  }

  Future<void> _createTenant() async {
    final request = await showDialog<Map<String, dynamic>>(
      context: context, builder: (_) => const _CreateTenantDialog());
    if (request == null) return;
    try {
      final result = await _service.createClient(request);
      _refresh();
      final tenant = Map<String, dynamic>.from(result['tenant'] as Map? ?? const {});
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(result['provisioningStatus'] == 'PROVISIONING_FAILED'
          ? 'Tenant registered, but setup could not start. Use Retry setup.'
          : 'Tenant registered at ${tenant['url'] ?? tenant['host'] ?? ''}. Setup is running.')));
    } catch (e) { _showError(_friendly(e)); }
  }
}

class _CreateTenantDialog extends StatefulWidget {
  const _CreateTenantDialog();
  @override State<_CreateTenantDialog> createState() => _CreateTenantDialogState();
}

class _CreateTenantDialogState extends State<_CreateTenantDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _prefix = TextEditingController();
  String _support = 'FIRST_LINE';
  String _billing = 'MAWA_TO_TENANT';

  @override Widget build(BuildContext context) => AlertDialog(
    title: const Text('Create MAWA tenant'),
    content: SizedBox(width: 520, child: Form(key: _form, child: Column(mainAxisSize: MainAxisSize.min, children: [
      const Text('The tenant schema and wildcard-routed URL are created automatically.'), const SizedBox(height: 16),
      TextFormField(controller: _name, decoration: const InputDecoration(labelText: 'Tenant name'),
        validator: (value) => value == null || value.trim().isEmpty ? 'Tenant name is required' : null),
      const SizedBox(height: 12), TextFormField(controller: _prefix, autocorrect: false,
        decoration: const InputDecoration(labelText: 'URL prefix', helperText: 'Lowercase letters, numbers and hyphens'),
        validator: (value) => RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(value?.trim() ?? '')
          ? null : 'Enter a valid URL prefix'),
      const SizedBox(height: 12), DropdownButtonFormField<String>(value: _support,
        decoration: const InputDecoration(labelText: 'Support level'), items: const [
          DropdownMenuItem(value: 'FIRST_LINE', child: Text('First line')),
          DropdownMenuItem(value: 'FIRST_AND_SECOND_LINE', child: Text('First and second line')),
          DropdownMenuItem(value: 'COMMERCIAL_ONLY', child: Text('Commercial only')),
        ], onChanged: (value) => setState(() => _support = value!)),
      const SizedBox(height: 12), DropdownButtonFormField<String>(value: _billing,
        decoration: const InputDecoration(labelText: 'Billing responsibility'), items: const [
          DropdownMenuItem(value: 'MAWA_TO_TENANT', child: Text('MAWA bills tenant')),
          DropdownMenuItem(value: 'MAWA_TO_RESELLER', child: Text('MAWA bills reseller')),
          DropdownMenuItem(value: 'RESELLER_TO_CLIENT', child: Text('Reseller bills client')),
          DropdownMenuItem(value: 'SHARED', child: Text('Shared')),
        ], onChanged: (value) => setState(() => _billing = value!)),
    ]))),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () { if (_form.currentState!.validate()) Navigator.pop(context, {
        'name': _name.text.trim(), 'urlPrefix': _prefix.text.trim(),
        'supportLevel': _support, 'billingResponsibility': _billing,
      }); }, child: const Text('Create tenant'))],
  );
}

class _TicketDialog extends StatefulWidget {
  final Map<String, dynamic> ticket;
  final ResellerPortalService service;
  final VoidCallback onChanged;
  const _TicketDialog({required this.ticket, required this.service, required this.onChanged});
  @override State<_TicketDialog> createState() => _TicketDialogState();
}
class _TicketDialogState extends State<_TicketDialog> {
  late Map<String, dynamic> _ticket;
  final _comment = TextEditingController();
  bool _busy = false;
  @override void initState() { super.initState(); _ticket = widget.ticket; }
  @override Widget build(BuildContext context) {
    final activities = List<Map<String, dynamic>>.from((_ticket['activities'] as List? ?? const []).map((item) => Map<String, dynamic>.from(item as Map)));
    return AlertDialog(title: Text('${_ticket['ticketNo']} — ${_ticket['subject']}'), content: SizedBox(width: 720, height: 560,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 8, children: [Chip(label: Text(_label(_ticket['priority']))), Chip(label: Text(_label(_ticket['status']))),
          Chip(label: Text(_ticket['clientTenantName']?.toString() ?? 'Client')),
          if (_ticket['slaBreached'] == true) const Chip(avatar: Icon(Icons.warning_amber_rounded, size: 18), label: Text('SLA overdue'))]),
        const SizedBox(height: 12), Text(_ticket['description']?.toString() ?? ''), const Divider(height: 28),
        Expanded(child: activities.isEmpty ? const Center(child: Text('No activity yet.')) : ListView.builder(itemCount: activities.length, itemBuilder: (_, index) {
          final item = activities[index];
          return ListTile(dense: true, leading: const Icon(Icons.history_rounded), title: Text(_label(item['activityType'])),
            subtitle: Text('${item['message'] ?? item['newStatus'] ?? ''}\n${item['actor'] ?? ''} • ${item['createdAt'] ?? ''}'), isThreeLine: true);
        })),
        Row(children: [Expanded(child: TextField(controller: _comment, decoration: const InputDecoration(labelText: 'Add a comment'))),
          const SizedBox(width: 8), IconButton(onPressed: _busy ? null : _sendComment, icon: const Icon(Icons.send_rounded), tooltip: 'Send comment')]),
      ])),
      actions: [
        TextButton(onPressed: _busy ? null : _assign, child: const Text('Assign')),
        TextButton(onPressed: _busy ? null : _escalate, child: const Text('Escalate to MAWA')),
        PopupMenuButton<String>(enabled: !_busy, onSelected: _status, itemBuilder: (_) => const [
          PopupMenuItem(value: 'IN_PROGRESS', child: Text('In progress')), PopupMenuItem(value: 'WAITING_FOR_CLIENT', child: Text('Waiting for client')),
          PopupMenuItem(value: 'RESOLVED', child: Text('Resolve')), PopupMenuItem(value: 'CLOSED', child: Text('Close'))], child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 8), child: Text('Change status'))),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
      ]);
  }
  Future<void> _run(Future<Map<String, dynamic>> Function() action) async {
    setState(() => _busy = true);
    try { final updated = await action(); if (mounted) setState(() { _ticket = updated; _busy = false; }); widget.onChanged(); }
    catch (error) { if (mounted) { setState(() => _busy = false); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(_friendly(error)), backgroundColor: Colors.red)); } }
  }
  void _sendComment() { final message = _comment.text.trim(); if (message.isEmpty) return; _comment.clear(); _run(() => widget.service.comment(_ticket['id'].toString(), message)); }
  void _status(String status) => _run(() => widget.service.updateStatus(_ticket['id'].toString(), status));
  Future<void> _assign() async { final value = await _textPrompt('Assign ticket', 'Employee username'); if (value != null) _run(() => widget.service.assign(_ticket['id'].toString(), value)); }
  Future<void> _escalate() async { final value = await _textPrompt('Escalate to MAWA', 'Escalation reason', lines: 3); if (value != null) _run(() => widget.service.escalate(_ticket['id'].toString(), value)); }
  Future<String?> _textPrompt(String title, String label, {int lines = 1}) async {
    final controller = TextEditingController();
    return showDialog<String>(context: context, builder: (_) => AlertDialog(title: Text(title), content: TextField(controller: controller, maxLines: lines,
      decoration: InputDecoration(labelText: label)), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(onPressed: () { if (controller.text.trim().isNotEmpty) Navigator.pop(context, controller.text.trim()); }, child: const Text('Confirm'))]));
  }
}

class _SupportSessionDialog extends StatefulWidget { final String clientName; final String? ticketReference; const _SupportSessionDialog({required this.clientName, this.ticketReference}); @override State<_SupportSessionDialog> createState() => _SupportSessionDialogState(); }
class _SupportSessionDialogState extends State<_SupportSessionDialog> {
  final _form = GlobalKey<FormState>(); final _reason = TextEditingController(); final _ticket = TextEditingController();
  String _mode = 'READ_ONLY'; int _minutes = 60;
  @override void initState() { super.initState(); _ticket.text = widget.ticketReference ?? ''; }
  @override Widget build(BuildContext context) => AlertDialog(title: Text('Support access: ${widget.clientName}'), content: SizedBox(width: 480, child: Form(key: _form, child: Column(mainAxisSize: MainAxisSize.min, children: [
    const Text('Access is time-limited and fully audited. Read-only is recommended for first-line diagnosis.'), const SizedBox(height: 16),
    TextFormField(controller: _reason, maxLines: 3, decoration: const InputDecoration(labelText: 'Access reason'), validator: (v) => v?.trim().isEmpty == true ? 'Reason is required' : null),
    const SizedBox(height: 12), TextFormField(controller: _ticket, readOnly: widget.ticketReference != null, decoration: const InputDecoration(labelText: 'Active ticket reference'), validator: (v) => v?.trim().isEmpty == true ? 'Ticket reference is required' : null),
    const SizedBox(height: 12), DropdownButtonFormField<String>(value: _mode, decoration: const InputDecoration(labelText: 'Access mode'), items: const [
      DropdownMenuItem(value: 'READ_ONLY', child: Text('Read only')), DropdownMenuItem(value: 'SUPPORT_OPERATOR', child: Text('Support operator')),
    ], onChanged: (v) => setState(() => _mode = v!)),
    const SizedBox(height: 12), DropdownButtonFormField<int>(value: _minutes, decoration: const InputDecoration(labelText: 'Duration'), items: const [
      DropdownMenuItem(value: 30, child: Text('30 minutes')), DropdownMenuItem(value: 60, child: Text('1 hour')),
      DropdownMenuItem(value: 120, child: Text('2 hours')), DropdownMenuItem(value: 240, child: Text('4 hours')),
    ], onChanged: (v) => setState(() => _minutes = v!)),
  ]))), actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')), FilledButton(onPressed: () { if (_form.currentState!.validate()) Navigator.pop(context, {
    'accessReason': _reason.text.trim(), 'ticketReference': _ticket.text.trim(), 'accessMode': _mode, 'durationMinutes': _minutes,
  }); }, child: const Text('Start session'))]);
}

String _label(Object? value) => (value?.toString() ?? '').toLowerCase().split('_').map((p) => p.isEmpty ? p : '${p[0].toUpperCase()}${p.substring(1)}').join(' ');
String _friendly(Object? error) { if (error is AppException) return error.message; return error?.toString() ?? 'Something went wrong'; }


class _RetailBillingDialog extends StatefulWidget {
  final Map<String, dynamic> existing;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) save;
  const _RetailBillingDialog({required this.existing, required this.save});
  @override State<_RetailBillingDialog> createState() => _RetailBillingDialogState();
}
class _RetailBillingDialogState extends State<_RetailBillingDialog> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _partner, _description, _cents, _start, _days;
  late String _cycle;
  bool _busy = false;
  String? _message;
  @override void initState() {
    super.initState();
    final e = widget.existing;
    _partner = TextEditingController(text: e['partnerNumber']?.toString() ?? '');
    _description = TextEditingController(text: e['description']?.toString() ?? '');
    _cents = TextEditingController(text: e['priceCents']?.toString() ?? '');
    _start = TextEditingController(text: e['firstPeriodStart']?.toString().split('T').first ?? '');
    _days = TextEditingController(text: e['paymentTermsDays']?.toString() ?? '30');
    _cycle = e['cycle']?.toString() ?? 'MONTHLY';
  }
  @override void dispose() {
    for (final c in [_partner, _description, _cents, _start, _days]) { c.dispose(); }
    super.dispose();
  }
  Widget _field(TextEditingController c, String label) => TextFormField(controller: c, enabled: !_busy,
    decoration: InputDecoration(labelText: label), validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null);
  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final cents = int.tryParse(_cents.text.trim());
    final days = int.tryParse(_days.text.trim());
    final date = _start.text.trim();
    if (cents == null || cents <= 0 || days == null || days < 0 || days > 365 ||
        !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) || DateTime.tryParse(date) == null) {
      setState(() => _message = 'Check price in cents, ISO date and payment terms.'); return;
    }
    setState(() { _busy = true; _message = null; });
    try {
      final result = await widget.save({'partnerNumber': _partner.text.trim(), 'description': _description.text.trim(),
        'cycle': _cycle, 'priceCents': cents, 'firstPeriodStart': date, 'paymentTermsDays': days});
      if (mounted) setState(() => _message = 'Draft saved. Period: ${result['periodStart']} to ${result['periodEnd']}. '
          'Indicative invoice date: ${result['illustrativeInvoiceDate']}; due: ${result['illustrativeDueDate']}. No invoice created.');
    } catch (error) {
      if (mounted) setState(() => _message = 'Unable to save terms. $error');
    } finally { if (mounted) setState(() => _busy = false); }
  }
  @override Widget build(BuildContext context) => AlertDialog(
    title: const Text('Recurring billing terms'),
    content: SizedBox(width: 480, child: SingleChildScrollView(child: Form(key: _form, child: Column(
      mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Draft retail pricing only. No recurring invoices are activated. Prices are before tax.'),
        _field(_partner, 'Customer partner number (your ERP)'), _field(_description, 'Charge description'),
        _field(_cents, 'Price per period in cents (ZAR)'),
        DropdownButtonFormField<String>(value: _cycle, decoration: const InputDecoration(labelText: 'Frequency'),
          items: const [DropdownMenuItem(value: 'MONTHLY', child: Text('Monthly')),
            DropdownMenuItem(value: 'QUARTERLY', child: Text('Quarterly')),
            DropdownMenuItem(value: 'SEMI_ANNUAL', child: Text('Semi-annual')),
            DropdownMenuItem(value: 'ANNUAL', child: Text('Annual'))],
          onChanged: _busy ? null : (v) => setState(() => _cycle = v!)),
        _field(_start, 'First period start (YYYY-MM-DD)'), _field(_days, 'Payment terms (days)'),
        if (_message != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!)),
      ],
    )))),
    actions: [TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Close')),
      FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save draft and preview'))],
  );
}


class _RetailMappingReviewDialog extends StatefulWidget {
  const _RetailMappingReviewDialog({required this.clientName, required this.review, required this.verify, required this.preview});
  final String clientName;
  final Map<String, dynamic> review;
  final Future<Map<String, dynamic>> Function(int, Map<String, dynamic>) verify;
  final Future<Map<String, dynamic>> Function(int, Map<String, dynamic>) preview;
  @override
  State<_RetailMappingReviewDialog> createState() => _RetailMappingReviewDialogState();
}

class _RetailMappingReviewDialogState extends State<_RetailMappingReviewDialog> {
  final _form = GlobalKey<FormState>();
  final _product = TextEditingController();
  final _evidence = TextEditingController();
  final _periodIndex = TextEditingController(text: '0');
  String? _taxTreatment;
  Map<String, dynamic>? _quote;
  bool _confirmed = false;
  bool _busy = false;
  bool _verified = false;
  String? _message;
  @override
  void dispose() {
    _product.dispose();
    _evidence.dispose();
    _periodIndex.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_confirmed || !_form.currentState!.validate()) return;
    final revision = int.tryParse(widget.review['revisionId'].toString());
    if (revision == null) return;
    setState(() { _busy = true; _message = null; });
    try {
      final result = await widget.verify(revision, {
        'productCode': _product.text.trim(),
        'evidenceReference': _evidence.text.trim(),
      });
      if (mounted) setState(() {
        _verified = result['status'] == 'MAPPING_REVIEWED_NOT_ACTIVE';
        _message = _verified ? 'Mapping verified. Billing is not active.' : 'Unexpected response. Close and reload before retrying.';
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'Verification failed. Check your permission, independent reviewer status, product and proposal revision. Close and reload if the proposal changed.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _previewVat() async {
    if (_busy || _taxTreatment == null) return;
    final index = int.tryParse(_periodIndex.text.trim());
    final revision = int.tryParse(widget.review['revisionId'].toString());
    if (revision == null || index == null || index < 0 || index > 1200) {
      setState(() { _quote = null; _message = 'Enter a period index between 0 and 1200.'; });
      return;
    }
    setState(() { _busy = true; _message = null; _quote = null; });
    try {
      final result = await widget.preview(revision, {'periodIndex': index, 'taxTreatment': _taxTreatment});
      if (mounted) setState(() {
        if (result['status'] == 'INDICATIVE_PREVIEW_ONLY') {
          _quote = result;
        } else {
          _message = 'Unexpected preview response. Close and reload.';
        }
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'Unable to calculate preview. Check that the proposal is current, the product is saleable and exactly one valid VAT policy covers the indicative invoice date.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _money(dynamic cents) {
    final amount = int.tryParse(cents.toString());
    return amount == null ? '—' : 'R${(amount / 100).toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.review;
    final pending = r['status'] == 'REVIEW_REQUIRED' && !_verified;
    final canPreview = r['status'] == 'MAPPING_REVIEWED_NOT_ACTIVE' || _verified;
    final cents = int.tryParse(r['priceCents'].toString());
    return PopScope(canPop: !_busy, child: AlertDialog(
      title: Text('Review billing mapping — ${widget.clientName}'),
      content: SizedBox(width: 520, child: SingleChildScrollView(child: Form(key: _form,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Independent verification only. This does not activate billing, create invoices or submit to Xero.'),
          const SizedBox(height: 12),
          if (r['status'] == 'NOT_CONFIGURED') const Text('No billing proposal exists.') else ...[
            Text('Proposal revision: ${r['revisionId']}'),
            Text('Local customer: ${r['partnerNumber']}'),
            Text('Description: ${r['description']}'),
            Text('Frequency: ${r['cycle']}'),
            if (cents != null) Text('Price before tax: R${(cents / 100).toStringAsFixed(2)}'),
            Text('First period: ${r['firstPeriodStart']}'),
            Text('Payment terms: ${r['paymentTermsDays']} days'),
            Text('Created by: ${r['createdBy']}'),
            if (r['status'] == 'MAPPING_REVIEWED_NOT_ACTIVE') ...[
              const Divider(),
              Text('Verified by: ${r['verifiedBy']}'),
              Text('Verified at: ${r['verifiedAt']}'),
              Text('Product ID: ${r['productId']}'),
              Text('Evidence reference: ${r['evidenceReference']}'),
            ],
          ],
          if (pending) ...[
            const Divider(),
            TextFormField(controller: _product, enabled: !_busy, maxLength: 100,
              decoration: const InputDecoration(labelText: 'Billing product code'),
              validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null),
            TextFormField(controller: _evidence, enabled: !_busy, maxLength: 255,
              decoration: const InputDecoration(labelText: 'Customer agreement / evidence reference'),
              validator: (v) => v == null || v.trim().isEmpty ? 'Required' : null),
            CheckboxListTile(contentPadding: EdgeInsets.zero, value: _confirmed,
              onChanged: _busy ? null : (v) => setState(() => _confirmed = v == true),
              title: const Text('I independently checked the customer agreement and billing product against this revision.')),
          ],
          if (canPreview) ...[
            const Divider(),
            const Text('Indicative VAT preview (not an approved tax classification)'),
            TextField(controller: _periodIndex, enabled: !_busy, keyboardType: TextInputType.number,
              onChanged: (_) => setState(() => _quote = null),
              decoration: const InputDecoration(labelText: 'Period index (0 = first period)')),
            DropdownButtonFormField<String>(value: _taxTreatment,
              decoration: const InputDecoration(labelText: 'Tax treatment for preview'),
              items: const [DropdownMenuItem(value: 'STANDARD', child: Text('Standard VAT')),
                DropdownMenuItem(value: 'ZERO_RATED', child: Text('Zero-rated')),
                DropdownMenuItem(value: 'EXEMPT', child: Text('Exempt')),
                DropdownMenuItem(value: 'NO_TAX', child: Text('No tax'))],
              onChanged: _busy ? null : (v) => setState(() { _taxTreatment = v; _quote = null; })),
            OutlinedButton(onPressed: _busy || _taxTreatment == null ? null : _previewVat,
              child: const Text('Calculate VAT preview')),
            if (_quote != null) ...[
              Text('Period: ${_quote!['periodStart']} to ${_quote!['periodEnd']}'),
              Text('Indicative invoice date: ${_quote!['illustrativeInvoiceDate']}'),
              Text('Indicative due date: ${_quote!['illustrativeDueDate']}'),
              Text('Net: ${_money(_quote!['netCents'])}'),
              Text('VAT (${_quote!['vatRatePercent']}%): ${_money(_quote!['taxCents'])}'),
              Text('Total: ${_money(_quote!['totalCents'])}', style: const TextStyle(fontWeight: FontWeight.bold)),
              const Text('The billing price is exclusive of VAT. No invoice or accounting entry has been created.'),
            ],
          ],
          if (_message != null) Text(_message!),
        ]),
      ))),
      actions: [TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Close')),
        if (pending) FilledButton(onPressed: _busy || !_confirmed ? null : _submit,
          child: Text(_busy ? 'Verifying…' : 'Verify mapping'))],
    ));
  }
}


class _RetailAgreementDialog extends StatefulWidget {
  const _RetailAgreementDialog({required this.agreement, required this.mapping,
    required this.preview, required this.approve, required this.prepare,
    required this.createDraft, required this.issueLocal, required this.reloadAgreement, required this.xeroAction, required this.setAutoDraft,
    required this.loadPriceChanges, required this.proposePriceChange, required this.approvePriceChange,
    required this.loadLifecycle, required this.lifecycleAction});
  final Map<String, dynamic> agreement, mapping;
  final Future<Map<String, dynamic>> Function(int, Map<String, dynamic>) preview, approve;
  final Future<Map<String, dynamic>> Function() prepare, reloadAgreement;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) setAutoDraft, proposePriceChange, approvePriceChange;
  final Future<Map<String, dynamic>> Function() loadPriceChanges, loadLifecycle;
  final Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) lifecycleAction;
  final Future<Map<String, dynamic>> Function(int) createDraft;
  final Future<Map<String, dynamic>> Function(int, Map<String, dynamic>) issueLocal;
  final Future<Map<String, dynamic>> Function(int, String, Map<String, dynamic>) xeroAction;
  @override State<_RetailAgreementDialog> createState() => _RetailAgreementDialogState();
}

class _RetailAgreementDialogState extends State<_RetailAgreementDialog> {
  final _evidence = TextEditingController();
  final _issueEvidence = TextEditingController();
  final _automationEvidence = TextEditingController();
  late Map<String, dynamic> _agreement = Map.of(widget.agreement);
  Map<String, dynamic>? _quote;
  late Map<String, dynamic>? _period = _pendingPeriod(widget.agreement);
  static Map<String, dynamic>? _pendingPeriod(Map<String, dynamic> data) => data['pendingPeriod'] is Map
      ? Map<String, dynamic>.from(data['pendingPeriod'] as Map) : null;
  String? _tax, _message;
  bool _busy = false, _confirmed = false;
  int? get _revision => int.tryParse(widget.mapping['revisionId'].toString());
  bool get _lifecycleActive => _agreement['lifecycleState'] == 'ACTIVE';
  bool get _approved => _agreement['status'] == 'APPROVED_POSTING_DISABLED';
  bool get _canReview => _agreement['status'] == 'NOT_APPROVED' &&
      widget.mapping['status'] == 'MAPPING_REVIEWED_NOT_ACTIVE' && _revision != null;
  @override void dispose() { _evidence.dispose(); _issueEvidence.dispose(); _automationEvidence.dispose(); super.dispose(); }

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try { await operation(); }
    catch (_) { if (mounted) setState(() => _message = 'Request failed. Check permission, agreement status, dates and current customer assignment. Reload before retrying an uncertain approval.'); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _preview() => _run(() async {
    if (!_canReview || _tax == null) return;
    setState(() { _quote = null; _confirmed = false; });
    final result = await widget.preview(_revision!, {'periodIndex': 0, 'taxTreatment': _tax});
    if (!mounted) return;
    if (result['status'] != 'INDICATIVE_PREVIEW_ONLY' || result['taxTreatment'] != _tax ||
        int.tryParse(result['revisionId'].toString()) != _revision) throw StateError('Unexpected preview');
    setState(() => _quote = result);
  });
  Future<void> _approve() => _run(() async {
    if (!_canReview || _quote == null || !_confirmed || _tax == null || _evidence.text.trim().isEmpty || _evidence.text.trim().length > 255) return;
    final result = await widget.approve(_revision!, {'taxTreatment': _tax, 'evidenceReference': _evidence.text.trim()});
    if (!mounted) return;
    if (result['status'] != 'APPROVED_POSTING_DISABLED') throw StateError('Unexpected approval');
    setState(() { _agreement = {...result, 'taxTreatment': _tax}; _quote = null; _confirmed = false; });
    final refreshed = await widget.reloadAgreement();
    if (mounted) setState(() => _agreement = refreshed);
  });
  Future<void> _reloadBilling() => _run(() async {
    final refreshed = await widget.reloadAgreement();
    if (!mounted) return;
    setState(() { _agreement = refreshed; _period = _pendingPeriod(refreshed); _issueEvidence.clear(); });
  });
  Future<void> _setAutoDraft(bool enabled) => _run(() async {
    final revision = int.tryParse(_agreement['revisionId'].toString());
    final evidence = _automationEvidence.text.trim();
    if (!_approved || revision == null || _agreement['autoDraftConfigurationAllowed'] != true ||
        (enabled && _agreement['autoDraftAvailable'] != true) || evidence.isEmpty || evidence.length > 255) return;
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: Text(enabled ? 'Enable automatic test drafts?' : 'Pause automatic drafts?'),
      content: Text(enabled ? 'MAWA will generate local draft invoices for due periods in this approved agreement. Issuance, email and Xero posting still require separate authorisation.' : 'No new automatic drafts will be generated. Existing invoices and prepared periods remain unchanged.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(enabled ? 'Enable' : 'Pause'))],
    ));
    if (!mounted || confirmed != true) return;
    final result = await widget.setAutoDraft({'revisionId': revision, 'enabled': enabled, 'evidenceReference': evidence});
    if (result['autoDraftEnabled'] != enabled || int.tryParse(result['revisionId'].toString()) != revision) throw StateError('Unexpected automation response');
    final refreshed = await widget.reloadAgreement();
    if (!mounted) return;
    setState(() { _agreement = refreshed; _period = _pendingPeriod(refreshed); _automationEvidence.clear(); });
  });
  Future<void> _prepare() => _run(() async {
    if (!_approved) return;
    final result = await widget.prepare();
    if (!mounted) return;
    if (!['PREPARED_NOT_POSTED', 'DRAFT_CREATED'].contains(result['status'])) throw StateError('Unexpected period');
    setState(() { _period = result; _issueEvidence.clear(); });
  });
  Future<void> _createDraft() => _run(() async {
    final index = int.tryParse(_period?['periodIndex']?.toString() ?? '');
    if (!_approved || _agreement['draftCreationAllowed'] != true || index == null ||
        _period?['status'] != 'PREPARED_NOT_POSTED') return;
    final result = await widget.createDraft(index);
    if (!mounted) return;
    if (result['status'] != 'DRAFT_CREATED' || result['invoiceId'] == null) throw StateError('Unexpected draft');
    setState(() => _period = {..._period!, ...result});
  });
  Future<void> _issueLocal() => _run(() async {
    final index = int.tryParse(_period?['periodIndex']?.toString() ?? '');
    final invoiceId = _period?['invoiceId']?.toString();
    final evidence = _issueEvidence.text.trim();
    if (!_approved || _agreement['localIssueAllowed'] != true || index == null || invoiceId == null ||
        _period?['status'] != 'DRAFT_CREATED' || evidence.isEmpty || evidence.length > 255) return;
    final actualDate = _agreement['issuanceBusinessDate']?.toString();
    if (actualDate == null) throw StateError('Reload agreement for issuance business date');
    final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
      title: const Text('Issue local test invoice?'),
      content: Text('Actual invoice date: $actualDate. Payment terms run from this date; the service period remains unchanged. Historical periods require an enabled test tenant and unchanged VAT policy. Xero, email and payments remain disabled.'),
      actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Issue locally'))],
    ));
    if (!mounted || confirmed != true) return;
    final result = await widget.issueLocal(index, {'invoiceId': invoiceId, 'evidenceReference': evidence, 'confirmedIssueDate': actualDate});
    if (!mounted) return;
    if (result['status'] != 'LOCAL_ISSUED' || result['invoiceId']?.toString() != invoiceId) throw StateError('Unexpected issuance');
    setState(() { _period = {..._period!, ...result}; _issueEvidence.clear(); });
    final refreshed = await widget.reloadAgreement();
    if (mounted) setState(() => _agreement = refreshed);
  });
  Future<void> _openXero() => _run(() async {
    final data = await widget.reloadAgreement();
    if (!mounted) return;
    setState(() => _agreement = data);
    if (data['xeroTestAllowed'] != true || data['xeroEligiblePeriods'] is! List) return;
    final periods = (data['xeroEligiblePeriods'] as List).whereType<Map>().map((p) => Map<String, dynamic>.from(p)).toList();
    if (periods.isEmpty) {
      setState(() => _message = 'No eligible same-day issued standard-VAT periods.');
      return;
    }
    await showDialog<void>(context: context, barrierDismissible: false,
      builder: (_) => _RecurringXeroTestDialog(periods: periods, action: widget.xeroAction, emailTestAllowed: data['emailTestAllowed'] == true, recipientReviewAllowed: data['recipientReviewAllowed'] == true, paymentPreviewAllowed: data['paymentPreviewAllowed'] == true, paymentCaptureAllowed: data['paymentCaptureAllowed'] == true, xeroPaymentTestAllowed: data['xeroPaymentTestAllowed'] == true));
    if (!mounted) return;
    final refreshed = await widget.reloadAgreement();
    if (mounted) setState(() => _agreement = refreshed);
  });
  String _money(dynamic cents) {
    final value = int.tryParse(cents.toString());
    return value == null ? '—' : 'R${(value / 100).toStringAsFixed(2)}';
  }
  Widget _amounts(Map<String, dynamic> row) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text('Period: ${row['periodStart']} to ${row['periodEnd']}'),
    Text('Indicative invoice date: ${row['invoiceDate'] ?? row['illustrativeInvoiceDate']}'),
    Text('Indicative due date: ${row['dueDate'] ?? row['illustrativeDueDate']}'),
    if (row['actualInvoiceDate'] != null) Text('Actual invoice date: ${row['actualInvoiceDate']}'),
    if (row['actualDueDate'] != null) Text('Actual due date: ${row['actualDueDate']}'),
    Text('Net: ${_money(row['netCents'])} | VAT: ${_money(row['taxCents'])} | Total: ${_money(row['totalCents'])}'),
  ]);
  @override Widget build(BuildContext context) => PopScope(canPop: !_busy, child: AlertDialog(
    title: const Text('Recurring billing agreement'),
    content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      const Text('Local draft creation and test issuance require separate authorisation. Xero test posting is separately restricted; email, credits and payments remain disabled.'),
      const SizedBox(height: 12),
      Text('Agreement status: ${_agreement['status']}'),
      if (_approved) ...[
        Text('Approved revision: ${_agreement['revisionId']}'),
        Text('Lifecycle: ${_agreement['lifecycleState'] ?? 'Unavailable — refresh or update backend'}'),
        if (!_lifecycleActive) const Text('New billing and price changes are blocked until active status is verified.'),
        OutlinedButton(onPressed: _busy || _agreement['lifecycleState'] == null ? null : () => _run(() async {
          final revision = int.tryParse(_agreement['revisionId'].toString());
          if (revision == null) return;
          // Invalidate parent state before opening: if reload fails, do not allow stale billing actions.
          setState(() { _agreement = {..._agreement, 'lifecycleState': null}; _period = null; });
          await showDialog<void>(context: context, barrierDismissible: false,
            builder: (_) => _RecurringLifecycleDialog(revision: revision, loadAgreement: widget.reloadAgreement,
              load: widget.loadLifecycle, action: widget.lifecycleAction));
          if (!mounted) return;
          final refreshed = await widget.reloadAgreement();
          if (mounted) setState(() { _agreement = refreshed; _period = _pendingPeriod(refreshed); });
        }), child: const Text('Agreement lifecycle and approval history')),
        Text('Effective from: ${_agreement['effectiveFrom']}'),
        Text('VAT treatment: ${_agreement['taxTreatment']}'),
        if (_agreement['approvedBy'] != null) Text('Approved by: ${_agreement['approvedBy']}'),
        const SizedBox(height: 12),
        Text('Automatic test drafts: ${_agreement['autoDraftEnabled'] == true ? 'Enabled on agreement' : 'Paused'}'),
        if (_agreement['autoDraftAvailable'] != true)
          const Text('Automatic generation is unavailable in this environment.'),
        if (_agreement['autoDraftChangedBy'] != null)
          Text('Last changed by: ${_agreement['autoDraftChangedBy']}'),
        if (_agreement['autoDraftConfigurationAllowed'] == true &&
            (_agreement['autoDraftEnabled'] == true || (_lifecycleActive && _agreement['autoDraftAvailable'] == true))) ...[
          TextField(controller: _automationEvidence, enabled: !_busy, maxLength: 255,
            decoration: const InputDecoration(labelText: 'Automation evidence reference'), onChanged: (_) => setState(() {})),
          OutlinedButton(onPressed: _busy || _automationEvidence.text.trim().isEmpty ? null : () => _setAutoDraft(_agreement['autoDraftEnabled'] != true),
            child: Text(_agreement['autoDraftEnabled'] == true ? 'Pause automatic drafts' : 'Enable automatic test drafts')),
        ],
        OutlinedButton(onPressed: _busy ? null : _reloadBilling, child: const Text('Refresh billing status')),
        OutlinedButton(onPressed: _busy || !_lifecycleActive ? null : () => _run(() async {
          final revision = int.tryParse(_agreement['revisionId'].toString());
          if (revision == null) return;
          setState(() { _agreement = {..._agreement, 'lifecycleState': null}; _period = null; });
          await showDialog<void>(context: context, barrierDismissible: false,
            builder: (_) => _RecurringPriceChangeDialog(revision: revision,
              loadAgreement: widget.reloadAgreement,
              mapping: int.tryParse(widget.mapping['revisionId'].toString()) == revision ? widget.mapping : const {},
              load: widget.loadPriceChanges, propose: widget.proposePriceChange,
              approve: widget.approvePriceChange));
          if (!mounted) return;
          final refreshed = await widget.reloadAgreement();
          if (mounted) setState(() { _agreement = refreshed; _period = _pendingPeriod(refreshed); });
        }), child: const Text('Recurring price amendments')),
        if (_agreement['lastLocalIssue'] is Map)
          Text('Last locally issued invoice: ${_agreement['lastLocalIssue']['invoiceId']}'),
        if (_agreement['xeroTestAllowed'] == true)
          OutlinedButton(onPressed: _busy ? null : _openXero, child: const Text('Xero test posting and reconciliation')),
        const SizedBox(height: 12),
        FilledButton(onPressed: _busy || !_lifecycleActive ? null : _prepare, child: const Text('Prepare due period')),
        if (_period != null) ...[
          Text(_period!['status'] == 'LOCAL_ISSUED' ? 'Locally issued — Xero test posting is separate' :
            _period!['status'] == 'DRAFT_CREATED' ? 'Local draft created — not issued' : 'Prepared — not posted'),
          _amounts(_period!),
          if (_period!['invoiceId'] != null) Text('Invoice ID: ${_period!['invoiceId']}'),
          if (_lifecycleActive && _agreement['draftCreationAllowed'] == true && _period!['status'] == 'PREPARED_NOT_POSTED')
            FilledButton(onPressed: _busy ? null : _createDraft, child: const Text('Create local draft invoice')),
          if (_agreement['localIssueAllowed'] == true && _period!['status'] == 'DRAFT_CREATED') ...[
            TextField(controller: _issueEvidence, enabled: !_busy, maxLength: 255,
              decoration: const InputDecoration(labelText: 'Local issuance evidence'), onChanged: (_) => setState(() {})),
            FilledButton(onPressed: _busy || _issueEvidence.text.trim().isEmpty ? null : _issueLocal,
              child: const Text('Issue local test invoice')),
          ],
        ],
      ] else if (_canReview) ...[
        Text('Revision: $_revision | Customer: ${widget.mapping['partnerNumber']}'),
        Text('Product: ${widget.mapping['productId']}'),
        Text('Description: ${widget.mapping['description']}'),
        Text('Start: ${widget.mapping['firstPeriodStart']} | ${widget.mapping['cycle']}'),
        Text('Price: ${_money(widget.mapping['priceCents'])} | Terms: ${widget.mapping['paymentTermsDays']} days'),
        Text('Author: ${widget.mapping['createdBy']} | Reviewer: ${widget.mapping['verifiedBy']}'),
        DropdownButtonFormField<String>(value: _tax, decoration: const InputDecoration(labelText: 'Approved VAT treatment'),
          items: ['STANDARD', 'ZERO_RATED', 'EXEMPT', 'NO_TAX'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
          onChanged: _busy ? null : (v) => setState(() { _tax = v; _quote = null; _confirmed = false; })),
        TextField(controller: _evidence, enabled: !_busy, maxLength: 255, decoration: const InputDecoration(labelText: 'Approval evidence reference'), onChanged: (_) => setState(() => _confirmed = false)),
        OutlinedButton(onPressed: _busy || _tax == null ? null : _preview, child: const Text('Preview first period')),
        if (_quote != null) ...[
          _amounts(_quote!),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: _confirmed, onChanged: _busy ? null : (v) => setState(() => _confirmed = v == true), title: const Text('I independently approve these terms and VAT treatment.')),
          FilledButton(onPressed: _busy || !_confirmed || _evidence.text.trim().isEmpty ? null : _approve, child: const Text('Approve agreement')),
        ],
      ] else const Text('A current independently reviewed proposal is required, or this agreement status is not supported.'),
      if (_busy) const LinearProgressIndicator(),
      if (_message != null) Text(_message!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
    ]))),
    actions: [TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Close'))],
  ));
}


/// Lifecycle mutations are never retried automatically. State and history are reloaded before further changes.
class _RecurringLifecycleDialog extends StatefulWidget {
  const _RecurringLifecycleDialog({required this.revision, required this.loadAgreement, required this.load, required this.action});
  final int revision;
  final Future<Map<String, dynamic>> Function() loadAgreement, load;
  final Future<Map<String, dynamic>> Function(String, Map<String, dynamic>) action;
  @override State<_RecurringLifecycleDialog> createState() => _RecurringLifecycleDialogState();
}

class _RecurringLifecycleDialogState extends State<_RecurringLifecycleDialog> {
  final _evidence = TextEditingController();
  List<Map<String, dynamic>> _changes = [];
  String? _state, _selected, _message;
  bool _busy = false, _loaded = false, _available = false;
  int _refreshVersion = 0;
  @override void initState() { super.initState(); _refresh(); }
  @override void dispose() { _evidence.dispose(); super.dispose(); }
  bool get _validEvidence => _evidence.text.trim().isNotEmpty && _evidence.text.trim().length <= 255;
  bool _current(Map<String, dynamic> row) => int.tryParse(row['revisionId'].toString()) == widget.revision;
  bool get _pending => _changes.any((row) => _current(row) && row['status'] == 'PROPOSED');
  List<String> get _actions => switch (_state) {
    'ACTIVE' => ['SUSPEND', 'CANCEL'],
    'SUSPENDED' => ['REACTIVATE', 'CANCEL'],
    _ => <String>[],
  };
  String _warning(String target) => switch (target) {
    'SUSPENDED' => 'Suspension stops new billing but does not waive charges. Suspended periods remain billable after reactivation.',
    'ACTIVE' => 'Reactivation preserves the original schedule and accrued charges. Automatic drafts must be enabled separately.',
    'CANCELLED' => 'Cancellation is permanent. Approval requires the next unbilled service period to start today (Johannesburg business date), with no unfinished periods. No proration or arrears waiver.',
    _ => 'The server validates the transition.',
  };
  String _target(String? action) => const {'SUSPEND':'SUSPENDED','REACTIVATE':'ACTIVE','CANCEL':'CANCELLED'}[action] ?? '';
  Future<void> _read() async {
    final agreement = await widget.loadAgreement();
    final history = await widget.load();
    final raw = history['changes'];
    final state = agreement['lifecycleState'];
    if (agreement['status'] != 'APPROVED_POSTING_DISABLED' ||
        int.tryParse(agreement['revisionId'].toString()) != widget.revision ||
        !const ['ACTIVE','SUSPENDED','CANCELLED'].contains(state) ||
        raw is! List || raw.any((v) => v is! Map)) throw StateError('Agreement changed or invalid lifecycle data');
    if (!mounted) return;
    setState(() {
      _state = state as String; _selected = null; _refreshVersion++;
      _changes = raw.map((v) => Map<String, dynamic>.from(v as Map)).toList();
      _available = agreement['lifecycleAvailable'] == true && history['available'] == true;
      _loaded = true;
    });
  }
  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try { await work(); }
    catch (_) { if (mounted) setState(() {
      _loaded = false; _available = false;
      _message = 'Request failed or outcome unknown. Refresh agreement and history before retrying. Check permission, outstanding billing periods and effective dates.';
    }); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _refresh() => _run(_read);
  Future<void> _submit(String operation, {Map<String, dynamic>? row}) => _run(() async {
    if (!_loaded || !_available || !_validEvidence) return;
    final evidence = _evidence.text.trim();
    final selected = _selected;
    final requestId = row == null ? null : int.tryParse(row['requestId'].toString());
    if (operation == 'propose') {
      if (_pending || !_actions.contains(selected)) return;
    } else if (row == null || requestId == null || requestId <= 0 || !_current(row) || row['status'] != 'PROPOSED' || row['fromState'] != _state) { return; }
    final target = row == null ? _target(selected) : row['toState'].toString();
    final confirmed = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (ctx) => AlertDialog(title: Text(operation == 'approve' ? 'Independently approve lifecycle change?' : operation == 'withdraw' ? 'Withdraw your pending request?' : 'Propose lifecycle change?'),
        content: Text('$_state → $target\n${operation == 'withdraw' ? 'Withdrawal does not change the agreement.' : _warning(target)}\nEvidence: $evidence'),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm'))]));
    if (!mounted || confirmed != true) return;
    final result = await widget.action(operation, {'revisionId': widget.revision,
      if (operation == 'propose') 'action': selected else 'requestId': requestId,
      'evidenceReference': evidence});
    final expected = const {'propose':'PROPOSED','approve':'APPROVED','withdraw':'WITHDRAWN'}[operation];
    if (result['status'] != expected) throw StateError('Unexpected lifecycle response');
    if (!mounted) return;
    _evidence.clear();
    await _read();
    if (mounted) setState(() => _message = operation == 'propose' ? 'Request proposed. Independent approval required.' : 'Request ${expected!.toLowerCase()}. Agreement refreshed.');
  });
  @override Widget build(BuildContext context) => PopScope(canPop: !_busy, child: AlertDialog(
    title: const Text('Agreement lifecycle'),
    content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('Agreement revision: ${widget.revision}'),
      Text('Current state: ${_loaded ? _state : 'Not verified'}'),
      const Text('Independent approval is mandatory. Existing invoices remain unchanged. The server verifies employee permissions and ownership.'),
      OutlinedButton(onPressed: _busy ? null : _refresh, child: const Text('Refresh agreement and history')),
      if (_loaded && !_available) const Text('Lifecycle changes are disabled in this environment. History is read-only.'),
      if (_loaded && _available && (_actions.isNotEmpty || _pending)) ...[
        TextField(controller: _evidence, enabled: !_busy, maxLength: 255, decoration: const InputDecoration(labelText: 'Evidence reference'), onChanged: (_) => setState(() {})),
        if (!_pending && _actions.isNotEmpty) ...[
          DropdownButtonFormField<String>(key: ValueKey(_refreshVersion), value: _selected, decoration: const InputDecoration(labelText: 'Lifecycle action'),
            items: _actions.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: _busy ? null : (v) => setState(() => _selected = v)),
          if (_selected != null) Text(_warning(_target(_selected))),
          FilledButton(onPressed: !_busy && _validEvidence && _actions.contains(_selected) ? () => _submit('propose') : null, child: const Text('Propose change')),
        ],
        if (_pending) const Text('An outstanding request must be resolved first.'),
      ],
      if (_loaded && _changes.isEmpty) const Text('No lifecycle requests.'),
      if (_loaded) for (final row in _changes) ...[
        const Divider(),
        Text('${row['fromState']} → ${row['toState']} | ${row['status']}'),
        Text('Request: ${row['requestId']} | Revision: ${row['revisionId']}'),
        Text('Proposed by: ${row['proposedBy']} | ${row['proposedAt']}'),
        Text('Proposal evidence: ${row['proposalEvidence']}'),
        if (row['approvedBy'] != null) Text('Approved by: ${row['approvedBy']} | ${row['approvedAt']} | ${row['approvalEvidence']}'),
        if (row['withdrawnBy'] != null) Text('Withdrawn by: ${row['withdrawnBy']} | ${row['withdrawnAt']} | ${row['withdrawalEvidence']}'),
        if (_available && _current(row) && row['status'] == 'PROPOSED' && row['fromState'] == _state) ...[
          OutlinedButton(onPressed: !_busy && _validEvidence ? () => _submit('approve', row: row) : null, child: const Text('Independently approve')),
          OutlinedButton(onPressed: !_busy && _validEvidence ? () => _submit('withdraw', row: row) : null, child: const Text('Withdraw own request')),
        ],
      ],
      if (_busy) const LinearProgressIndicator(),
      if (_message != null) Text(_message!),
    ]))),
    actions: [TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Close'))],
  ));
}

/// Server-authoritative price history. Never retry a mutation automatically.
class _RecurringPriceChangeDialog extends StatefulWidget {
  const _RecurringPriceChangeDialog({required this.revision, required this.mapping, required this.load, required this.loadAgreement,
    required this.propose, required this.approve});
  final int revision;
  final Map<String, dynamic> mapping;
  final Future<Map<String, dynamic>> Function() load, loadAgreement;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic>) propose, approve;
  @override State<_RecurringPriceChangeDialog> createState() => _RecurringPriceChangeDialogState();
}

class _RecurringPriceChangeDialogState extends State<_RecurringPriceChangeDialog> {
  final _index = TextEditingController();
  final _price = TextEditingController();
  final _evidence = TextEditingController();
  List<Map<String, dynamic>> _changes = [];
  bool _busy = false, _available = false, _loaded = false, _proration = false;
  DateTime? _businessDate, _selectedDate;
  String? _message;
  @override void initState() { super.initState(); _refresh(); }
  @override void dispose() { _index.dispose(); _price.dispose(); _evidence.dispose(); super.dispose(); }
  int? get _periodIndex {
    final v = int.tryParse(_index.text.trim());
    return v != null && v >= 0 && v <= 1200 ? v : null;
  }
  DateTime? get _start => _periodIndex == null ? null :
      RecurringProrationPreview.boundary(widget.mapping, _periodIndex!);
  DateTime? get _next => _periodIndex == null ? null :
      RecurringProrationPreview.boundary(widget.mapping, _periodIndex! + 1);
  DateTime? get _firstSelectable {
    final start = _start, today = _businessDate, next = _next;
    if (start == null || today == null || next == null) return null;
    final tomorrow = today.add(const Duration(days: 1));
    final first = start.isAfter(today) ? start : tomorrow;
    return first.isBefore(next) ? first : null;
  }
  DateTime? get _effective {
    final start = _start, first = _firstSelectable, next = _next;
    if (start == null || first == null || next == null) return null;
    final date = _proration ? (_selectedDate ?? (start == first ? start : null)) : start;
    return date != null && !date.isBefore(first) && date.isBefore(next) ? date : null;
  }
  bool _current(Map<String, dynamic> row) =>
      int.tryParse(row['revisionId'].toString()) == widget.revision;
  bool _canUsePeriod(int index, {bool approving = false}) {
    for (final row in _changes.where(_current)) {
      final i = int.tryParse(row['periodIndex'].toString());
      if (i == null) return false;
      if (row['status'] == 'APPROVED' && i >= index) return false;
      if (!approving && i == index) return false;
    }
    return true;
  }
  RecurringProrationPreview? _preview({Map<String, dynamic>? change}) {
    final period = change == null ? _periodIndex : int.tryParse(change['periodIndex'].toString());
    final price = change == null ? _priceCents : RecurringProrationPreview.price(change['priceCents']);
    final effective = change == null ? _effective : RecurringProrationPreview.parseDate(change['effectiveFrom']);
    if (!_loaded || period == null || price == null || effective == null ||
        (change != null && !_current(change))) return null;
    return RecurringProrationPreview.calculate(mapping: widget.mapping, history: _changes,
      revision: widget.revision, period: period, effective: effective, newPriceCents: price);
  }
  bool _canSubmit({Map<String, dynamic>? change}) {
    if (!_loaded || !_available || !_evidenceValid) return false;
    final quote = _preview(change: change), today = _businessDate;
    final index = change == null ? _periodIndex : int.tryParse(change['periodIndex'].toString());
    if (quote == null || today == null || index == null || !quote.effective.isAfter(today) ||
        (!_proration && quote.oldDays != 0) || !_canUsePeriod(index, approving: change != null)) return false;
    return change == null || (change['status'] == 'PROPOSED' && _current(change) &&
        int.tryParse(change['changeId'].toString()) != null);
  }
  Future<void> _pickEffectiveDate() async {
    final first = _firstSelectable, next = _next;
    if (_busy || !_proration || first == null || next == null) return;
    DateTime local(DateTime d) => DateTime(d.year, d.month, d.day);
    final picked = await showDatePicker(context: context, initialDate: local(_effective ?? first),
      firstDate: local(first), lastDate: local(next.subtract(const Duration(days: 1))),
      helpText: 'Select effective price date');
    if (!mounted || picked == null) return;
    setState(() => _selectedDate = DateTime.utc(picked.year, picked.month, picked.day));
  }
  String _breakdown(RecurringProrationPreview quote) =>
      'Service period: ${RecurringProrationPreview.iso(quote.start)} to ${RecurringProrationPreview.iso(quote.end)}\n'
      'Previous full-period price: ${_amount(quote.oldPriceCents)} × ${quote.oldDays}/${quote.totalDays} days\n'
      'New full-period price: ${_amount(quote.newPriceCents)} × ${quote.newDays}/${quote.totalDays} days\n'
      'Indicative affected-period net: ${_amount(quote.netCents)}\n'
      'Following full periods: ${_amount(quote.newPriceCents)} (until another amendment).\n'
      'Excludes VAT. Final amounts and eligibility are validated by the server.';
  int? get _priceCents {
    final match = RegExp(r'^([0-9]{1,11})(?:\.([0-9]{1,2}))?$').firstMatch(_price.text.trim());
    if (match == null) return null;
    final cents = int.parse(match.group(1)!) * 100 + int.parse((match.group(2) ?? '').padRight(2, '0'));
    return cents > 0 && cents <= 1000000000000 ? cents : null;
  }
  bool get _evidenceValid => _evidence.text.trim().isNotEmpty && _evidence.text.trim().length <= 255;
  String _amount(dynamic raw) {
    final cents = int.tryParse(raw.toString());
    if (cents == null || cents < 0) return 'Unavailable';
    return 'R${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
  }
  Future<void> _read() async {
    final agreement = await widget.loadAgreement();
    final result = await widget.load();
    final today = RecurringProrationPreview.parseDate(agreement['issuanceBusinessDate']);
    final active = agreement['lifecycleState'] == 'ACTIVE' &&
        int.tryParse(agreement['revisionId'].toString()) == widget.revision;
    final raw = result['changes'];
    if (raw is! List || raw.any((v) => v is! Map)) throw StateError('Invalid price history');
    final changes = raw.map((v) => Map<String, dynamic>.from(v as Map)).toList();
    if (!mounted) return;
    setState(() {
      _changes = changes;
      _available = active && today != null && result['available'] == true;
      _proration = _available && result['prorationAvailable'] == true;
      _businessDate = today; _selectedDate = null; _loaded = true;
    });
  }
  Future<void> _run(Future<void> Function() work) async {
    if (_busy) return;
    setState(() { _busy = true; _message = null; });
    try { await work(); }
    catch (_) { if (mounted) setState(() {
      _loaded = false; _available = false; _proration = false; _selectedDate = null;
      _message = 'Request unsuccessful or outcome unknown. Refresh history before attempting another change. Check permission, dates and agreement status.';
    }); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _refresh() => _run(_read);
  Future<void> _submit({Map<String, dynamic>? change}) => _run(() async {
    if (!_canSubmit(change: change)) return;
    final approving = change != null;
    final evidence = _evidence.text.trim();
    final period = _periodIndex, price = _priceCents;
    final changeId = change != null ? int.tryParse(change['changeId'].toString()) : null;
    if (change != null && (changeId == null || change['status'] != 'PROPOSED' ||
        int.tryParse(change['revisionId'].toString()) != widget.revision)) return;
    if (!approving && (period == null || price == null)) return;
    final quote = _preview(change: change)!;
    final date = RecurringProrationPreview.iso(quote.effective);
    final description = 'Effective: $date\n${_breakdown(quote)}';
    final confirmed = await showDialog<bool>(context: context, barrierDismissible: false,
      builder: (ctx) => AlertDialog(title: Text(approving ? 'Independently approve price?' : 'Propose price change?'),
        content: SingleChildScrollView(child: Text('$description\nEvidence: $evidence\nExisting invoices remain unchanged.')),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Confirm'))]));
    if (confirmed != true || !mounted) return;
    final result = approving
      ? await widget.approve({'revisionId': widget.revision, 'changeId': changeId, 'evidenceReference': evidence})
      : await widget.propose({'revisionId': widget.revision, 'periodIndex': period, 'priceCents': price, 'evidenceReference': evidence, if (_proration) 'effectiveFrom': date});
    if (result['status'] != (approving ? 'APPROVED' : 'PROPOSED') ||
        (!approving && result['effectiveFrom']?.toString() != date) ||
        (approving && int.tryParse(result['changeId'].toString()) != changeId)) {
      throw StateError('Unexpected response');
    }
    if (!mounted) return;
    _evidence.clear(); _index.clear(); _price.clear();
    await _read();
    if (mounted) setState(() => _message = approving ? 'Price amendment approved.' : 'Price amendment proposed. Independent approval required.');
  });
  @override Widget build(BuildContext context) => PopScope(canPop: !_busy, child: AlertDialog(
    title: const Text('Recurring price amendments'),
    content: SizedBox(width: 520, child: SingleChildScrollView(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text('Agreement revision: ${widget.revision}'),
      Text(_proration ? 'Select a future effective date within the service period. The effective day uses the new price.' :
        'Only future service-period boundaries are available. Period 0 is the first agreement period.'),
      OutlinedButton(onPressed: _busy ? null : _refresh, child: const Text('Refresh price history')),
      if (!_loaded) const Text('Price history has not been verified.'),
      if (_loaded && !_available) const Text('Amendments are disabled or the active agreement/date could not be verified. History remains available.'),
      if (_loaded && _available && RecurringProrationPreview.boundary(widget.mapping, 0) == null)
        const Text('Matching agreement mapping is unavailable. Reopen the agreement with verified terms before changing prices.'),
      if (_businessDate != null) Text('Johannesburg business date: ${RecurringProrationPreview.iso(_businessDate!)}'),
      if (_loaded && _changes.isEmpty) const Text('No price amendments.'),
      if (_loaded && _available) ...[
        TextField(controller: _index, enabled: !_busy, keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Effective period index (0–1200)'), onChanged: (_) => setState(() => _selectedDate = null)),
        if (_start != null && _next != null) Text('Service period: ${RecurringProrationPreview.iso(_start!)} to ${RecurringProrationPreview.iso(_next!.subtract(const Duration(days: 1)))}'),
        if (_periodIndex != null && _firstSelectable == null) const Text('No verified future date in this period.'),
        if (_proration) OutlinedButton.icon(
          onPressed: !_busy && _firstSelectable != null ? _pickEffectiveDate : null,
          icon: const Icon(Icons.calendar_today_outlined),
          label: Text(_effective == null ? 'Select effective date' : RecurringProrationPreview.iso(_effective!))),
        if (!_proration && _effective != null) Text('Effective date: ${RecurringProrationPreview.iso(_effective!)}'),
        if (_periodIndex != null && !_canUsePeriod(_periodIndex!))
          const Text('This period conflicts with existing price amendments.'),
        TextField(controller: _price, enabled: !_busy, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'New recurring price (ZAR, excl. VAT)'), onChanged: (_) => setState(() {})),
        if (_preview() != null) ...[
          const SizedBox(height: 8),
          Text(_breakdown(_preview()!)),
        ],
        TextField(controller: _evidence, enabled: !_busy, maxLength: 255,
          decoration: const InputDecoration(labelText: 'Proposal or approval evidence'), onChanged: (_) => setState(() {})),
        FilledButton(onPressed: !_busy && _canSubmit() ? () => _submit() : null,
          child: const Text('Propose price change')),
      ],
      if (_loaded) for (final change in _changes) ...[
        const Divider(),
        Text('${_amount(change['priceCents'])} — ${change['status']}'),
        Text('Effective: ${change['effectiveFrom']} | Period: ${change['periodIndex']} | Revision: ${change['revisionId']}'),
        Text('Proposed by: ${change['proposedBy']} | ${change['proposedAt']}'),
        Text('Proposal evidence: ${change['proposalEvidence']}'),
        if (change['approvedBy'] != null) Text('Approved by: ${change['approvedBy']} | ${change['approvedAt']}'),
        if (change['approvalEvidence'] != null) Text('Approval evidence: ${change['approvalEvidence']}'),
        if (change['status'] == 'PROPOSED' && _current(change)) ...[
          if (_preview(change: change) != null) Text(_breakdown(_preview(change: change)!))
          else const Text('Financial preview unavailable. Verify agreement terms and refresh.'),
          if (_available) OutlinedButton(onPressed: !_busy && _canSubmit(change: change) ? () => _submit(change: change) : null,
            child: const Text('Independently approve')),
          if (_available && !_canSubmit(change: change))
            const Text('Approval requires valid future terms, enabled date policy and evidence.'),
        ],
      ],
      if (_busy) const LinearProgressIndicator(),
      if (_message != null) Text(_message!),
    ]))),
    actions: [TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Close'))],
  ));
}

/// Separate interactive test posting. Never retries a financial POST automatically.
class _RecurringXeroTestDialog extends StatefulWidget {
  const _RecurringXeroTestDialog({required this.periods, required this.action, required this.emailTestAllowed, required this.recipientReviewAllowed, required this.paymentPreviewAllowed, required this.paymentCaptureAllowed, required this.xeroPaymentTestAllowed});
  final bool emailTestAllowed, recipientReviewAllowed, paymentPreviewAllowed, paymentCaptureAllowed, xeroPaymentTestAllowed;
  final List<Map<String, dynamic>> periods;
  final Future<Map<String, dynamic>> Function(int, String, Map<String, dynamic>) action;
  @override State<_RecurringXeroTestDialog> createState() => _RecurringXeroTestDialogState();
}

class _RecurringXeroTestDialogState extends State<_RecurringXeroTestDialog> {
  final _evidence = TextEditingController();
  final _releaseEvidence = TextEditingController();
  Map<String, dynamic>? _releaseResult;
  bool _releaseMustCheck = false;
  final _recipientEvidence = TextEditingController(), _deposit = TextEditingController(), _paymentEvidence = TextEditingController();
  Map<String, dynamic>? _recipientResult, _paymentResult, _capturedPayment;
  bool _paymentConfirmed = false, _paymentMustCheck = false;
  late String _selected = widget.periods.first['periodIndex'].toString();
  Map<String, dynamic>? _result, _preview, _emailPreview, _emailResult;
  bool _emailConfirmed = false;
  bool _busy = false, _confirmed = false, _mustCheck = false;
  String? _message;
  Map<String, dynamic> get _period => widget.periods.firstWhere((p) => p['periodIndex'].toString() == _selected);
  String get _status => (_result?['status'] ?? _period['xeroStatus'] ?? 'NOT_RESERVED').toString();
  bool get _pending => ['RESERVED', 'RECONCILIATION_REQUIRED'].contains(_status);
  bool get _notReserved => _status == 'NOT_RESERVED' || _status == 'PREVIEW_ONLY';
  @override void initState() { super.initState(); _deposit.addListener(_depositChanged); }
  void _depositChanged() { if (mounted) setState(() { _paymentResult = null; _paymentConfirmed = false; _paymentEvidence.clear(); }); }
  @override void dispose() { _deposit.removeListener(_depositChanged); _evidence.dispose(); _recipientEvidence.dispose(); _deposit.dispose(); _paymentEvidence.dispose(); _releaseEvidence.dispose(); super.dispose(); }

  void _reset(String value) => setState(() {
    _selected = value; _result = null; _preview = null; _confirmed = false;
    _emailPreview = null; _emailResult = null; _emailConfirmed = false;
    _mustCheck = false; _message = null; _evidence.clear();
    _recipientResult = null; _paymentResult = null; _capturedPayment = null; _releaseResult = null; _releaseMustCheck = false; _releaseEvidence.clear();
    _paymentConfirmed = false; _paymentMustCheck = false; _paymentEvidence.clear(); _recipientEvidence.clear(); _deposit.clear();
  });
  String _money(dynamic cents) {
    final n = int.tryParse(cents.toString());
    return n == null ? '—' : 'R${(n / 100).toStringAsFixed(2)}';
  }
  Future<void> _call(String action) async {
    if (_busy) return;
    if (action == 'preview' && (!_notReserved || _mustCheck)) return;
    if (action == 'reconcile' && !_pending) return;
    if (action == 'submit' && (_mustCheck || !_confirmed || _preview == null || _evidence.text.trim().isEmpty || !_notReserved)) return;
    final index = int.parse(_selected);
    final invoiceId = _period['invoiceId']?.toString();
    if (invoiceId == null || invoiceId.isEmpty) return;
    final body = <String, dynamic>{'invoiceId': invoiceId};
    if (action == 'submit') {
      body['approvalHash'] = _preview!['approvalHash'];
      body['evidenceReference'] = _evidence.text.trim();
    }
    setState(() { _busy = true; _message = null; });
    try {
      if (action == 'submit') {
        final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
          title: const Text('Create authorised invoice in test Xero?'),
          content: const Text('This sends a financial invoice to the explicitly selected test organisation. An uncertain response requires reconciliation, not resubmission. No email, credit note or payment release is authorised.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Submit test invoice'))],
        ));
        if (!mounted || confirmed != true) return;
      }
      if (action == 'preview' || action == 'submit' || action == 'status') {
        setState(() { _preview = null; _confirmed = false; });
      }
      final result = await widget.action(index, action, body);
      if (!mounted) return;
      if (result['invoiceId']?.toString() != invoiceId || result['testOnly'] != true) throw StateError('Unexpected posting result');
      final status = result['status']?.toString();
      if (!['NOT_RESERVED', 'PREVIEW_ONLY', 'RESERVED', 'RECONCILIATION_REQUIRED', 'POSTED'].contains(status)) throw StateError('Unexpected posting status');
      setState(() {
        _result = result;
        _preview = status == 'PREVIEW_ONLY' && action == 'preview' ? result : null;
        _confirmed = false;
        _mustCheck = false;
        if (status == 'POSTED') _evidence.clear();
        if (status == 'NOT_RESERVED') _message = 'No committed reservation is visible. Preview again before any deliberate submission; do not assume an earlier request has finished.';
      });
    } catch (error) {
      if (mounted) setState(() {
        _preview = null; _confirmed = false;
        if (action == 'submit' || action == 'reconcile' || action == 'status') _mustCheck = true;
        _message = '${_friendly(error)}. Check posting status before any further submission.';
      });
    } finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _emailCall(String action) async {
    if (_busy || !widget.emailTestAllowed || _status != 'POSTED') return;
    final invoiceId = _period['invoiceId']?.toString();
    if (invoiceId == null || invoiceId.isEmpty) return;
    final body = <String, dynamic>{'invoiceId': invoiceId};
    if (action == 'email-submit') {
      if (!_emailConfirmed || _emailPreview == null) return;
      body['emailApprovalHash'] = _emailPreview!['emailApprovalHash'];
    }
    setState(() { _busy = true; _message = null; });
    try {
      final result = await widget.action(int.parse(_selected), action, body);
      if (!mounted) return;
      if (result['invoiceId']?.toString() != invoiceId || result['testOnly'] != true) throw StateError('Unexpected test mail result');
      final status = result['status']?.toString();
      if (!['EMAIL_PREVIEW_ONLY', 'EMAIL_OUTBOX', 'EMAIL_NOT_QUEUED'].contains(status)) throw StateError('Unexpected test mail status');
      setState(() {
        _emailConfirmed = false;
        if (status == 'EMAIL_PREVIEW_ONLY') { _emailPreview = result; _emailResult = null; }
        else { _emailResult = result; _emailPreview = null; }
      });
    } catch (error) {
      if (mounted) setState(() {
        _emailConfirmed = false; _emailPreview = null;
        _message = '${_friendly(error)}. Check the email status before further action; the same invoice uses the same durable email key.';
      });
    } finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _readinessCall(String action) async {
    if (_busy || _status != 'POSTED') return;
    if (action == 'payment-preview' ? (!widget.paymentPreviewAllowed || _paymentMustCheck || _capturedPayment?['status'] == 'PAYMENT_CAPTURED_LOCAL') : !widget.recipientReviewAllowed) return;
    final invoiceId = _period['invoiceId']?.toString();
    if (invoiceId == null || invoiceId.isEmpty) return;
    final body = <String, dynamic>{'invoiceId': invoiceId};
    if (action == 'recipient-verify') {
      if (_recipientResult?['status'] != 'RECIPIENT_PREVIEW' || _recipientEvidence.text.trim().isEmpty) return;
      body['recipientHash'] = _recipientResult!['recipientHash'];
      body['evidenceReference'] = _recipientEvidence.text.trim();
    }
    if (action == 'payment-preview') body['depositId'] = _deposit.text.trim();
    setState(() { _busy = true; _message = null; });
    try {
      final result = await widget.action(int.parse(_selected), action, body);
      if (!mounted) return;
      if (result['invoiceId']?.toString() != invoiceId || result['testOnly'] != true) throw StateError('Unexpected readiness result');
      if (action == 'payment-preview') {
        if (result['status'] != 'PAYMENT_PREVIEW_ONLY' || result['allocationAllowed'] != false) throw StateError('Unexpected payment preview');
        setState(() { _paymentResult = result; _paymentConfirmed = false; _paymentEvidence.clear(); });
      } else {
        if (!['RECIPIENT_PREVIEW', 'RECIPIENT_REVIEWED', 'RECIPIENT_CHANGED'].contains(result['status']) || result['deliveryAllowed'] != false) throw StateError('Unexpected recipient review');
        setState(() => _recipientResult = result);
      }
    } catch (error) {
      if (mounted) setState(() { _recipientResult = null; _paymentResult = null; _message = _friendly(error); });
    } finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _paymentCall(String action) async {
    if (_busy || !widget.paymentCaptureAllowed || _status != 'POSTED') return;
    final invoiceId = _period['invoiceId']?.toString();
    if (invoiceId == null || invoiceId.isEmpty) return;
    final body = <String, dynamic>{'invoiceId': invoiceId};
    if (action == 'payment-capture') {
      if (_paymentMustCheck || _paymentResult?['paymentCaptureAllowed'] != true || !_paymentConfirmed || _paymentEvidence.text.trim().isEmpty || _paymentResult?['paymentApprovalHash'] == null) return;
      body.addAll({'depositId': _paymentResult!['depositId'], 'paymentApprovalHash': _paymentResult!['paymentApprovalHash'], 'evidenceReference': _paymentEvidence.text.trim(), 'confirmed': true});
    }
    setState(() { _busy = true; _message = null; });
    try {
      if (action == 'payment-capture') {
        final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
          title: const Text('Capture local recurring EFT test payment?'),
          content: Text('This creates a real ERP payment, allocates ${body['depositId']}, generates a receipt and submits an EFT cashup in the isolated test tenant. Amount: ${_money(_paymentResult!['invoiceTotalCents'])}. Xero payment is NOT submitted. Reversal is not yet available.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Capture test payment'))],
        ));
        if (!mounted || confirmed != true) return;
        setState(() { _paymentMustCheck = true; _paymentConfirmed = false; });
      }
      final result = await widget.action(int.parse(_selected), action, body);
      if (!mounted) return;
      if (result['invoiceId']?.toString() != invoiceId || result['testOnly'] != true || result['allocationAllowed'] != false || !['PAYMENT_CAPTURED_LOCAL','PAYMENT_NOT_CAPTURED'].contains(result['status'])) throw StateError('Unexpected recurring payment result');
      if (action == 'payment-capture' && result['status'] != 'PAYMENT_CAPTURED_LOCAL') throw StateError('Capture outcome must be checked');
      setState(() { _capturedPayment = result; _paymentResult = null; _paymentConfirmed = false; _paymentMustCheck = false; _paymentEvidence.clear(); });
    } catch (error) {
      if (mounted) setState(() { _paymentMustCheck = true; _paymentResult = null; _paymentConfirmed = false; _message = '${_friendly(error)}. Check the recorded payment status; do not capture another deposit.'; });
    } finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _releaseCall(String operation) async {
    if (_busy || !widget.xeroPaymentTestAllowed || _status != 'POSTED') return;
    final invoiceId = _period['invoiceId']?.toString();
    if (invoiceId == null || invoiceId.isEmpty) return;
    final body = <String, dynamic>{'invoiceId': invoiceId};
    if (operation == 'submit') {
      if (_releaseMustCheck || _releaseResult?['status'] != 'PREVIEW_ONLY' || _releaseEvidence.text.trim().isEmpty) return;
      body.addAll({'approvalHash': _releaseResult!['approvalHash'], 'evidenceReference': _releaseEvidence.text.trim()});
    }
    setState(() { _busy = true; _message = null; });
    try {
      if (operation == 'submit') {
        final confirmed = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
          title: const Text('Release payment to test Xero?'),
          content: const Text('This creates a financial payment in the configured test organisation. An uncertain result must be reconciled, never replayed.'),
          actions: [TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Release test payment'))],
        ));
        if (!mounted || confirmed != true) return;
        setState(() => _releaseMustCheck = true);
      }
      final result = await widget.action(int.parse(_selected), 'payment-release-$operation', body);
      if (!mounted) return;
      if (result['invoiceId']?.toString() != invoiceId || result['testOnly'] != true || !['NOT_RESERVED','PREVIEW_ONLY','RESERVED','RECONCILIATION_REQUIRED','POSTED'].contains(result['status'])) throw StateError('Unexpected payment release result');
      setState(() { _releaseResult = result; _releaseMustCheck = ['RESERVED','RECONCILIATION_REQUIRED'].contains(result['status']); });
    } catch (error) {
      if (mounted) setState(() { _releaseMustCheck = true; _releaseResult = null; _message = '${_friendly(error)}. Check external payment status; do not replay.'; });
    } finally { if (mounted) setState(() => _busy = false); }
  }
  @override Widget build(BuildContext context) => PopScope(canPop: !_busy, child: AlertDialog(
    title: const Text('Recurring invoice — Xero test'),
    content: SizedBox(width: 560, child: SingleChildScrollView(child: Column(
      crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        const Text('Only approved, same-day issued standard-VAT invoices for an explicitly allowed test organisation. No automatic replay.'),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(value: _selected, isExpanded: true,
          decoration: const InputDecoration(labelText: 'Issued billing period'),
          items: widget.periods.map((p) => DropdownMenuItem(value: p['periodIndex'].toString(),
            child: Text('${p['periodStart']} – ${p['periodEnd']}', overflow: TextOverflow.ellipsis))).toList(),
          onChanged: _busy ? null : (value) { if (value != null) _reset(value); }),
        const SizedBox(height: 8),
        Text('MAWA invoice ID: ${_period['invoiceId']}'),
        Text('Posting status: $_status'),
        if (_result?['xeroInvoiceId'] != null) SelectableText('Xero invoice ID: ${_result!['xeroInvoiceId']}'),
        if (_result?['outcome'] != null) Text('Outcome: ${_result!['outcome']}'),
        if (_result?['reconciliationResult'] != null) Text('Reconciliation: ${_result!['reconciliationResult']}'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton(onPressed: _busy ? null : () => _call('status'), child: const Text('Check status')),
          OutlinedButton(onPressed: _busy || !_notReserved || _mustCheck ? null : () => _call('preview'), child: const Text('Preview Xero invoice')),
          if (_pending) FilledButton(onPressed: _busy ? null : () => _call('reconcile'), child: const Text('Check existing Xero invoice')),
        ]),
        if (_preview != null) ...[
          const Divider(),
          SelectableText('Xero organisation: ${_preview!['organisationId']}'),
          SelectableText('Revenue account: ${_preview!['accountCode']} (${_preview!['accountId']})'),
          Text('VAT type: ${_preview!['taxType']} | Rate: ${_preview!['vatRatePercent']}%'),
          Text('Customer: ${_preview!['partnerNumber']}'),
          SelectableText('Xero contact: ${_preview!['contactId']}'),
          Text('Invoice: ${_preview!['invoiceNumber']} | Date: ${_preview!['invoiceDate']} | Due: ${_preview!['dueDate']}'),
          Text('Description: ${_preview!['description']}'),
          Text('Net: ${_money(_preview!['netCents'])} | VAT: ${_money(_preview!['taxCents'])} | Total: ${_money(_preview!['totalCents'])}'),
          const Text('ZAR • Exclusive • AUTHORISED in Xero'),
          TextField(controller: _evidence, enabled: !_busy, maxLength: 255,
            decoration: const InputDecoration(labelText: 'Independent posting evidence'),
            onChanged: (_) => setState(() => _confirmed = false)),
          CheckboxListTile(contentPadding: EdgeInsets.zero, value: _confirmed,
            onChanged: _busy ? null : (v) => setState(() => _confirmed = v == true),
            title: const Text('I have independently verified the test organisation, customer, account, VAT classification and invoice amounts.')),
          FilledButton(onPressed: _busy || !_confirmed || _evidence.text.trim().isEmpty || _mustCheck ? null : () => _call('submit'),
            child: const Text('Submit to test Xero')),
        ],
        if (widget.recipientReviewAllowed && _status == 'POSTED' && _capturedPayment?['status'] != 'PAYMENT_CAPTURED_LOCAL') ...[
          const Divider(),
          const Text('Customer recipient review — evidence only; no email delivery'),
          OutlinedButton(onPressed: _busy ? null : () => _readinessCall('recipient-preview'), child: const Text('Load current customer email')),
          if (_recipientResult != null) ...[
            SelectableText('Customer contact: ${_recipientResult!['recipient']}'),
            Text('Review: ${_recipientResult!['status']}'),
            if (_recipientResult!['status'] == 'RECIPIENT_PREVIEW') ...[
              TextField(controller: _recipientEvidence, enabled: !_busy, maxLength: 255, decoration: const InputDecoration(labelText: 'Evidence of customer-authorised billing recipient'), onChanged: (_) => setState(() {})),
              FilledButton(onPressed: _busy || _recipientEvidence.text.trim().isEmpty ? null : () => _readinessCall('recipient-verify'), child: const Text('Record verified recipient (no email)')),
            ],
          ],
        ],
        if (widget.paymentPreviewAllowed && _status == 'POSTED') ...[
          const Divider(),
          const Text('Recurring EFT payment — isolated test tenant only'),
          if (widget.paymentCaptureAllowed) OutlinedButton(onPressed: _busy ? null : () => _paymentCall('payment-status'), child: const Text('Check recorded payment status')),
          if (_capturedPayment?['status'] == 'PAYMENT_CAPTURED_LOCAL') ...[
            Text('Local payment captured: ${_money(_capturedPayment!['amountCents'])} | Balance: ${_money(_capturedPayment!['balanceCents'])}'),
            SelectableText('Deposit: ${_capturedPayment!['depositId']} | Receipt: ${_capturedPayment!['receiptNo']} | Batch: ${_capturedPayment!['paymentBatchNo']}'),
            Text('EFT cashup: ${_capturedPayment!['cashupNo']} — ${_capturedPayment!['cashupStatus']}'),
            Text('Xero payment: ${_capturedPayment!['xeroPaymentStatus']}. Ordinary reversal is blocked.'),
          ] else ...[
            if (_paymentMustCheck) const Text('Payment outcome uncertain. Check recorded payment status first.'),
            AbsorbPointer(absorbing: _busy || _paymentMustCheck, child: BankDepositIdField(controller: _deposit, isRequired: true)),
            OutlinedButton(onPressed: _busy || _paymentMustCheck || _deposit.text.trim().isEmpty ? null : () => _readinessCall('payment-preview'), child: const Text('Check exact credit candidate')),
            if (_paymentResult != null) ...[
              Text('Available: ${_money(_paymentResult!['availableCents'])} | Invoice: ${_money(_paymentResult!['invoiceTotalCents'])}'),
              Text('Deposit: ${_paymentResult!['depositId']} | Date: ${_paymentResult!['depositDate']} | Reference: ${_paymentResult!['bankReference']}'),
              Text(_paymentResult!['exactCandidate'] == true ? 'Exact candidate; independent payment review still required.' : 'Not an exact unallocated credit candidate.'),
              if (widget.paymentCaptureAllowed && _paymentResult!['paymentCaptureAllowed'] == true) ...[
                TextField(controller: _paymentEvidence, enabled: !_busy, maxLength: 255, decoration: const InputDecoration(labelText: 'Evidence of authorised bank payment allocation'), onChanged: (_) => setState(() => _paymentConfirmed = false)),
                CheckboxListTile(contentPadding: EdgeInsets.zero, value: _paymentConfirmed, onChanged: _busy ? null : (v) => setState(() => _paymentConfirmed = v == true), title: const Text('I independently confirm the exact credit and understand this creates a local test payment.')),
                FilledButton(onPressed: _busy || _paymentMustCheck || !_paymentConfirmed || _paymentEvidence.text.trim().isEmpty ? null : () => _paymentCall('payment-capture'), child: const Text('Capture local test payment')),
              ],
            ],
          ],
        ],
        if (widget.xeroPaymentTestAllowed && _status == 'POSTED') ...[
          const Divider(),
          const Text('Release approved EFT payment to test Xero'),
          const Text('An approved EFT cashup and independent authorisation are required.'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(onPressed: _busy || _releaseMustCheck || _releaseResult?['status'] == 'POSTED' ? null : () => _releaseCall('preview'), child: const Text('Preview approved payment')),
            OutlinedButton(onPressed: _busy ? null : () => _releaseCall('status'), child: const Text('Check external payment status')),
            OutlinedButton(onPressed: _busy ? null : () => _releaseCall('reconcile'), child: const Text('Reconcile existing payment')),
          ]),
          if (_releaseResult != null) ...[
            Text('Status: ${_releaseResult!['status']}'),
            if (_releaseResult!['xeroPaymentId'] != null) SelectableText('Xero payment ID: ${_releaseResult!['xeroPaymentId']}'),
            if (_releaseResult!['status'] == 'PREVIEW_ONLY') ...[
              SelectableText('Organisation: ${_releaseResult!['organisationId']} | Bank account: ${_releaseResult!['accountCode']}'),
              Text('Amount: ${_money(_releaseResult!['amountCents'])} | Payment date: ${_releaseResult!['paymentDate']}'),
              SelectableText('Cashup approval: ${_releaseResult!['cashupApprovalId']}'),
              TextField(controller: _releaseEvidence, enabled: !_busy, maxLength: 255, decoration: const InputDecoration(labelText: 'Independent payment posting evidence')),
              FilledButton(onPressed: _busy || _releaseMustCheck ? null : () => _releaseCall('submit'), child: const Text('Release test Xero payment')),
            ],
          ],
          if (_releaseMustCheck) const Text('Check status or reconcile; no automatic replay is permitted.'),
        ],
        if (widget.emailTestAllowed && _status == 'POSTED' && _capturedPayment?['status'] != 'PAYMENT_CAPTURED_LOCAL') ...[
          const Divider(),
          const Text('Test invoice distribution (configured mailbox only; do not pay)'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(onPressed: _busy ? null : () => _emailCall('email-preview'), child: const Text('Preview test email')),
            OutlinedButton(onPressed: _busy ? null : () => _emailCall('email-status'), child: const Text('Check email status')),
          ]),
          if (_emailPreview != null) ...[
            SelectableText('Test recipient: ${_emailPreview!['recipient']}'),
            Text('Invoice: ${_emailPreview!['invoiceNumber']} | Total: ${_money(_emailPreview!['totalCents'])}'),
            CheckboxListTile(contentPadding: EdgeInsets.zero, value: _emailConfirmed,
              onChanged: _busy ? null : (v) => setState(() => _emailConfirmed = v == true),
              title: const Text('I confirm this is an isolated test mailbox and test invoice.')),
            FilledButton(onPressed: _busy || !_emailConfirmed ? null : () => _emailCall('email-submit'), child: const Text('Queue test email')),
          ],
          if (_emailResult?['status'] == 'EMAIL_NOT_QUEUED') const Text('No test email authorisation is visible.'),
          if (_emailResult?['status'] == 'EMAIL_OUTBOX') ...[
            SelectableText('Mail request: ${_emailResult!['requestId']}'),
            SelectableText('Authorised test recipient: ${_emailResult!['recipient']}'),
            Text('Mail status: ${_emailResult!['mailStatus']} | Attempts: ${_emailResult!['attempts']}'),
            const Text('Provider acceptance does not prove delivery. Failed or uncertain test sends are not automatically replayed.'),
          ],
        ],
        if (_busy) const LinearProgressIndicator(),
        if (_message != null) Text(_message!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    ))),
    actions: [TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: const Text('Close'))],
  ));
}
