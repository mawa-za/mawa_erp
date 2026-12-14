class MembershipChange {
  final String id;
  final String membershipId;
  final String sourceMembershipId;
  final String changeType;
  final String status;
  final String oldMemberId;
  final String oldMemberName;
  final String newMemberId;
  final String newMemberName;
  final String oldPlanId;
  final String oldPlanName;
  final String newPlanId;
  final String newPlanName;
  final String oldDependentId;
  final String oldDependentPartnerId;
  final String oldDependentName;
  final String newDependentPartnerId;
  final String newDependentName;
  final String oldDependentType;
  final String newDependentType;
  final int waitingPeriodMonths;
  final String? effectiveDate;
  final String? oldStartDate;
  final String? newStartDate;
  final String? oldMembershipEffectiveDate;
  final String? newMembershipEffectiveDate;
  final String reason;
  final String approvalRequestId;
  final String? requestedAt;
  final String requestedBy;
  final String? approvedAt;
  final String approvedBy;
  final String? appliedAt;
  final String appliedBy;

  const MembershipChange({
    required this.id,
    required this.membershipId,
    required this.sourceMembershipId,
    required this.changeType,
    required this.status,
    required this.oldMemberId,
    required this.oldMemberName,
    required this.newMemberId,
    required this.newMemberName,
    required this.oldPlanId,
    required this.oldPlanName,
    required this.newPlanId,
    required this.newPlanName,
    required this.oldDependentId,
    required this.oldDependentPartnerId,
    required this.oldDependentName,
    required this.newDependentPartnerId,
    required this.newDependentName,
    required this.oldDependentType,
    required this.newDependentType,
    required this.waitingPeriodMonths,
    required this.effectiveDate,
    required this.oldStartDate,
    required this.newStartDate,
    required this.oldMembershipEffectiveDate,
    required this.newMembershipEffectiveDate,
    required this.reason,
    required this.approvalRequestId,
    required this.requestedAt,
    required this.requestedBy,
    required this.approvedAt,
    required this.approvedBy,
    required this.appliedAt,
    required this.appliedBy,
  });

  factory MembershipChange.fromJson(Map<String, dynamic> json) => MembershipChange(
    id: '${json['id'] ?? ''}',
    membershipId: '${json['membershipId'] ?? ''}',
    sourceMembershipId: '${json['sourceMembershipId'] ?? ''}',
    changeType: '${json['changeType'] ?? ''}',
    status: '${json['status'] ?? ''}',
    oldMemberId: '${json['oldMemberId'] ?? ''}',
    oldMemberName: '${json['oldMemberName'] ?? json['oldMemberId'] ?? ''}',
    newMemberId: '${json['newMemberId'] ?? ''}',
    newMemberName: '${json['newMemberName'] ?? json['newMemberId'] ?? ''}',
    oldPlanId: '${json['oldPlanId'] ?? ''}',
    oldPlanName: '${json['oldPlanName'] ?? json['oldPlanId'] ?? ''}',
    newPlanId: '${json['newPlanId'] ?? ''}',
    newPlanName: '${json['newPlanName'] ?? json['newPlanId'] ?? ''}',
    oldDependentId: '${json['oldDependentId'] ?? ''}',
    oldDependentPartnerId: '${json['oldDependentPartnerId'] ?? ''}',
    oldDependentName: '${json['oldDependentName'] ?? json['oldDependentPartnerId'] ?? ''}',
    newDependentPartnerId: '${json['newDependentPartnerId'] ?? ''}',
    newDependentName: '${json['newDependentName'] ?? json['newDependentPartnerId'] ?? ''}',
    oldDependentType: '${json['oldDependentType'] ?? ''}',
    newDependentType: '${json['newDependentType'] ?? ''}',
    waitingPeriodMonths: _asInt(json['waitingPeriodMonths']),
    effectiveDate: _date(json['effectiveDate']),
    oldStartDate: _date(json['oldStartDate']),
    newStartDate: _date(json['newStartDate']),
    oldMembershipEffectiveDate: _date(json['oldMembershipEffectiveDate']),
    newMembershipEffectiveDate: _date(json['newMembershipEffectiveDate']),
    reason: '${json['reason'] ?? ''}',
    approvalRequestId: '${json['approvalRequestId'] ?? ''}',
    requestedAt: _date(json['requestedAt']),
    requestedBy: '${json['requestedBy'] ?? ''}',
    approvedAt: _date(json['approvedAt']),
    approvedBy: '${json['approvedBy'] ?? ''}',
    appliedAt: _date(json['appliedAt']),
    appliedBy: '${json['appliedBy'] ?? ''}',
  );

  bool get isOpen => status == 'PENDING_APPROVAL' || status == 'APPROVED_SCHEDULED';
  bool get isTransfer => changeType == 'TRANSFER';
  bool get isPlanChange => changeType == 'PLAN_CHANGE';
  bool get isDependentChange => const {
    'ADD_DEPENDENT', 'REMOVE_DEPENDENT', 'REPLACE_DEPENDENT',
    'MARK_DEPENDENT_DECEASED', 'OVERRIDE_DEPENDENT_WAITING_PERIOD',
    'MARK_DEPENDENT_TOMBSTONE_ELIGIBLE'
  }.contains(changeType);

  String get displayTitle {
    switch (changeType) {
      case 'TRANSFER': return 'Membership Transfer';
      case 'PLAN_CHANGE': return 'Plan Change';
      case 'ADD_DEPENDENT': return 'Add Dependent';
      case 'REMOVE_DEPENDENT': return 'Remove Dependent';
      case 'REPLACE_DEPENDENT': return 'Replace Dependent';
      case 'MARK_DEPENDENT_DECEASED': return 'Mark Dependent Deceased';
      case 'MARK_DEPENDENT_TOMBSTONE_ELIGIBLE': return 'Mark Dependent Tombstone Eligible';
      case 'OVERRIDE_DEPENDENT_WAITING_PERIOD': return 'Make Dependent Claim Eligible';
      case 'MERGE': return 'Membership Merge';
      case 'DATE_CHANGE': return 'Membership Date Change';
      default: return changeType.replaceAll('_', ' ');
    }
  }

  String get displayChange {
    switch (changeType) {
      case 'TRANSFER': return '$oldMemberName → $newMemberName';
      case 'PLAN_CHANGE': return '$oldPlanName → $newPlanName';
      case 'ADD_DEPENDENT': return '$newDependentName (${newDependentType.replaceAll('_', ' ')})';
      case 'REMOVE_DEPENDENT': return oldDependentName;
      case 'REPLACE_DEPENDENT': return '$oldDependentName → $newDependentName';
      case 'MARK_DEPENDENT_DECEASED': return '$oldDependentName • Date of death: ${effectiveDate ?? '-'}';
      case 'MARK_DEPENDENT_TOMBSTONE_ELIGIBLE': return '$oldDependentName • Tombstone eligibility approval';
      case 'OVERRIDE_DEPENDENT_WAITING_PERIOD': return '$oldDependentName • Eligible from: ${effectiveDate ?? '-'}';
      case 'MERGE': return '$sourceMembershipId → $membershipId';
      case 'DATE_CHANGE': return 'Start ${oldStartDate ?? '-'} → ${newStartDate ?? '-'}; effective ${oldMembershipEffectiveDate ?? '-'} → ${newMembershipEffectiveDate ?? '-'}';
      default: return '';
    }
  }

  static int _asInt(dynamic value) => value is num ? value.toInt() : int.tryParse('$value') ?? 0;
  static String? _date(dynamic value) {
    if (value == null) return null;
    if (value is List && value.length >= 3) {
      final month = '${value[1]}'.padLeft(2, '0');
      final day = '${value[2]}'.padLeft(2, '0');
      return '${value[0]}-$month-$day';
    }
    return '$value';
  }
}

class MembershipChangeAudit {
  final String id;
  final String eventType;
  final String details;
  final String performedBy;
  final String? performedAt;
  final String oldValuesJson;
  final String newValuesJson;

  const MembershipChangeAudit({
    required this.id,
    required this.eventType,
    required this.details,
    required this.performedBy,
    required this.performedAt,
    required this.oldValuesJson,
    required this.newValuesJson,
  });

  factory MembershipChangeAudit.fromJson(Map<String, dynamic> json) => MembershipChangeAudit(
    id: '${json['id'] ?? ''}',
    eventType: '${json['eventType'] ?? ''}',
    details: '${json['details'] ?? ''}',
    performedBy: '${json['performedBy'] ?? ''}',
    performedAt: MembershipChange._date(json['performedAt']),
    oldValuesJson: '${json['oldValuesJson'] ?? ''}',
    newValuesJson: '${json['newValuesJson'] ?? ''}',
  );
}

class MembershipChangeConfiguration {
  final int planChangeWaitingPeriodMonths;
  const MembershipChangeConfiguration(this.planChangeWaitingPeriodMonths);
  factory MembershipChangeConfiguration.fromJson(Map<String, dynamic> json) =>
      MembershipChangeConfiguration(MembershipChange._asInt(json['planChangeWaitingPeriodMonths']));
}
