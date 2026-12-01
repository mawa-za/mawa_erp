import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/api_client.dart';

/// MWE-292: support is closed until a local tenant administrator authorises it.
class TenantSupportAccessScreen extends StatefulWidget {
  const TenantSupportAccessScreen({super.key});

  @override
  State<TenantSupportAccessScreen> createState() => _TenantSupportAccessScreenState();
}

class _TenantSupportAccessScreenState extends State<TenantSupportAccessScreen> {
  final ApiClient _api = ApiClient();
  bool _busy = false;
  Map<String, dynamic> _status = const {'status': 'CLOSED'};
  String? _otp; // Show once only; never persist to device storage.
  String? _error;
  int _minutes = 30;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Map<String, dynamic>> _request(String? action, {Object? body}) async {
    final response = action == null
        ? await _api.get('/v2/tenant-support-access')
        : await _api.post('/v2/tenant-support-access/$action', body: body);
    if (response.statusCode != 200) {
      var reason = response.body;
      try {
        final data = jsonDecode(response.body);
        if (data is Map && data['message'] != null) reason = data['message'].toString();
      } catch (_) {}
      throw Exception(reason.isNotEmpty ? reason : 'Support access request was denied.');
    }
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }

  Future<void> _load() async {
    setState(() { _busy = true; _error = null; });
    try {
      final result = await _request(null);
      if (mounted) setState(() => _status = result);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _run(String action, {Object? body}) async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; _otp = null; });
    try {
      final result = await _request(action, body: body);
      if (mounted) setState(() {
        _status = result;
        _otp = result['otp']?.toString();
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final isOpen = _status['status'] != 'CLOSED';
    return Scaffold(
      appBar: AppBar(title: const Text('MAWA Support access')),
      body: Center(child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const Text('Tenant-controlled support access', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          const Text('MAWA platform administrators cannot connect to your ERP unless you issue an OTP or open a temporary support window. Only authorised tenant administrators can manage this setting.'),
          const SizedBox(height: 24),
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(isOpen ? Icons.lock_open : Icons.lock_outline),
                const SizedBox(width: 8),
                Text(isOpen ? 'Support access ${_status['status'] == 'OTP_ISSUED' ? '— OTP issued' : _status['status'] == 'ACTIVE_SESSION' ? '— session active' : 'OPEN'}' : 'Support access CLOSED',
                    style: Theme.of(context).textTheme.titleMedium),
              ]),
              if (isOpen) ...[
                const SizedBox(height: 8),
                Text('Authorised by: ${_status['issuedBy'] ?? 'Tenant administrator'}'),
                Text('Expires: ${_status['expiresAt'] ?? ''}'),
                const SizedBox(height: 8),
                const Text('Closing support access also revokes all current platform sessions authorised by this grant.'),
              ],
            ],
          ))),
          const SizedBox(height: 24),
          Text('Option 1: One-time support code', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('Generate an 8-digit code and share it directly with MAWA Support. The code can be used once and expires in 10 minutes. A redeemed support session may last up to 60 minutes unless you revoke it.'),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
            onPressed: _busy ? null : () => _run('otp'),
            icon: const Icon(Icons.password), label: const Text('Generate support OTP'),
          )),
          if (_otp != null) Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(
            crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Copy this code now — it will not be displayed again.'),
              const SizedBox(height: 8),
              SelectableText(_otp!, style: const TextStyle(fontSize: 30, letterSpacing: 6, fontWeight: FontWeight.bold)),
              TextButton.icon(onPressed: () async { await Clipboard.setData(ClipboardData(text: _otp!)); },
                icon: const Icon(Icons.copy), label: const Text('Copy code')),
            ],
          ))),
          const Divider(height: 40),
          Text('Option 2: Temporary support window', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('Open access for an exact time. All new and existing sessions created through this window expire when the window closes.'),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            value: _minutes,
            decoration: const InputDecoration(labelText: 'Allow access for', border: OutlineInputBorder()),
            items: const [15, 30, 60, 120, 240].map((v) => DropdownMenuItem(
              value: v, child: Text(v < 60 ? '$v minutes' : '${v ~/ 60} hour${v > 60 ? 's' : ''}'))).toList(),
            onChanged: _busy ? null : (v) => setState(() => _minutes = v ?? 30),
          ),
          const SizedBox(height: 12),
          Align(alignment: Alignment.centerLeft, child: FilledButton.icon(
            onPressed: _busy ? null : () => _run('window', body: {'minutes': _minutes}),
            icon: const Icon(Icons.schedule), label: const Text('Open support window'),
          )),
          const SizedBox(height: 28),
          if (isOpen) OutlinedButton.icon(
            onPressed: _busy ? null : () => _run('close'),
            icon: const Icon(Icons.block), label: const Text('Revoke access immediately'),
          ),
          if (_busy) const Padding(padding: EdgeInsets.all(14), child: LinearProgressIndicator()),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(
            _error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          const SizedBox(height: 24),
          const Text('Every platform connection still requires a support reason and is audited. Opening this access does not grant platform employees additional ERP permissions.'),
        ]),
      )),
    );
  }
}
