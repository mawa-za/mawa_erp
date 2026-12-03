import 'package:flutter/material.dart';

import '../../features/partners/models/partner.dart';
import '../../features/partners/partner_service.dart';
import '../errors/app_error.dart';
import 'quick_customer_payload.dart';

Future<Partner?> showQuickCustomerCreateDialog(BuildContext context) {
  return showDialog<Partner>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const QuickCustomerCreateDialog(),
  );
}

/// Shared by quotations, invoices, appointments and other customer transactions.
class QuickCustomerCreateDialog extends StatefulWidget {
  const QuickCustomerCreateDialog({super.key});

  @override
  State<QuickCustomerCreateDialog> createState() =>
      _QuickCustomerCreateDialogState();
}

class _QuickCustomerCreateDialogState extends State<QuickCustomerCreateDialog> {
  final _formKey = GlobalKey<FormState>();
  final _firstNames = TextEditingController();
  final _surname = TextEditingController();
  final _organisationName = TextEditingController();
  final _contactNumber = TextEditingController();
  final _email = TextEditingController();
  String _partnerType = 'INDIVIDUAL';
  bool _saving = false;
  String? _error;

  String? _contactValidator(String? _) {
    if (_contactNumber.text.trim().isEmpty && _email.text.trim().isEmpty) {
      return 'Enter a contact number or email address';
    }
    return null;
  }

  Future<void> _create() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final customer = await PartnerService().createPartner(
        buildQuickCustomerPayload(
          partnerType: _partnerType,
          firstNames: _firstNames.text,
          surname: _surname.text,
          organisationName: _organisationName.text,
          contactNumber: _contactNumber.text,
          email: _email.text,
        ),
      );
      if (mounted) Navigator.of(context).pop(customer);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyErrorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOrganisation = _partnerType == 'ORGANISATION';
    return AlertDialog(
      title: const Text('Quick Create Customer'),
      content: SizedBox(
        width: 480,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Customer type'),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment<String>(
                      value: 'INDIVIDUAL',
                      icon: Icon(Icons.person_outline),
                      label: Text('Individual'),
                    ),
                    ButtonSegment<String>(
                      value: 'ORGANISATION',
                      icon: Icon(Icons.business_outlined),
                      label: Text('Organisation'),
                    ),
                  ],
                  selected: {_partnerType},
                  onSelectionChanged: _saving
                      ? null
                      : (values) => setState(() {
                            _partnerType = values.first;
                            _error = null;
                          }),
                ),
                const SizedBox(height: 12),
                if (isOrganisation)
                  TextFormField(
                    key: const ValueKey('quick-customer-organisation-name'),
                    controller: _organisationName,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Organisation name *',
                      prefixIcon: Icon(Icons.business_outlined),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Organisation name is required'
                        : null,
                  )
                else ...[
                  TextFormField(
                    key: const ValueKey('quick-customer-first-names'),
                    controller: _firstNames,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'First name(s) *',
                      prefixIcon: Icon(Icons.person_outline),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'First name(s) are required'
                        : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    key: const ValueKey('quick-customer-surname'),
                    controller: _surname,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Surname *',
                      prefixIcon: Icon(Icons.badge_outlined),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Surname is required'
                        : null,
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _contactNumber,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Contact number',
                    prefixIcon: Icon(Icons.phone_outlined),
                  ),
                  validator: _contactValidator,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email address',
                    prefixIcon: Icon(Icons.email_outlined),
                  ),
                  validator: (value) {
                    final email = value?.trim() ?? '';
                    if (email.isNotEmpty &&
                        !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
                      return 'Enter a valid email address';
                    }
                    return null;
                  },
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton.icon(
          onPressed: _saving ? null : _create,
          icon: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.person_add_alt_1_outlined),
          label: const Text('Create Customer'),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _firstNames.dispose();
    _surname.dispose();
    _organisationName.dispose();
    _contactNumber.dispose();
    _email.dispose();
    super.dispose();
  }
}
