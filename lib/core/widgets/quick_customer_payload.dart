/// Request accepted by POST /v2/partner.
/// The backend expects the South African spelling `ORGANISATION`.
Map<String, dynamic> buildQuickCustomerPayload({
  required String partnerType,
  required String firstNames,
  required String surname,
  required String organisationName,
  required String contactNumber,
  required String email,
}) {
  if (partnerType != 'INDIVIDUAL' && partnerType != 'ORGANISATION') {
    throw ArgumentError.value(partnerType, 'partnerType', 'Unsupported customer type');
  }
  final isOrganisation = partnerType == 'ORGANISATION';
  final contact = contactNumber.trim();
  return <String, dynamic>{
    'partnerType': partnerType,
    'partnerRole': 'CUSTOMER',
    'name1': (isOrganisation ? organisationName : surname).trim().toUpperCase(),
    'name2': isOrganisation ? '' : firstNames.trim().toUpperCase(),
    'name3': '',
    'email': email.trim(),
    'contactNumber': contact.isEmpty ? null : contact,
  };
}
