import 'package:flutter/material.dart';
import '../../../core/utils/app_date_utils.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:printing/printing.dart';
import '../models/membership_detail.dart';
import '../models/dependent.dart';
import '../models/premium.dart';
import '../models/receipt_response.dart';
import '../models/membership_plan.dart' hide DependentType;
import '../models/membership_claim.dart';
import '../../partners/models/partner.dart';
import '../services/membership_service.dart';
import '../services/membership_details_pdf_service.dart';
import '../services/receipt_cancellation_service.dart';
import '../../partners/partner_service.dart';
import '../../partners/screens/partner_detail_screen.dart';
import '../../settings/services/pos_printing_service.dart';
import '../../../core/services/setting_service.dart';
import '../../../core/widgets/attachment_section.dart';
import 'add_dependent_screen.dart';
import 'edit_dependent_screen.dart';
import 'membership_claim_create_screen.dart';
import 'membership_claim_detail_screen.dart';
import 'capture_premium_payment_dialog.dart';
import 'capture_manual_premium_receipt_dialog.dart';
import 'transfer_premium_payment_dialog.dart';
import '../widgets/membership_change_section.dart';
import '../../approvals/widgets/approval_history_section.dart';
import '../utils/membership_claim_eligibility.dart';
import 'package:mawa_erp/core/errors/app_error.dart';

class MembershipDetailScreen extends StatefulWidget {
  final String membershipId;
  const MembershipDetailScreen({super.key, required this.membershipId});

  @override
  State<MembershipDetailScreen> createState() => _MembershipDetailScreenState();
}

class _MembershipDetailScreenState extends State<MembershipDetailScreen> {
  bool _isLoading = true;
  MembershipDetail? _detail;
  Partner? _member;
  MembershipPlan? _plan;
  List<Dependent> _dependents = [];
  Map<String, Partner> _dependentPartners = {};
  List<Premium> _premiums = [];
  List<MembershipClaim> _claims = [];
  bool _allowPremiumPaymentTransfer = false;
  Map<String, bool> _paymentPermissions = {};
  int _historyRevision = 0;
  bool _allowDeleteWithoutCashupValidation = false;
  bool _hasPendingMembershipStatusChange = false;
  bool _isRecalculatingPremiums = false;
  bool _isPrintingMembership = false;
  String? _pendingMembershipStatusAction;
  String? _error;
  String _dependentSearch = '';

  String get _normalizedMembershipStatus =>
      (_detail?.status ?? '').trim().toUpperCase().replaceAll('-', '_');

  bool get _isLapsedMembership => _normalizedMembershipStatus == 'LAPSED';
  bool get _isMergedMembership => _normalizedMembershipStatus == 'MERGED';
  int get _dependentsCountedTowardCapacity => _dependents.where((dependent) =>
      dependent.membershipStatus == 'ACTIVE' || dependent.membershipStatus == 'DECEASED').length;
  int get _remainingDependentCapacity =>
      (_plan?.maxDependents ?? 0) <= 0
          ? -1
          : (_plan!.maxDependents - _dependentsCountedTowardCapacity)
              .clamp(0, _plan!.maxDependents)
              .toInt();

  @override
  void initState() {
    super.initState();
    _fetchData();
  }

  Future<void> _fetchData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final detail = await MembershipService().getMembershipDetail(widget.membershipId);
      final dependents = await MembershipService().getMembershipDependents(widget.membershipId);

      final results = await Future.wait([
        PartnerService().getPartnerById(detail.memberId).catchError((e) {
          return Partner(id: detail.memberId, number: '', type: 'INDIVIDUAL', name1: 'Unknown', name2: '', name3: '', identityNumber: '', status: 'INACTIVE');
        }),
        MembershipService().getMembershipPlanById(detail.planId).catchError((e) {
          return MembershipPlan(id: detail.planId, planCode: 'UNKNOWN', name: 'Unknown Plan', description: '', premiumCents: 0, currency: 'ZAR', maxDependents: 0, active: false);
        }),
        MembershipService().getMembershipPremiums(widget.membershipId, oldId: detail.oldId).catchError((e) => <Premium>[]),
        MembershipService().getClaimsByMembership(widget.membershipId).catchError((e) => <MembershipClaim>[]),
        MembershipService().getPendingMembershipStatusChange(widget.membershipId).catchError(
          (e) => <String, dynamic>{'pending': false},
        ),
        MembershipService().getPremiumPaymentPermissions().catchError((_) => <String, bool>{}),
      ]);

      final member = results[0] as Partner;
      final plan = results[1] as MembershipPlan;
      final premiums = results[2] as List<Premium>;
      final claims = results[3] as List<MembershipClaim>;
      final pendingStatusChange = results[4] as Map<String, dynamic>;

      var allowPremiumPaymentTransfer = false;
      var allowDeleteWithoutCashupValidation = false;
      var premiumHistoryMonthLimit = 24;
      try {
        final settings = await SettingService().getSettings();
        for (final setting in settings) {
          if (setting.type.trim().toUpperCase() != 'MEMBERSHIP') continue;
          final value = setting.value.trim().toLowerCase();
          final enabled = value == '1' ||
              value == 'true' ||
              value == 'yes' ||
              value == 'on';
          switch (setting.attribute.trim().toUpperCase()) {
            case 'ALLOW_PREMIUM_PAYMENT_TRANSFER':
              allowPremiumPaymentTransfer = enabled;
              break;
            case 'ALLOW_PREMIUM_PAYMENT_DELETE_WITHOUT_CASHUP_VALIDATION':
              allowDeleteWithoutCashupValidation = enabled;
              break;
            case 'PREMIUM_HISTORY_MONTH_LIMIT':
              final parsed = int.tryParse(setting.value.trim());
              if (parsed != null && parsed > 0) premiumHistoryMonthLimit = parsed;
              break;
          }
        }
      } catch (_) {
        // Restricted correction actions remain disabled when settings cannot load.
      }

      final Map<String, Partner> dependentPartners = {};
      await Future.wait(dependents.map((d) async {
        if (d.dependentPartnerId.isNotEmpty) {
          try {
            final p = await PartnerService().getPartnerById(d.dependentPartnerId);
            dependentPartners[p.id] = p;
          } catch (_) {}
        }
      }));

      premiums.sort((a, b) => b.periodYYYYMM.compareTo(a.periodYYYYMM));
      final visiblePremiums = premiums.take(premiumHistoryMonthLimit).toList();

      if (mounted) {
        setState(() {
          _detail = detail;
          _member = member;
          _plan = plan;
          _dependents = dependents;
          _dependentPartners = dependentPartners;
          _premiums = visiblePremiums;
          _claims = claims;
          _allowPremiumPaymentTransfer = allowPremiumPaymentTransfer;
          _allowDeleteWithoutCashupValidation = allowDeleteWithoutCashupValidation;
          _hasPendingMembershipStatusChange = pendingStatusChange['pending'] == true;
          _pendingMembershipStatusAction = pendingStatusChange['action']?.toString();
          _paymentPermissions = results[5] as Map<String, bool>;
          _historyRevision++;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = friendlyErrorMessage(e);
          _isLoading = false;
        });
      }
    }
  }

  Future<void> _printMembershipDetails() async {
    if (_isPrintingMembership ||
        _detail == null ||
        _member == null ||
        _plan == null) {
      return;
    }
    setState(() => _isPrintingMembership = true);
    try {
      final membership = _detail!;
      final bytes = await MembershipDetailsPdfService().buildPdf(
        membership: membership,
        holder: _member!,
        plan: _plan!,
        // Print the complete loaded list, never the search-filtered view.
        dependents: List<Dependent>.of(_dependents),
        dependentPartners: Map<String, Partner>.of(_dependentPartners),
      );
      await Printing.layoutPdf(
        name: 'Membership_${membership.membershipNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf',
        onLayout: (_) async => bytes,
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to print membership details: ${friendlyErrorMessage(error)}'),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isPrintingMembership = false);
    }
  }

  Future<void> _replaceDependent(Dependent dependent) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => EditDependentScreen(
        membershipId: widget.membershipId,
        dependent: dependent,
      ),
    );
    if (result == true) _fetchData();
  }

  Future<void> _requestHistoricDependentDeceased(Dependent dependent) async {
    var deathDate = DateTime.now();
    final reasonController = TextEditingController();
    final displayName = _dependentPartners[dependent.dependentPartnerId]?.fullName ?? dependent.fullName;
    final membershipStart = DateTime.tryParse(_detail?.startDate ?? '') ?? DateTime(1900);
    final firstDate = membershipStart.isAfter(DateTime.now()) ? DateTime.now() : membershipStart;
    if (deathDate.isBefore(firstDate)) deathDate = firstDate;
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        title: const Text('Mark Historic Dependent Deceased'),
        content: SizedBox(width: 490, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Record the historical death of $displayName on this membership. The action requires approval and will not create a claim.'),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Date of death *'),
            subtitle: Text(DateFormat('dd MMM yyyy').format(deathDate)),
            trailing: const Icon(Icons.calendar_month_outlined),
            onTap: () async {
              final chosen = await showDatePicker(context: context, initialDate: deathDate,
                firstDate: firstDate, lastDate: DateTime.now());
              if (chosen != null) setDialogState(() => deathDate = chosen);
            },
          ),
          TextField(controller: reasonController, maxLines: 3,
            onChanged: (_) => setDialogState(() {}),
            decoration: const InputDecoration(labelText: 'Reason / supporting evidence *', border: OutlineInputBorder())),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
          FilledButton(onPressed: reasonController.text.trim().isEmpty ? null : () => Navigator.pop(context, true),
            child: const Text('SUBMIT FOR APPROVAL')),
        ],
      )),
    );
    if (approved != true) { reasonController.dispose(); return; }
    try {
      await MembershipService().requestDependentDeceased(widget.membershipId, dependent.id,
        DateFormat('yyyy-MM-dd').format(deathDate), reasonController.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Historic deceased status submitted for approval')));
      _fetchData();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(friendlyErrorMessage(e)), backgroundColor: Colors.red));
    } finally { reasonController.dispose(); }
  }

  Future<void> _requestDependentClaimEligibility(Dependent dependent) async {
    final reasonController = TextEditingController();
    var eligibleFrom = DateTime.now();
    final parsedStart = DateTime.tryParse(_detail?.startDate ?? '') ?? DateTime(1900);
    final membershipStart = parsedStart.isAfter(DateTime.now()) ? DateTime.now() : parsedStart;
    final displayName = _dependentPartners[dependent.dependentPartnerId]?.fullName ?? dependent.fullName;
    final approved = await showDialog<bool>(context: context,
      builder: (context) => StatefulBuilder(builder: (context, setDialogState) => AlertDialog(
        title: const Text('Request Claim Eligibility'),
        content: SizedBox(width: 490, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Request an approval to waive the dependent waiting period for $displayName.'),
          const SizedBox(height: 10),
          Text('Current eligible-from date: ${_formatDependentDate(dependent.effectiveFrom)}. '
            'Select the requested eligibility date. Backdating requires explicit approval. '
            'Membership waiting periods and other claim checks continue to apply.'),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Requested eligible-from date *'),
            subtitle: Text(DateFormat('dd MMM yyyy').format(eligibleFrom)),
            trailing: const Icon(Icons.event_available_outlined),
            onTap: () async {
              final chosen = await showDatePicker(context: context,
                initialDate: eligibleFrom, firstDate: membershipStart,
                lastDate: DateTime.now());
              if (chosen != null) setDialogState(() => eligibleFrom = chosen);
            },
          ),
          const SizedBox(height: 14),
          TextField(controller: reasonController, maxLines: 3, onChanged: (_) => setDialogState(() {}),
            decoration: const InputDecoration(labelText: 'Reason for waiting-period override *', border: OutlineInputBorder())),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
          FilledButton(onPressed: reasonController.text.trim().isEmpty ? null : () => Navigator.pop(context, true),
            child: const Text('SUBMIT FOR APPROVAL')),
        ],
      )),
    );
    if (approved != true) { reasonController.dispose(); return; }
    try {
      await MembershipService().requestDependentClaimEligibility(widget.membershipId, dependent.id,
        DateFormat('yyyy-MM-dd').format(eligibleFrom), reasonController.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Dependent claim eligibility submitted for approval')));
      _fetchData();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(friendlyErrorMessage(e)), backgroundColor: Colors.red));
    } finally { reasonController.dispose(); }
  }

  Future<void> _requestDependentTombstoneEligibility(Dependent dependent) async {
    final reasonController = TextEditingController();
    final name = _dependentPartners[dependent.dependentPartnerId]?.fullName ?? dependent.fullName;
    final confirmed = await showDialog<bool>(context: context,
      builder: (context) => StatefulBuilder(builder: (context, update) => AlertDialog(
        title: const Text('Request Tombstone Eligibility'),
        content: SizedBox(width: 470, child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Request approval to mark $name eligible for Tombstone claims on this membership.'),
          const SizedBox(height: 8),
          const Text('This is separate from the waiting-period override. Eligibility is not active until final approval; normal claim checks still apply.'),
          const SizedBox(height: 16),
          TextField(controller: reasonController, maxLines: 3, onChanged: (_) => update(() {}),
            decoration: const InputDecoration(labelText: 'Reason for Tombstone eligibility *', border: OutlineInputBorder())),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
          FilledButton(onPressed: reasonController.text.trim().isEmpty ? null : () => Navigator.pop(context, true),
            child: const Text('SUBMIT FOR APPROVAL')),
        ],
      )),
    );
    if (confirmed != true) { reasonController.dispose(); return; }
    try {
      await MembershipService().requestDependentTombstoneEligibility(
        widget.membershipId, dependent.id, reasonController.text.trim());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Dependent Tombstone eligibility submitted for manual approval')));
      _fetchData();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(friendlyErrorMessage(e)), backgroundColor: Colors.red));
    } finally { reasonController.dispose(); }
  }

  Future<void> _removeDependent(Dependent dependent) async {
    final reasonController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Remove Dependent'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Remove ${dependent.fullName} from active membership cover? The history will be retained.'),
              const SizedBox(height: 16),
              TextField(
                controller: reasonController,
                maxLines: 3,
                onChanged: (_) => setDialogState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Reason *',
                  helperText: 'Approval is required when the membership is at least one month old.',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('CANCEL')),
            FilledButton(
              onPressed: reasonController.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, true),
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('REMOVE'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) {
      reasonController.dispose();
      return;
    }
    try {
      final change = await MembershipService().removeDependent(
        widget.membershipId,
        dependent.id,
        reasonController.text.trim(),
      );
      if (!mounted) return;
      final pending = change.status == 'PENDING_APPROVAL';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(pending
              ? 'Dependent removal submitted for approval'
              : 'Dependent removed successfully'),
          backgroundColor: pending ? Colors.orange[800] : Colors.green[700],
        ),
      );
      _fetchData();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyErrorMessage('Error: $e')), backgroundColor: Colors.red),
        );
      }
    } finally {
      reasonController.dispose();
    }
  }

  Future<void> _resolveSaId({Dependent? dependent}) async {
    final idController = TextEditingController();
    final reasonController = TextEditingController();
    final input = await showDialog<Map<String, String>>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(dependent == null ? 'Resolve member SA-ID' : 'Resolve dependent SA-ID'),
        content: SizedBox(width: 480, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: idController, keyboardType: TextInputType.number, maxLength: 13,
            decoration: const InputDecoration(labelText: 'SA-ID number *', border: OutlineInputBorder())),
          const SizedBox(height: 12),
          TextField(controller: reasonController, maxLines: 3,
            decoration: const InputDecoration(labelText: 'Correction reason *', border: OutlineInputBorder())),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
          FilledButton(onPressed: () {
            final id = idController.text.replaceAll(RegExp(r'\D'), '');
            final reason = reasonController.text.trim();
            if (id.length == 13 && reason.isNotEmpty) Navigator.pop(context, {'id': id, 'reason': reason});
          }, child: const Text('CHECK SA-ID')),
        ],
      ),
    );
    idController.dispose(); reasonController.dispose();
    if (input == null || !mounted) return;
    try {
      final identity = await PartnerService().getIdentity('SA-ID', input['id']!);
      Partner? existing;
      List<String> existingMemberships = const [];
      if (identity?.partner?.trim().isNotEmpty == true) {
        existing = await PartnerService().getPartnerById(identity!.partner!.trim());
        final memberships = await MembershipService().getMemberships(memberIds: [existing.id], size: 50);
        existingMemberships = memberships.content.map((membership) => membership.membershipNo).toList();
      }
      if (!mounted) return;
      final current = dependent == null ? _member : _dependentPartners[dependent.dependentPartnerId];
      final relink = existing != null && existing.id != current?.id;
      final override = await showDialog<bool>(context: context, builder: (context) => AlertDialog(
        title: Text(relink ? 'Existing partner found' : 'Assign SA-ID'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(relink
            ? 'This SA-ID belongs to an existing partner. You can link this membership relationship to that partner, or override the assignment and move the SA-ID to the current partner. Both actions require approval.'
            : 'This SA-ID is not assigned to another partner and will be added to the current partner after approval.'),
          const SizedBox(height: 16),
          if (relink && existing != null) ...[
            Text('Existing partner: ${existing.fullName}', style: const TextStyle(fontWeight: FontWeight.bold)),
            Text('Partner number: ${existing.number}'),
            Text('SA-ID: ${input['id']}'),
            if (existing.birthDate?.isNotEmpty == true) Text('Birth date: ${existing.birthDate}'),
            Text('Status: ${existing.status}'),
            if (existing.phone.isNotEmpty) Text('Phone: ${existing.phone}'),
            if (existing.email.isNotEmpty) Text('Email: ${existing.email}'),
            Text("Memberships: ${existingMemberships.isEmpty ? 'None found' : existingMemberships.join(', ')}"),
          ],
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
          if (relink) OutlinedButton(onPressed: () => Navigator.pop(context, false), child: const Text('LINK EXISTING PARTNER')),
          FilledButton(onPressed: () => Navigator.pop(context, relink), child: Text(relink ? 'OVERRIDE SA-ID' : 'SUBMIT FOR APPROVAL'))],
      ));
      if (override == null) return;
      await MembershipService().requestPartnerIdentityCorrection(widget.membershipId,
        subjectType: dependent == null ? 'MEMBER' : 'DEPENDENT', dependentId: dependent?.id,
        identityNumber: input['id']!, reason: input['reason']!, overrideExistingOwner: override);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Identity correction submitted for approval.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(friendlyErrorMessage('Unable to resolve SA-ID: $error')), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        title: const Text('Membership Details'),
        titleTextStyle: TextStyle(color: colorScheme.onSurface, fontSize: 18, fontWeight: FontWeight.bold),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        elevation: 0,
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _fetchData),
          const SizedBox(width: 8),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildErrorWidget(colorScheme)
              : _buildContent(colorScheme),
      floatingActionButton: _detail != null && !_isLapsedMembership && !_isMergedMembership
              && _remainingDependentCapacity != 0
          ? FloatingActionButton.extended(
              onPressed: () async {
                final result = await showDialog<bool>(
                  context: context,
                  builder: (context) => AddDependentScreen(membershipId: widget.membershipId),
                );
                if (result == true) _fetchData();
              },
              label: const Text('ADD DEPENDENT', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5)),
              icon: const Icon(Icons.person_add_outlined),
            )
          : null,
    );
  }

  Widget _buildErrorWidget(ColorScheme colorScheme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: colorScheme.error.withOpacity(0.5)),
            const SizedBox(height: 16),
            const Text('Failed to load details', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 8),
            Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey[600])),
            const SizedBox(height: 24),
            FilledButton(onPressed: _fetchData, child: const Text('RETRY')),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(ColorScheme colorScheme) {
    final detail = _detail!;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildStatusBanner(detail, colorScheme),
          if (_isMergedMembership) ...[
            const SizedBox(height: 12),
            Card(
              color: Colors.blue.shade50,
              child: ListTile(
                leading: const Icon(Icons.merge_outlined, color: Colors.blue),
                title: const Text('This membership has been merged and is read-only.'),
                subtitle: Text('Its surviving membership contains the consolidated operational history.${detail.mergedAt == null ? '' : ' Merged ${detail.mergedAt}.'}'),
                trailing: detail.mergedIntoMembershipId == null ? null : FilledButton(
                  onPressed: () => Navigator.of(context).pushReplacement(MaterialPageRoute(
                    builder: (_) => MembershipDetailScreen(membershipId: detail.mergedIntoMembershipId!),
                  )),
                  child: const Text('OPEN PRIMARY'),
                ),
              ),
            ),
          ],
          if (_isLapsedMembership) ...[
            const SizedBox(height: 12),
            _buildLapsedRestrictionNotice(),
          ],
          if (!_isMergedMembership && _paymentPermissions['create'] == true) ...[
            const SizedBox(height: 16),
            _buildCapturePaymentButton(colorScheme),
            const SizedBox(height: 10),
            _buildCaptureManualReceiptButton(colorScheme),
          ],
          const SizedBox(height: 24),
          if (_member != null) _buildMemberCard(_member!, colorScheme),
          const SizedBox(height: 32),
          LayoutBuilder(
            builder: (context, constraints) {
              final printButton = OutlinedButton.icon(
                onPressed: _isPrintingMembership || _member == null || _plan == null
                    ? null
                    : _printMembershipDetails,
                icon: _isPrintingMembership
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.print_outlined, size: 18),
                label: const Text('PRINT MEMBERSHIP DETAILS'),
              );
              if (constraints.maxWidth < 590) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionHeader(Icons.info_outline, 'MEMBERSHIP INFORMATION'),
                    const SizedBox(height: 10),
                    printButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: _buildSectionHeader(Icons.info_outline, 'MEMBERSHIP INFORMATION'),
                  ),
                  const SizedBox(width: 12),
                  printButton,
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          _buildMembershipInfoCard(detail, colorScheme),
          const SizedBox(height: 32),
          _buildSectionHeader(Icons.swap_horiz, 'MEMBERSHIP CHANGES'),
          const SizedBox(height: 12),
          MembershipChangeSection(
            membership: detail,
            onChanged: _fetchData,
            readOnly: _isLapsedMembership || _isMergedMembership,
            onApprovalHistory: _showMembershipApprovalHistory,
          ),
          const SizedBox(height: 32),
          Row(
            children: [
              Expanded(child: _buildSectionHeader(Icons.payments_outlined, 'PAYMENT HISTORY')),
              OutlinedButton.icon(
                onPressed: _isRecalculatingPremiums || _isLapsedMembership || _isMergedMembership || _paymentPermissions['edit'] != true ? null : _recalculatePremiums,
                icon: _isRecalculatingPremiums
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync, size: 18),
                label: const Text('RECALCULATE PREMIUMS'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildPremiumSection(colorScheme),
          const SizedBox(height: 32),
          _buildSectionHeader(Icons.people_outline, 'DEPENDENTS'),
          const SizedBox(height: 12),
          _buildDependentsSection(colorScheme),
          const SizedBox(height: 32),
          _buildSectionHeader(Icons.assignment_outlined, 'EXISTING CLAIMS'),
          const SizedBox(height: 12),
          _buildClaimsSection(colorScheme),
          const SizedBox(height: 32),
          _buildSectionHeader(Icons.attach_file, 'DOCUMENTS'),
          const SizedBox(height: 12),
          _buildAttachmentSection(detail.id),
          const SizedBox(height: 80),
        ],
      ),
    );
  }

  Future<void> _showMembershipApprovalHistory() async {
    final colors = Theme.of(context).colorScheme;
    final viewport = MediaQuery.sizeOf(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SizedBox(
          width: 760,
          height: (viewport.height - 40).clamp(160.0, 690.0),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
                decoration: BoxDecoration(
                  color: colors.surface,
                  border: Border(bottom: BorderSide(color: colors.outlineVariant)),
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: colors.primaryContainer,
                      child: Icon(Icons.approval_outlined, color: colors.onPrimaryContainer),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Approval history', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                        Text('Membership ${_detail?.membershipNo ?? ''}',
                            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12)),
                      ],
                    )),
                    IconButton(
                      tooltip: 'Close approval history',
                      onPressed: () => Navigator.of(dialogContext).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(18),
                  child: ApprovalHistorySection(
                    referenceId: widget.membershipId,
                    objectType: 'MEMBERSHIP',
                    refreshRevision: _historyRevision,
                    timeline: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _recalculatePremiums() async {
    setState(() => _isRecalculatingPremiums = true);
    try {
      final result = await MembershipService()
          .recalculateMembershipPremiums(widget.membershipId);
      if (!mounted) return;
      final checked = result['premiumsChecked'] ?? 0;
      final generated = result['premiumsGenerated'] ?? 0;
      final corrected = result['premiumsCorrected'] ?? 0;
      final removed = result['premiumsRemoved'] ?? 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Premium recalculation completed. $generated missing premiums generated, $checked checked, $corrected corrected and $removed invalid pre-start premiums removed.',
          ),
        ),
      );
      await _fetchData();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage(
            'Unable to recalculate membership premiums: $error',
          )),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      if (mounted) setState(() => _isRecalculatingPremiums = false);
    }
  }

  Widget _buildLapsedRestrictionNotice() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.red.withOpacity(0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.red.withOpacity(0.2)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline, color: Colors.red),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'This membership is lapsed. Authorised users may collect premiums, but payment does not restore cover. Reactivation approval is required before other membership actions become available.',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSectionHeader(IconData icon, String title) {
    return Row(
      children: [
        Icon(icon, size: 16, color: Colors.grey[600]),
        const SizedBox(width: 8),
        Text(
          title,
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.grey[600], letterSpacing: 1.2),
        ),
      ],
    );
  }

  Widget _buildStatusBanner(MembershipDetail detail, ColorScheme colorScheme) {
    final normalizedStatus = detail.status.trim().toUpperCase().replaceAll('-', '_');
    Color color;
    switch (normalizedStatus) {
      case 'ACTIVE': color = Colors.green; break;
      case 'WAITING_PERIOD':
      case 'UPGRADE_WAITING_PERIOD':
      case 'SUSPENDED': color = Colors.orange; break;
      case 'INACTIVE': color = Colors.grey.shade700; break;
      case 'CANCELLED':
      case 'CANCELED': color = Colors.red; break;
      case 'LAPSED': color = Colors.red.shade800; break;
      default: color = colorScheme.primary;
    }

    final actions = <MapEntry<String, String>>[];
    switch (normalizedStatus) {
      case 'ACTIVE':
      case 'WAITING_PERIOD':
      case 'UPGRADE_WAITING_PERIOD':
        actions.addAll(const [
          MapEntry('SUSPEND', 'Suspend'),
          MapEntry('DEACTIVATE', 'Deactivate'),
          MapEntry('CANCEL', 'Cancel'),
        ]);
        break;
      case 'SUSPENDED':
        actions.addAll(const [
          MapEntry('REACTIVATE', 'Reactivate'),
          MapEntry('DEACTIVATE', 'Deactivate'),
          MapEntry('CANCEL', 'Cancel'),
        ]);
        break;
      case 'INACTIVE':
        actions.addAll(const [
          MapEntry('REACTIVATE', 'Reactivate'),
          MapEntry('SUSPEND', 'Suspend'),
          MapEntry('CANCEL', 'Cancel'),
        ]);
        break;
      case 'CANCELLED':
      case 'CANCELED':
        actions.add(const MapEntry('REACTIVATE', 'Reactivate'));
        break;
      case 'LAPSED':
        actions.add(const MapEntry('REACTIVATE', 'Reactivate'));
        break;
    }
    if (_hasPendingMembershipStatusChange) {
      actions.clear();
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: color.withOpacity(0.05),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withOpacity(0.2), width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: color.withOpacity(0.1), shape: BoxShape.circle),
                child: Icon(Icons.shield_outlined, color: color, size: 24),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      detail.status.replaceAll('-', ' ').toUpperCase(),
                      style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 1),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Joined: ${detail.joinDate ?? detail.startDate ?? '-'}',
                      style: TextStyle(color: Colors.grey[600], fontSize: 12, fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('PREMIUM', style: TextStyle(color: Colors.grey[500], fontSize: 10, fontWeight: FontWeight.bold)),
                  Text(
                    'R ${detail.premium.toStringAsFixed(2)}',
                    style: TextStyle(color: colorScheme.onSurface, fontWeight: FontWeight.w900, fontSize: 20),
                  ),
                ],
              ),
            ],
          ),
          if (_hasPendingMembershipStatusChange) ...[
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.withOpacity(0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orange.withOpacity(0.25)),
              ),
              child: Text(
                '${(_pendingMembershipStatusAction ?? 'Status change').replaceAll('_', ' ')} request is awaiting approval. Membership access remains restricted until approval is completed.',
                style: TextStyle(color: Colors.orange.shade900, fontWeight: FontWeight.w600, fontSize: 12),
              ),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: actions.map((entry) {
                final destructive = entry.key == 'CANCEL';
                return OutlinedButton.icon(
                  onPressed: () => _requestMembershipStatusChange(entry.key, entry.value),
                  icon: Icon(
                    entry.key == 'REACTIVATE' ? Icons.play_circle_outline :
                    entry.key == 'SUSPEND' ? Icons.pause_circle_outline :
                    entry.key == 'DEACTIVATE' ? Icons.block_outlined : Icons.cancel_outlined,
                    size: 18,
                  ),
                  label: Text(entry.value.toUpperCase()),
                  style: destructive ? OutlinedButton.styleFrom(foregroundColor: Colors.red) : null,
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCaptureManualReceiptButton(ColorScheme colorScheme) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        onPressed: _detail == null || _member == null ? null : () async {
          final result = await showDialog<bool>(
            context: context,
            builder: (context) => CaptureManualPremiumReceiptDialog(membership: _detail!, member: _member!),
          );
          if (result == true) _fetchData();
        },
        icon: const Icon(Icons.receipt_long_outlined),
        label: const Text('CAPTURE OUTSTANDING MANUAL RECEIPT', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.4)),
      ),
    );
  }

  Widget _buildCapturePaymentButton(ColorScheme colorScheme) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: () async {
          final result = await showDialog<bool>(
            context: context,
            builder: (context) => CapturePremiumPaymentDialog(
              membership: _detail!,
              member: _member!,
            ),
          );
          if (result == true) {
            _fetchData();
          }
        },
        icon: const Icon(Icons.add_card_outlined),
        label: const Text('PROCESS PREMIUM PAYMENT', style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 0.5)),
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
      ),
    );
  }

  Widget _buildMemberCard(Partner member, ColorScheme colorScheme) {
    final isDeceased = _detail?.memberStatus == 'DECEASED';
    final canProcessClaim = canProcessMembershipClaim(
      currentMembershipId: widget.membershipId,
      deceasedPartnerId: member.id,
      claims: _claims,
      deceasedOnCurrentMembership: isDeceased,
    );
    final accent = isDeceased ? Colors.purple : colorScheme.primary;
    final needsIdentityCorrection =
        (member.idType ?? '').trim().toUpperCase() != 'SA-ID' ||
        member.identityNumber.trim().isEmpty;
    final details = <MapEntry<IconData, MapEntry<String, String>>>[
      MapEntry(Icons.badge_outlined, MapEntry('Identity',
          member.identityNumber.trim().isEmpty ? 'Not recorded' :
          '${member.idType ?? 'ID'}: ${member.identityNumber}')),
      MapEntry(Icons.cake_outlined, MapEntry('Birth date', AppDateUtils.displayDate(member.birthDate))),
      MapEntry(Icons.wc_outlined, MapEntry('Gender', _displayPremiumValue(member.gender))),
      if (member.phone.trim().isNotEmpty)
        MapEntry(Icons.phone_outlined, MapEntry('Phone', member.phone)),
      if (member.email.trim().isNotEmpty)
        MapEntry(Icons.email_outlined, MapEntry('Email', member.email)),
    ];

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: colorScheme.outlineVariant.withOpacity(0.7)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            CircleAvatar(
              radius: 25,
              backgroundColor: accent.withOpacity(0.09),
              child: Text(
                member.name2.trim().isNotEmpty ? member.name2.trim()[0].toUpperCase() : '?',
                style: TextStyle(color: accent, fontSize: 21, fontWeight: FontWeight.w800),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${member.title ?? ''} ${member.fullName}'.trim(),
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 18,
                        decoration: isDeceased ? TextDecoration.lineThrough : null)),
                const SizedBox(height: 5),
                Text('Member no. ${member.number}',
                    style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant)),
              ],
            )),
            _buildStatusChip(isDeceased ? 'DECEASED' : _detail?.memberStatus ?? 'ACTIVE', isCompact: false),
          ]),
          const SizedBox(height: 14),
          Divider(height: 1, color: colorScheme.outlineVariant),
          const SizedBox(height: 14),
          LayoutBuilder(builder: (context, constraints) {
            final count = constraints.maxWidth >= 760 ? 3 : constraints.maxWidth >= 450 ? 2 : 1;
            const spacing = 12.0;
            final width = (constraints.maxWidth - spacing * (count - 1)) / count;
            return Wrap(
              spacing: spacing,
              runSpacing: 12,
              children: details.map((entry) => SizedBox(
                width: width,
                child: _memberFact(entry.key, entry.value.key, entry.value.value, colorScheme),
              )).toList(),
            );
          }),
          const SizedBox(height: 16),
          Divider(height: 1, color: colorScheme.outlineVariant),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (context) => PartnerDetailScreen(
                    partnerId: member.id, title: 'Member Details', isMemberContext: true,
                  ),
                )),
                icon: const Icon(Icons.open_in_new_outlined, size: 17),
                label: const Text('VIEW MEMBER'),
              ),
              if (needsIdentityCorrection)
                OutlinedButton.icon(
                  onPressed: () => _resolveSaId(),
                  icon: const Icon(Icons.badge_outlined, size: 17),
                  label: const Text('ADD / RESOLVE SA-ID'),
                ),
              if (canProcessClaim && !_isLapsedMembership)
                FilledButton.icon(
                  onPressed: () async {
                    final result = await Navigator.of(context).push(MaterialPageRoute(
                      builder: (context) => MembershipClaimCreateScreen(
                        membership: _detail!, member: _member!, deceasedPartner: _member!,
                      ),
                    ));
                    if (result == true) _fetchData();
                  },
                  icon: const Icon(Icons.request_quote_outlined, size: 17),
                  label: const Text('PROCESS CLAIM'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _memberFact(IconData icon, String label, String value, ColorScheme colorScheme) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
        const SizedBox(width: 9),
        Expanded(child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(color: colorScheme.onSurfaceVariant, fontSize: 11)),
            const SizedBox(height: 2),
            SelectableText(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
          ],
        )),
      ],
    );
  }

  Widget _buildProfileRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          Icon(icon, size: 16, color: Colors.grey[400]),
          const SizedBox(width: 12),
          Text('$label: ', style: TextStyle(color: Colors.grey[500], fontSize: 13, fontWeight: FontWeight.w500)),
          Expanded(child: Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.black87))),
        ],
      ),
    );
  }

  Widget _buildMembershipInfoCard(MembershipDetail detail, ColorScheme colorScheme) {
    String displayEndDate = (detail.endDate == null || detail.endDate!.isEmpty) ? 'N/A' : detail.endDate!;
    final upperEnd = displayEndDate.toUpperCase();
    if (upperEnd == 'ACTIVE' || upperEnd == 'INACTIVE' || upperEnd == 'DECEASED' || upperEnd == 'WAITING-PERIOD') {
      displayEndDate = 'N/A';
    }

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          _buildInfoRow(Icons.numbers_outlined, 'Membership No', detail.membershipNo),
          if (_plan != null) ...[
            const Divider(height: 24),
            _buildInfoRow(Icons.inventory_2_outlined, 'Insurance Plan', _plan!.name),
            const Divider(height: 24),
            _buildInfoRow(Icons.payments_outlined, 'Plan Base Premium', 'R ${_plan!.premium.toStringAsFixed(2)}'),
          ],
          const Divider(height: 24),
          _buildInfoRow(Icons.account_balance_wallet_outlined, 'Membership Premium', 'R ${detail.premium.toStringAsFixed(2)}'),
          const Divider(height: 24),
          _buildInfoRow(Icons.event_available, 'Start Date', detail.startDate ?? 'N/A'),
          _buildInfoRow(Icons.verified_outlined, 'Effective Date', detail.effectiveDate ?? 'N/A'),
          const Divider(height: 24),
          _buildInfoRow(Icons.event_busy, 'End Date', displayEndDate),
          const Divider(height: 24),
          _buildInfoRow(Icons.payments_outlined, 'Paid Up To', detail.paidUpToPeriod ?? 'N/A'),
        ],
      ),
    );
  }

  Future<void> _reprintPremiumReceipt(Premium premium) async {
    try {
      final receipts = await MembershipService().getPremiumReceipts(
        widget.membershipId,
        premium.id,
      );
      if (!mounted) return;
      if (receipts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No receipt is available for this premium.')),
        );
        return;
      }

      ReceiptResponse? selectedReceipt;
      if (receipts.length == 1) {
        selectedReceipt = receipts.first;
      } else {
        selectedReceipt = await showDialog<ReceiptResponse>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Reprint ${_formatPeriod(premium.periodYYYYMM)} receipt'),
            content: SizedBox(
              width: 480,
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: receipts.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final receipt = receipts[index];
                  return ListTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text(receipt.receiptNo),
                    subtitle: Text(
                      '${receipt.paymentMethod} • R ${receipt.totalAmount.toStringAsFixed(2)}',
                    ),
                    trailing: const Icon(Icons.print_outlined),
                    onTap: () => Navigator.pop(context, receipt),
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('CANCEL'),
              ),
            ],
          ),
        );
      }

      if (selectedReceipt == null) return;
      final job = await PosPrintingService().queueReceiptAndWait(selectedReceipt.id, reprint: true);
      if (job.status == 'FAILED') throw AppException(job.lastError ?? 'The print agent reported a failure.');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(job.status == 'SPOOLED'
            ? 'Receipt ${selectedReceipt.receiptNo} sent to the printer.'
            : 'Receipt reprint is still ${job.status.toLowerCase()}. Check Print Jobs.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage('Unable to reprint receipt: $error')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _requestPremiumPaymentCancellation(Premium premium) async {
    try {
      final receipts = await MembershipService().getPremiumReceipts(
        widget.membershipId,
        premium.id,
      );
      if (!mounted) return;
      if (receipts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No posted receipt is available for this premium payment.')),
        );
        return;
      }

      ReceiptResponse? selectedReceipt;
      if (receipts.length == 1) {
        selectedReceipt = receipts.first;
      } else {
        selectedReceipt = await showDialog<ReceiptResponse>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Select receipt to cancel'),
            content: SizedBox(
              width: 480,
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: receipts.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final receipt = receipts[index];
                  return ListTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text(receipt.receiptNo),
                    subtitle: Text('${receipt.paymentMethod} • R ${receipt.totalAmount.toStringAsFixed(2)}'),
                    onTap: () => Navigator.pop(context, receipt),
                  );
                },
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
            ],
          ),
        );
      }
      if (selectedReceipt == null) return;
      if (selectedReceipt.paymentBatchId.trim().isEmpty) {
        throw StateError('This receipt does not have a payment batch reference.');
      }

      final reasonController = TextEditingController();
      final reason = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Request receipt cancellation'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _allowDeleteWithoutCashupValidation
                    ? 'The receipt will be cancelled only after approval and will remain visible in its cash-up. Cash-up OPEN-status validation is disabled by configuration.'
                    : 'The receipt will be cancelled only after approval and will remain visible in its cash-up. This is allowed only while its linked cash-up remains OPEN.',
              ),
              const SizedBox(height: 16),
              TextField(
                controller: reasonController,
                autofocus: true,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reason for cancellation *',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
            FilledButton(
              onPressed: () {
                final value = reasonController.text.trim();
                if (value.isNotEmpty) Navigator.pop(context, value);
              },
              child: const Text('SUBMIT FOR APPROVAL'),
            ),
          ],
        ),
      );
      reasonController.dispose();
      if (reason == null || reason.isEmpty) return;

      final prefs = await SharedPreferences.getInstance();
      final requesterId = prefs.getString('userId') ?? '';
      await ReceiptCancellationService().requestCancellation(
        paymentBatchId: selectedReceipt.paymentBatchId,
        requesterId: requesterId,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Receipt cancellation submitted for approval.')),
      );
      await _fetchData();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage('Unable to request receipt cancellation: $error')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _requestMembershipStatusChange(String action, String label) async {
    final reasonController = TextEditingController();
    try {
      final reason = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('$label membership'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('$label will take effect only after the approval request is approved.'),
              const SizedBox(height: 16),
              TextField(
                controller: reasonController,
                autofocus: true,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Reason *',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
            FilledButton(
              onPressed: () {
                final value = reasonController.text.trim();
                if (value.isNotEmpty) Navigator.pop(context, value);
              },
              child: const Text('SUBMIT FOR APPROVAL'),
            ),
          ],
        ),
      );
      if (reason == null || reason.trim().isEmpty) return;
      final prefs = await SharedPreferences.getInstance();
      final requestedBy = (prefs.getString('userId') ?? '').trim();
      if (requestedBy.isEmpty) throw StateError('Unable to identify the logged-in user. Please log in again.');
      await MembershipService().requestMembershipStatusChange(
        membershipId: widget.membershipId,
        action: action,
        requestedBy: requestedBy,
        reason: reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$label membership request submitted for approval.')),
      );
      await _fetchData();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage('Unable to submit membership status change: $error')),
          backgroundColor: Colors.red,
        ),
      );
    } finally {
      reasonController.dispose();
    }
  }

  Future<void> _requestPremiumPaymentEdit(Premium premium) async {
    try {
      final receipts = (await MembershipService().getPremiumReceipts(widget.membershipId, premium.id))
          .where((receipt) => receipt.status.trim().toUpperCase() == 'POSTED')
          .toList();
      if (!mounted) return;
      if (receipts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No posted receipt is available for this premium payment.')),
        );
        return;
      }

      ReceiptResponse? selectedReceipt;
      if (receipts.length == 1) {
        selectedReceipt = receipts.first;
      } else {
        selectedReceipt = await showDialog<ReceiptResponse>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Select payment to edit'),
            content: SizedBox(
              width: 500,
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: receipts.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final receipt = receipts[index];
                  return ListTile(
                    leading: const Icon(Icons.edit_note_outlined),
                    title: Text(receipt.receiptNo),
                    subtitle: Text('${receipt.paymentMethod} • R ${receipt.totalAmount.toStringAsFixed(2)}'),
                    onTap: () => Navigator.pop(context, receipt),
                  );
                },
              ),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL'))],
          ),
        );
      }
      if (selectedReceipt == null) return;
      if (selectedReceipt.paymentBatchId.trim().isEmpty) {
        throw StateError('This receipt does not have a payment batch reference.');
      }

      final premiumAllocations = selectedReceipt.allocations.where((a) =>
          a.status.trim().toUpperCase() == 'POSTED' &&
          a.allocationType.trim().toUpperCase() == 'MEMBERSHIP_PREMIUM').toList();
      final currentPeriod = premiumAllocations.length == 1 && premiumAllocations.first.periodYYYYMM.trim().length == 6
          ? premiumAllocations.first.periodYYYYMM.trim()
          : premium.periodYYYYMM.trim();
      final now = DateTime.now();
      final currentYear = int.tryParse(currentPeriod.length >= 4 ? currentPeriod.substring(0, 4) : '') ?? now.year;
      final currentMonth = int.tryParse(currentPeriod.length == 6 ? currentPeriod.substring(4, 6) : '') ?? now.month;
      final years = <int>{currentYear, for (var y = now.year - 10; y <= now.year + 2; y++) y}.toList()..sort();
      var selectedYear = currentYear;
      var selectedMonth = currentMonth.clamp(1, 12).toInt();
      final amountController = TextEditingController(text: selectedReceipt.totalAmount.toStringAsFixed(2));
      final reasonController = TextEditingController();

      final edit = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('Edit premium payment'),
            content: SizedBox(
              width: 520,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Receipt ${selectedReceipt!.receiptNo}. Changes take effect only after approval.'),
                    const SizedBox(height: 16),
                    TextField(
                      controller: amountController,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Payment amount *', prefixText: 'R ', border: OutlineInputBorder()),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            value: selectedYear,
                            decoration: const InputDecoration(labelText: 'Payment year *', border: OutlineInputBorder()),
                            items: years.map((year) => DropdownMenuItem(value: year, child: Text('$year'))).toList(),
                            onChanged: (value) => setDialogState(() => selectedYear = value ?? selectedYear),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: DropdownButtonFormField<int>(
                            value: selectedMonth,
                            decoration: const InputDecoration(labelText: 'Payment month *', border: OutlineInputBorder()),
                            items: List.generate(12, (i) => i + 1).map((month) => DropdownMenuItem(
                              value: month,
                              child: Text(DateFormat('MMMM').format(DateTime(2000, month))),
                            )).toList(),
                            onChanged: (value) => setDialogState(() => selectedMonth = value ?? selectedMonth),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: reasonController,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Reason for correction *', border: OutlineInputBorder()),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
              FilledButton(
                onPressed: () {
                  final amount = double.tryParse(amountController.text.trim().replaceAll(',', '.'));
                  final reason = reasonController.text.trim();
                  if (amount == null || amount <= 0 || reason.isEmpty) return;
                  Navigator.pop(context, {
                    'amountCents': (amount * 100).round(),
                    'periodYYYYMM': '${selectedYear.toString().padLeft(4, '0')}${selectedMonth.toString().padLeft(2, '0')}',
                    'reason': reason,
                  });
                },
                child: const Text('SUBMIT FOR APPROVAL'),
              ),
            ],
          ),
        ),
      );
      amountController.dispose();
      reasonController.dispose();
      if (edit == null) return;

      final prefs = await SharedPreferences.getInstance();
      final requestedBy = (prefs.getString('userId') ?? '').trim();
      if (requestedBy.isEmpty) throw StateError('Unable to identify the logged-in user. Please log in again.');
      await MembershipService().requestPremiumPaymentEdit(
        paymentBatchId: selectedReceipt.paymentBatchId,
        receiptId: selectedReceipt.id,
        amountCents: edit['amountCents'] as int,
        periodYYYYMM: edit['periodYYYYMM'] as String,
        requestedBy: requestedBy,
        reason: edit['reason'] as String,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Premium payment edit submitted for approval.')),
      );
      await _fetchData();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage('Unable to edit premium payment: $error')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _requestGeneratedPremiumEdit(Premium premium) async {
    final amountController = TextEditingController(text: premium.amount.toStringAsFixed(2));
    final reasonController = TextEditingController();
    final edit = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('Edit generated premium ${_formatPeriod(premium.periodYYYYMM)}'),
          content: SizedBox(
            width: 500,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Current amount: R ${premium.amount.toStringAsFixed(2)}'),
                if (premium.paidAmount > 0)
                  Text('Already paid: R ${premium.paidAmount.toStringAsFixed(2)}'),
                const SizedBox(height: 16),
                TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Correct premium amount *',
                    prefixText: 'R ',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: reasonController,
                  maxLines: 3,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: const InputDecoration(
                    labelText: 'Reason for correction *',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Only this generated premium period will change after final approval.'),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('CANCEL')),
            FilledButton(
              onPressed: () {
                final value = double.tryParse(amountController.text.trim().replaceAll(',', '.'));
                final cents = value == null ? 0 : (value * 100).round();
                if (cents <= 0 || cents == premium.amountCents ||
                    cents < premium.paidAmountCents || reasonController.text.trim().isEmpty) return;
                Navigator.pop(context, {
                  'amountCents': cents,
                  'reason': reasonController.text.trim(),
                });
              },
              child: const Text('SUBMIT FOR APPROVAL'),
            ),
          ],
        ),
      ),
    );
    amountController.dispose();
    reasonController.dispose();
    if (edit == null || !mounted) return;
    try {
      await MembershipService().requestGeneratedPremiumEdit(
        membershipId: widget.membershipId,
        premiumId: premium.id,
        amountCents: edit['amountCents'] as int,
        reason: edit['reason'] as String,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Premium ${_formatPeriod(premium.periodYYYYMM)} edit submitted for approval.')),
      );
      await _fetchData();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(friendlyErrorMessage('Unable to edit generated premium: $error')),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Future<void> _transferPremiumPayment(Premium premium) async {
    try {
      final receipts = await MembershipService().getPremiumReceipts(
        widget.membershipId,
        premium.id,
      );
      if (!mounted) return;
      final transferableReceipts = receipts
          .where((receipt) => receipt.status.toUpperCase() == 'POSTED')
          .toList();
      if (transferableReceipts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No posted premium payment is available to transfer.'),
          ),
        );
        return;
      }

      ReceiptResponse? selectedReceipt;
      if (transferableReceipts.length == 1) {
        selectedReceipt = transferableReceipts.first;
      } else {
        selectedReceipt = await showDialog<ReceiptResponse>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Select payment to transfer'),
            content: SizedBox(
              width: 500,
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: transferableReceipts.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final receipt = transferableReceipts[index];
                  final manualNo = receipt.manualReceiptNo.trim();
                  final legacyManualNo = receipt.externalReceiptNo.trim();
                  final displayManualNo = manualNo.isNotEmpty
                      ? manualNo
                      : legacyManualNo;
                  return ListTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text(receipt.receiptNo),
                    subtitle: Text(
                      '${displayManualNo.isEmpty ? 'MawaPay / system receipt' : 'Manual receipt $displayManualNo'} • R ${receipt.totalAmount.toStringAsFixed(2)}',
                    ),
                    onTap: () => Navigator.pop(context, receipt),
                  );
                },
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('CANCEL'),
              ),
            ],
          ),
        );
      }
      if (selectedReceipt == null) return;
      final receiptToTransfer = selectedReceipt;
      if (receiptToTransfer.paymentBatchId.trim().isEmpty) {
        throw StateError('This receipt does not have a payment batch reference.');
      }

      final transfer = await showDialog<PremiumPaymentTransferInput>(
        context: context,
        builder: (context) => TransferPremiumPaymentDialog(
          currentMembershipId: widget.membershipId,
          sourcePeriodYYYYMM: premium.periodYYYYMM,
          amountCents: receiptToTransfer.totalAmountCents,
        ),
      );
      if (transfer == null) return;

      final prefs = await SharedPreferences.getInstance();
      final requesterId = (prefs.getString('userId') ?? '').trim();
      if (requesterId.isEmpty) {
        throw StateError('The current user could not be identified.');
      }

      await MembershipService().transferManualPremiumPayment(
        paymentBatchId: receiptToTransfer.paymentBatchId,
        targetMembershipId: transfer.targetMembershipId,
        targetPeriodYYYYMM: transfer.targetPeriodYYYYMM,
        requestedBy: requesterId,
        reason: transfer.reason,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Premium payment transferred successfully.')),
      );
      await _fetchData();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            friendlyErrorMessage('Unable to transfer premium payment: $error'),
          ),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  Widget _buildPremiumSection(ColorScheme colorScheme) {
    if (_premiums.isEmpty) {
      return _buildEmptyStateCard(
        Icons.payments_outlined,
        'No membership premiums found',
      );
    }

    final Map<String, List<Premium>> groupedPremiums = {};
    for (final premium in _premiums) {
      final year = premium.periodYYYYMM.length >= 4
          ? premium.periodYYYYMM.substring(0, 4)
          : 'Other';
      groupedPremiums.putIfAbsent(year, () => []).add(premium);
    }

    final sortedYears = groupedPremiums.keys.toList()
      ..sort((a, b) => b.compareTo(a));

    return Column(
      children: sortedYears.map((year) {
        final yearPremiums = List<Premium>.from(groupedPremiums[year]!)
          ..sort((a, b) => b.periodYYYYMM.compareTo(a.periodYYYYMM));
        final paidPeriods = yearPremiums
            .where((premium) => premium.status.toUpperCase() == 'PAID')
            .length;
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.grey.shade200),
          ),
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              initiallyExpanded: year == sortedYears.first,
              leading: CircleAvatar(
                radius: 17,
                backgroundColor: colorScheme.primaryContainer.withOpacity(0.6),
                child: Text(
                  year.length >= 4 ? year.substring(2) : '?',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: colorScheme.primary,
                  ),
                ),
              ),
              title: Text(
                '$year Premiums',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                ),
              ),
              subtitle: Text(
                '$paidPeriods paid • ${yearPremiums.length} periods',
                style: const TextStyle(fontSize: 12),
              ),
              children: [
                const Divider(height: 1),
                ...yearPremiums.map(
                  (premium) => _buildPremiumHistoryRow(
                    premium,
                    colorScheme,
                  ),
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPremiumHistoryRow(Premium premium, ColorScheme colorScheme) {
    final statusColor = _getPremiumStatusColor(premium.status);
    final facts = <MapEntry<String, String>>[
      if (premium.paymentDate?.trim().isNotEmpty == true)
        MapEntry('Payment date', _formatPremiumPaymentDate(premium.paymentDate)),
      if (premium.cashier?.trim().isNotEmpty == true)
        MapEntry('Cashier / collector', _displayPremiumValue(premium.cashier)),
      if (premium.receiptNo?.trim().isNotEmpty == true)
        MapEntry('Receipt', _displayPremiumValue(premium.receiptNo)),
      if (premium.paymentMethod?.trim().isNotEmpty == true)
        MapEntry('Method', _displayPremiumValue(premium.paymentMethod)),
      if (premium.paymentLocation?.trim().isNotEmpty == true)
        MapEntry('Location', _displayPremiumValue(premium.paymentLocation)),
      if (premium.deviceId?.trim().isNotEmpty == true)
        MapEntry('Terminal / device', _displayPremiumValue(premium.deviceId)),
      if (premium.paymentCount > 1)
        MapEntry('Payments', '${premium.paymentCount} receipts'),
    ];
    final canEditPremium = !_isMergedMembership && !_isLapsedMembership &&
        _paymentPermissions['edit'] == true &&
        !const {'REVERSED', 'CANCELLED'}.contains(premium.status.toUpperCase());
    final hasReceipt = premium.paymentCount > 0 ||
        premium.receiptId?.trim().isNotEmpty == true;
    final canManageReceipt = !_isMergedMembership && !_isLapsedMembership && hasReceipt;
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colorScheme.outlineVariant.withOpacity(0.75)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(builder: (context, constraints) {
          final compact = constraints.maxWidth < 540;
          final columns = constraints.maxWidth >= 980 ? 4 :
              constraints.maxWidth >= 660 ? 3 : constraints.maxWidth >= 390 ? 2 : 1;
          const gap = 12.0;
          final factWidth = (constraints.maxWidth - gap * (columns - 1)) / columns;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (compact) ...[
                _premiumPeriodSummary(premium, colorScheme),
                const SizedBox(height: 8),
                Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _premiumStatusChip(premium.status, statusColor),
                    Text('R ${premium.amount.toStringAsFixed(2)}',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: colorScheme.primary)),
                  ]),
              ] else Row(children: [
                Expanded(child: _premiumPeriodSummary(premium, colorScheme)),
                _premiumStatusChip(premium.status, statusColor),
                const SizedBox(width: 14),
                Text('R ${premium.amount.toStringAsFixed(2)}',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: colorScheme.primary)),
              ]),
              const SizedBox(height: 12),
              Wrap(spacing: 10, runSpacing: 8, children: [
                _premiumAmountSummary('Paid', premium.paidAmount, Colors.green, colorScheme),
                _premiumAmountSummary('Balance', premium.balance,
                  premium.balance > 0 ? Colors.orange : Colors.green, colorScheme),
              ]),
              if (facts.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: gap,
                  runSpacing: 12,
                  children: facts.map((fact) => _premiumFact(
                    fact.key, fact.value, width: factWidth,
                  )).toList(),
                ),
              ],
              if (canEditPremium || canManageReceipt) ...[
                const SizedBox(height: 14),
                Divider(height: 1, color: colorScheme.outlineVariant),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (canEditPremium)
                      OutlinedButton.icon(
                        onPressed: () => _requestGeneratedPremiumEdit(premium),
                        icon: const Icon(Icons.price_change_outlined, size: 17),
                        label: const Text('EDIT PREMIUM'),
                      ),
                    if (canManageReceipt) ...[
                      OutlinedButton.icon(
                        onPressed: () => _reprintPremiumReceipt(premium),
                        icon: const Icon(Icons.print_outlined, size: 17),
                        label: const Text('REPRINT RECEIPT'),
                      ),
                      if (_paymentPermissions['edit'] == true)
                        OutlinedButton.icon(
                          onPressed: () => _requestPremiumPaymentEdit(premium),
                          icon: const Icon(Icons.edit_note_outlined, size: 17),
                          label: const Text('EDIT PAYMENT'),
                        ),
                      if (_allowPremiumPaymentTransfer && _paymentPermissions['transfer'] == true)
                        OutlinedButton.icon(
                          onPressed: () => _transferPremiumPayment(premium),
                          icon: const Icon(Icons.swap_horiz, size: 17),
                          label: const Text('TRANSFER PAYMENT'),
                        ),
                      if (_paymentPermissions['cancel'] == true)
                        OutlinedButton.icon(
                          onPressed: () => _requestPremiumPaymentCancellation(premium),
                          icon: const Icon(Icons.cancel_outlined, size: 17),
                          label: const Text('CANCEL RECEIPT'),
                          style: OutlinedButton.styleFrom(foregroundColor: colorScheme.error),
                        ),
                    ],
                  ],
                ),
              ],
            ],
          );
        }),
      ),
    );
  }

  Widget _premiumAmountSummary(String label, double amount, Color accent, ColorScheme colors) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: accent.withOpacity(0.065),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: TextStyle(fontSize: 10, color: colors.onSurfaceVariant)),
        const SizedBox(height: 2),
        Text('R ${amount.toStringAsFixed(2)}',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: colors.onSurface)),
      ]),
    );
  }

  Widget _premiumPeriodSummary(
    Premium premium,
    ColorScheme colorScheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _formatPeriod(premium.periodYYYYMM),
          style: const TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Due ${AppDateUtils.displayDate(premium.dueDate)}',
          style: TextStyle(
            fontSize: 11,
            color: colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _premiumStatusChip(
    String status,
    Color statusColor,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: statusColor.withOpacity(0.1),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        status.replaceAll('_', ' '),
        style: TextStyle(
          color: statusColor,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }

  Widget _premiumFact(
    String label,
    String value, {
    double width = 170,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  String _displayPremiumValue(String? value) {
    final display = value?.trim() ?? '';
    return display.isEmpty ? 'N/A' : display;
  }

  String _formatPremiumPaymentDate(String? value) {
    if (value == null || value.trim().isEmpty) return 'N/A';
    final parsed = DateTime.tryParse(value.replaceFirst(' ', 'T'));
    if (parsed == null) return value;
    return AppDateUtils.displayDateTimePattern(parsed, 'dd MMM yyyy • HH:mm');
  }

  Color _getPremiumStatusColor(String status) {
    switch (status.toUpperCase()) {
      case 'PAID': return Colors.green;
      case 'PARTIALLY_PAID': return Colors.orange;
      case 'UNPAID': return Colors.red;
      case 'CANCELLED': return Colors.grey;
      case 'REVERSED': return Colors.purple;
      default: return Colors.blue;
    }
  }

  String _formatDependentDate(String? value) {
    if (value == null || value.trim().isEmpty) return 'N/A';
    final parsed = DateTime.tryParse(value.replaceFirst(' ', 'T'));
    return parsed == null ? value : DateFormat('dd MMM yyyy').format(parsed);
  }

  Widget _buildDependentsSection(ColorScheme colorScheme) {
    final query = _dependentSearch.trim().toLowerCase();
    final visibleDependents = _dependents.where((dependent) {
      final partner = _dependentPartners[dependent.dependentPartnerId];
      final partnerIdentity = partner?.identityNumber.trim() ?? '';
      final identity = partnerIdentity.isNotEmpty ? partnerIdentity : (dependent.identity?.number ?? '');
      final identityType = partnerIdentity.isNotEmpty
          ? (partner?.idType ?? 'ID')
          : (dependent.identity?.type.description ?? 'ID');
      return query.isEmpty || [partner?.fullName ?? dependent.fullName, identityType, identity, dependent.number,
        dependent.dependentType, dependent.membershipStatus].join(' ').toLowerCase().contains(query);
    }).toList();
    return Column(
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            _remainingDependentCapacity < 0
                ? 'Dependent capacity: unlimited'
                : 'Dependents that can still be added: $_remainingDependentCapacity of ${_plan?.maxDependents ?? 0}',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: _remainingDependentCapacity == 0 ? colorScheme.error : colorScheme.primary,
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(onChanged: (value) => setState(() => _dependentSearch = value),
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search dependents by name, ID number, partner number or relationship', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        if (visibleDependents.isEmpty)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(_dependents.isEmpty
                ? 'No dependents linked to this policy.'
                : 'No dependents match your search.'),
          ),
        ...visibleDependents.map((dependent) {
        final partner = _dependentPartners[dependent.dependentPartnerId];
        String displayName = partner?.fullName ?? dependent.fullName;
        final partnerIdentity = partner?.identityNumber.trim() ?? '';
        String displayId = partnerIdentity.isNotEmpty ? partnerIdentity : (dependent.identity?.number.trim().isNotEmpty == true ? dependent.identity!.number : 'N/A');
        String displayIdType = partnerIdentity.isNotEmpty ? (partner?.idType ?? 'ID') : (dependent.identity?.type.description ?? 'ID');
        final hasSaId = displayIdType.trim().toUpperCase() == 'SA-ID' && displayId != 'N/A';
        final deceasedOnCurrentMembership = dependent.membershipStatus == 'DECEASED';
        final isDeceased = deceasedOnCurrentMembership;
        final awaitingDependentEligibility = dependent.membershipStatus == 'ACTIVE' &&
            (DateTime.tryParse(dependent.effectiveFrom ?? '')?.isAfter(DateTime.now()) ?? false);
        final canProcessClaim = canProcessMembershipClaim(
          currentMembershipId: widget.membershipId,
          deceasedPartnerId: dependent.dependentPartnerId,
          claims: _claims,
          deceasedOnCurrentMembership: deceasedOnCurrentMembership,
        );

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.grey.shade200)),
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              leading: CircleAvatar(
                backgroundColor: isDeceased ? Colors.purple.withOpacity(0.1) : colorScheme.secondaryContainer,
                child: Text(displayName.isNotEmpty ? displayName[0].toUpperCase() : '?', 
                  style: TextStyle(color: isDeceased ? Colors.purple : colorScheme.onSecondaryContainer, fontSize: 14, fontWeight: FontWeight.bold)),
              ),
              title: Text("$displayName (${displayId == 'N/A' || displayId.trim().isEmpty ? 'No SA-ID' : '$displayIdType: $displayId'})", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, decoration: isDeceased ? TextDecoration.lineThrough : null)),
              subtitle: Text(DependentType.fromString(dependent.dependentType).label, style: const TextStyle(fontSize: 12)),
              trailing: _buildStatusChip(isDeceased ? 'DECEASED' : dependent.membershipStatus, isCompact: true),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                  child: Column(
                    children: [
                      const Divider(),
                      const SizedBox(height: 12),
                      _buildProfileRow(Icons.badge_outlined, 'Identity', '$displayIdType: $displayId'),
                      _buildProfileRow(Icons.cake_outlined, 'Birth Date', AppDateUtils.displayDate(partner?.birthDate ?? dependent.birthDate)),
                      _buildProfileRow(Icons.person_add_alt_1_outlined, 'Date Added', _formatDependentDate(dependent.createdAt)),
                      _buildProfileRow(Icons.event_available_outlined, 'Effective Date', _formatDependentDate(dependent.effectiveFrom)),
                      _buildProfileRow(Icons.account_balance_outlined, 'Tombstone Eligible',
                        dependent.tombstoneEligible ? 'Yes — approved' : 'No — approval required'),
                      if (isDeceased)
                        _buildProfileRow(Icons.event_busy_outlined, 'Deceased Date', dependent.deceasedDate ?? 'Recorded from claim'),
                      if (dependent.statusReason != null && dependent.statusReason!.isNotEmpty)
                        _buildProfileRow(Icons.info_outline, 'Status Reason', dependent.statusReason!),
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (!isDeceased && !_isLapsedMembership) ...[
                            if (!hasSaId)
                              TextButton.icon(onPressed: () => _resolveSaId(dependent: dependent), icon: const Icon(Icons.badge_outlined, size: 16), label: const Text('ADD / RESOLVE SA-ID')),
                            TextButton.icon(
                              onPressed: () => _replaceDependent(dependent),
                              icon: const Icon(Icons.find_replace_outlined, size: 16),
                              label: const Text('REPLACE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                            ),
                            TextButton.icon(
                              onPressed: () => _removeDependent(dependent),
                              icon: const Icon(Icons.person_remove_outlined, size: 16),
                              style: TextButton.styleFrom(foregroundColor: Colors.red),
                              label: const Text('REMOVE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                            ),
                          ],
                          if (!isDeceased && !_isLapsedMembership && !_isMergedMembership)
                            TextButton.icon(
                              onPressed: () => _requestHistoricDependentDeceased(dependent),
                              icon: const Icon(Icons.event_busy_outlined, size: 16),
                              label: const Text('MARK DECEASED', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                            ),
                          if (!dependent.tombstoneEligible &&
                              (dependent.membershipStatus == 'ACTIVE' || isDeceased) &&
                              !_isLapsedMembership && !_isMergedMembership)
                            TextButton.icon(
                              onPressed: () => _requestDependentTombstoneEligibility(dependent),
                              icon: const Icon(Icons.account_balance_outlined, size: 16),
                              label: const Text('MAKE TOMBSTONE ELIGIBLE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                            ),
                          if (awaitingDependentEligibility && !_isLapsedMembership && !_isMergedMembership)
                            TextButton.icon(
                              onPressed: () => _requestDependentClaimEligibility(dependent),
                              icon: const Icon(Icons.verified_user_outlined, size: 16),
                              label: const Text('MAKE CLAIM ELIGIBLE', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                            ),
                          if (canProcessClaim && !_isLapsedMembership)
                            TextButton(
                              onPressed: () async {
                                final result = await Navigator.of(context).push(
                                  MaterialPageRoute(builder: (context) => MembershipClaimCreateScreen(membership: _detail!, member: _member!, dependent: dependent, deceasedPartner: partner)),
                                );
                                if (result == true) _fetchData();
                              },
                              child: const Text('PROCESS CLAIM', style: TextStyle(color: Color(0xFFF20D1A), fontWeight: FontWeight.bold, fontSize: 11)),
                            ),
                          FilledButton.tonal(
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute(builder: (context) => PartnerDetailScreen(partnerId: dependent.dependentPartnerId, title: 'Dependent Details', isMemberContext: true)),
                            ),
                            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16), visualDensity: VisualDensity.compact),
                            child: const Text('FULL PROFILE', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ],
                  ),
                )
              ],
            ),
          ),
        );
        }),
      ],
    );
  }

  Widget _buildClaimsSection(ColorScheme colorScheme) {
    if (_claims.isEmpty) {
      return _buildEmptyStateCard(Icons.assignment_outlined, 'No claims recorded for this membership');
    }

    return Column(
      children: _claims.map((claim) {
        Color statusColor;
        switch (claim.status.toUpperCase()) {
          case 'APPROVED': statusColor = Colors.green; break;
          case 'REJECTED': statusColor = Colors.red; break;
          case 'SUBMITTED': statusColor = Colors.orange; break;
          default: statusColor = Colors.blue;
        }

        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: Colors.grey.shade200)),
          child: ListTile(
            onTap: _isLapsedMembership ? null : () async {
              final result = await Navigator.of(context).push(MaterialPageRoute(builder: (context) => MembershipClaimDetailScreen(claimId: claim.id)));
              if (result == true) _fetchData();
            },
            leading: CircleAvatar(backgroundColor: statusColor.withOpacity(0.1), child: Icon(Icons.description_outlined, color: statusColor, size: 20)),
            title: Text('Claim #${claim.claimNo}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
            subtitle: Text('${claim.claimType} • ${AppDateUtils.displayDate(claim.claimDate)}', style: const TextStyle(fontSize: 12)),
            trailing: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('R ${claim.claimAmount.toStringAsFixed(2)}', style: const TextStyle(fontWeight: FontWeight.w900, color: Colors.green)),
                Text(claim.status, style: TextStyle(color: statusColor, fontSize: 10, fontWeight: FontWeight.bold)),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildAttachmentSection(String membershipId) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.grey.shade200)),
      child: AttachmentSection(objectId: membershipId, readOnly: _isLapsedMembership),
    );
  }

  Widget _buildInfoRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 18, color: Colors.grey[400]),
        const SizedBox(width: 12),
        Text(label, style: TextStyle(fontSize: 13, color: Colors.grey[500], fontWeight: FontWeight.w500)),
        const Spacer(),
        Text(value, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.black87)),
      ],
    );
  }

  Widget _buildEmptyStateCard(IconData icon, String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(32),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), border: Border.all(color: Colors.grey.shade100)),
      child: Column(
        children: [
          Icon(icon, size: 40, color: Colors.grey[200]),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center, style: TextStyle(color: Colors.grey[400], fontSize: 13, fontWeight: FontWeight.w500)),
        ],
      ),
    );
  }

  Widget _buildStatusChip(String status, {bool isCompact = false}) {
    Color color;
    switch (status.toUpperCase()) {
      case 'ACTIVE': color = Colors.green; break;
      case 'INACTIVE': color = Colors.red; break;
      case 'DECEASED': color = Colors.purple; break;
      default: color = Colors.blue;
    }

    return Container(
      padding: EdgeInsets.symmetric(horizontal: isCompact ? 8 : 12, vertical: 4),
      decoration: BoxDecoration(color: color.withOpacity(0.1), borderRadius: BorderRadius.circular(20), border: Border.all(color: color.withOpacity(0.2))),
      child: Text(status.replaceAll('-', ' '), style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 0.5)),
    );
  }

  String _formatPeriod(String period) {
    if (period.length != 6) return period;
    final months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final year = period.substring(0, 4);
    final month = int.tryParse(period.substring(4, 6)) ?? 0;
    return (month >= 1 && month <= 12) ? '${months[month - 1]} $year' : period;
  }
}
