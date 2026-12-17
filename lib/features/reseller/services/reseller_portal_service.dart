import 'dart:convert';
import '../../../core/api_client.dart';
import '../../../core/errors/app_error.dart';

class ResellerPortalService {
  final ApiClient _api = ApiClient();
  Future<Map<String, dynamic>> recurringBilling(String tenantId) =>
      _map('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing');
  Future<Map<String, dynamic>> saveRecurringBilling(String tenantId, Map<String, dynamic> body) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing', body);
  Future<Map<String, dynamic>> recurringBillingMappingReview(String tenantId) =>
      _map('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/mapping-review');
  Future<Map<String, dynamic>> verifyRecurringBillingMapping(String tenantId, int revisionId, Map<String, dynamic> body) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/proposals/$revisionId/verify-mapping', body);
  Future<Map<String, dynamic>> previewRecurringBillingVat(String tenantId, int revisionId, Map<String, dynamic> body) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/proposals/$revisionId/vat-preview', body);
  Future<Map<String, dynamic>> recurringBillingAgreement(String tenantId) =>
      _map('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement');
  Future<Map<String, dynamic>> approveRecurringBillingAgreement(String tenantId, int revisionId, Map<String, dynamic> body) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/proposals/$revisionId/approve-agreement', body);
  Future<Map<String, dynamic>> recurringLifecycle(String tenantId) =>
      _map('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/lifecycle');
  Future<Map<String, dynamic>> recurringLifecycleAction(String tenantId, String action, Map<String, dynamic> body) {
    if (!const ['propose', 'approve', 'withdraw'].contains(action)) {
      throw ArgumentError('Unsupported lifecycle action');
    }
    final suffix = action == 'propose' ? '' : '/$action';
    return _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/lifecycle$suffix', body);
  }
  Future<Map<String, dynamic>> recurringPriceChanges(String tenantId) =>
      _map('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/price-changes');
  Future<Map<String, dynamic>> proposeRecurringPriceChange(String tenantId, Map<String, dynamic> body) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/price-changes', body);
  Future<Map<String, dynamic>> approveRecurringPriceChange(String tenantId, Map<String, dynamic> body) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/price-changes/approve', body);
  Future<Map<String, dynamic>> setRecurringAutomaticDraft(String tenantId, Map<String, dynamic> body) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/auto-draft', body);
  Future<Map<String, dynamic>> prepareRecurringBillingPeriod(String tenantId) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/prepare-next-period', const {});
  Future<Map<String, dynamic>> createRecurringBillingDraft(String tenantId, int periodIndex) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/periods/$periodIndex/create-draft', const {});
  Future<Map<String, dynamic>> issueRecurringBillingLocal(String tenantId, int periodIndex, Map<String, dynamic> body) =>
      _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/periods/$periodIndex/issue-local', body);
  Future<Map<String, dynamic>> recurringXeroAction(String tenantId, int periodIndex, String action, Map<String, dynamic> body) {
    if (!const ['preview', 'submit', 'status', 'reconcile', 'email-preview', 'email-submit', 'email-status', 'recipient-preview', 'recipient-verify', 'payment-preview', 'payment-capture', 'payment-status', 'payment-release-preview', 'payment-release-submit', 'payment-release-status', 'payment-release-reconcile'].contains(action)) {
      throw ArgumentError('Unsupported recurring Xero action');
    }
    return _postMap('/v2/reseller-portal/clients/${Uri.encodeComponent(tenantId)}/recurring-billing/agreement/periods/$periodIndex/xero-$action', body);
  }
  Future<Map<String, dynamic>> profile() => _map('/v2/reseller-portal/profile');
  Future<List<Map<String, dynamic>>> clients() => _list('/v2/reseller-portal/clients');
  Future<Map<String, dynamic>> createClient(Map<String, dynamic> body) =>
      _postMap('/v2/reseller-portal/clients', body);
  Future<Map<String, dynamic>> retryClientProvisioning(String tenantId) =>
      _postMap('/v2/reseller-portal/clients/$tenantId/provision/retry', const {});
  Future<List<Map<String, dynamic>>> sessions() => _list('/v2/reseller-portal/support-sessions');
  Future<List<Map<String, dynamic>>> tickets() => _list('/v2/reseller-portal/support-tickets');
  Future<Map<String, dynamic>> startSession(Map<String, dynamic> body) async {
    final response = await _api.post('/v2/reseller-portal/support-sessions', body: body);
    if (response.statusCode < 200 || response.statusCode >= 300) throw AppException(response.body);
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }
  Future<Map<String, dynamic>> openSession(String sessionId) async {
    final response = await _api.post('/v2/reseller-portal/support-sessions/$sessionId/open', body: const {});
    if (response.statusCode < 200 || response.statusCode >= 300) throw AppException(response.body);
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }
  Future<Map<String, dynamic>> revokeSession(String sessionId) async {
    final response = await _api.post('/v2/reseller-portal/support-sessions/$sessionId/revoke', body: const {});
    if (response.statusCode < 200 || response.statusCode >= 300) throw AppException(response.body);
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }
  Future<Map<String, dynamic>> ticketDetail(String ticketId) => _postMap('/v2/reseller-portal/support-tickets/$ticketId/detail', const {});
  Future<Map<String, dynamic>> comment(String ticketId, String message) =>
      _postMap('/v2/reseller-portal/support-tickets/$ticketId/comment', {'message': message});
  Future<Map<String, dynamic>> updateStatus(String ticketId, String status) =>
      _postMap('/v2/reseller-portal/support-tickets/$ticketId/status', {'status': status});
  Future<Map<String, dynamic>> assign(String ticketId, String username) =>
      _postMap('/v2/reseller-portal/support-tickets/$ticketId/assign', {'assignedTo': username});
  Future<Map<String, dynamic>> escalate(String ticketId, String reason) =>
      _postMap('/v2/reseller-portal/support-tickets/$ticketId/escalate', {'reason': reason});
  Future<Map<String, dynamic>> _postMap(String path, Map<String, dynamic> body) async {
    final response = await _api.post(path, body: body);
    if (response.statusCode < 200 || response.statusCode >= 300) throw AppException(response.body);
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }
  Future<Map<String, dynamic>> _map(String path) async {
    final response = await _api.get(path);
    if (response.statusCode != 200) throw AppException(response.body);
    return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
  }
  Future<List<Map<String, dynamic>>> _list(String path) async {
    final response = await _api.get(path);
    if (response.statusCode != 200) throw AppException(response.body);
    return (jsonDecode(response.body) as List).map((item) => Map<String, dynamic>.from(item as Map)).toList();
  }
}
