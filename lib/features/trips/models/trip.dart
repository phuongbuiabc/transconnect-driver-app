import '../../../core/network/json.dart';

const crewRoleLabels = {
  'Primary': 'Tài xế chính',
  'Secondary': 'Tài xế phụ',
  'Attendant': 'Phụ xe',
};

const tripStatusLabels = {
  'Scheduled': 'Chờ chạy',
  'Departed': 'Đang chạy',
  'Completed': 'Hoàn thành',
  'Cancelled': 'Đã hủy',
};

const orderStatusLabels = {
  'Issued': 'Chờ bạn nhận lệnh',
  'Acknowledged': 'Đã nhận, chờ bến xác nhận xuất bến',
  'DepartureConfirmed': 'Bến đã xác nhận xuất bến',
  'ArrivalConfirmed': 'Bến đã xác nhận đến bến',
  'Revoked': 'Đã thu hồi',
};

/// Backend trả giờ UTC; chuỗi thiếu hậu tố múi giờ vẫn được hiểu là UTC.
DateTime parseUtc(String value) {
  final zoned = RegExp(r'([zZ]|[+-]\d\d:?\d\d)$').hasMatch(value);
  return DateTime.parse(zoned ? value : '${value}Z').toUtc();
}

String _two(int v) => v.toString().padLeft(2, '0');

/// Giờ Việt Nam (UTC+7) không phụ thuộc múi giờ thiết bị.
DateTime toVietnam(DateTime utc) => utc.toUtc().add(const Duration(hours: 7));
String vietnamTime(DateTime utc) {
  final v = toVietnam(utc);
  return '${_two(v.hour)}:${_two(v.minute)}';
}

String vietnamDateTime(DateTime utc) {
  final v = toVietnam(utc);
  return '${_two(v.day)}/${_two(v.month)} ${_two(v.hour)}:${_two(v.minute)}';
}

class TripStop {
  final int sequence;
  final String name, address;
  final bool pickup, dropoff;
  final DateTime plannedAt;
  final double? latitude, longitude;
  TripStop.fromJson(Object? value)
    : sequence = decodeObject(value)['sequence'] as int,
      name = requiredString(decodeObject(value), 'name'),
      address = decodeObject(value)['addressDetail'] as String? ?? '',
      pickup = decodeObject(value)['allowPickup'] == true,
      dropoff = decodeObject(value)['allowDropoff'] == true,
      plannedAt = parseUtc(requiredString(decodeObject(value), 'plannedAt')),
      latitude = (decodeObject(value)['latitude'] as num?)?.toDouble(),
      longitude = (decodeObject(value)['longitude'] as num?)?.toDouble();
}

class CrewMember {
  final String driverId, name, role;
  CrewMember.fromJson(Object? value)
    : driverId = requiredString(decodeObject(value), 'driverId'),
      name = decodeObject(value)['name'] as String? ?? '',
      role = requiredString(decodeObject(value), 'role');
}

class Trip {
  final String id, routeCode, routeName, serviceDate, status;
  final String? organizationName, vehiclePlate, delayReason, cancelReason;
  final String? myRole, orderStatus, orderNumber;
  final DateTime departureAt, plannedArrivalAt;
  final DateTime? actualDepartedAt, actualCompletedAt;
  final int delayMinutes, version;
  final List<CrewMember> crew;
  final List<TripStop> stops;
  Trip.fromJson(Object? value) : this._(decodeObject(value));
  Trip._(Json j)
    : id = requiredString(j, 'id'),
      routeCode = requiredString(j, 'routeCode'),
      routeName = j['routeName'] as String? ?? '',
      serviceDate = requiredString(j, 'serviceDate'),
      status = requiredString(j, 'status'),
      organizationName = j['organizationName'] as String?,
      vehiclePlate = j['vehiclePlate'] as String?,
      delayReason = j['delayReason'] as String?,
      cancelReason = j['cancelReason'] as String?,
      myRole = j['myRole'] as String?,
      orderStatus = (j['order'] as Map<String, dynamic>?)?['status'] as String?,
      orderNumber = (j['order'] as Map<String, dynamic>?)?['number'] as String?,
      departureAt = parseUtc(requiredString(j, 'departureAt')),
      plannedArrivalAt = parseUtc(requiredString(j, 'plannedArrivalAt')),
      actualDepartedAt = j['actualDepartedAt'] is String
          ? parseUtc(j['actualDepartedAt'] as String)
          : null,
      actualCompletedAt = j['actualCompletedAt'] is String
          ? parseUtc(j['actualCompletedAt'] as String)
          : null,
      delayMinutes = j['delayMinutes'] as int? ?? 0,
      version = j['version'] as int,
      crew = decodeList(j['crew'] ?? const [], CrewMember.fromJson),
      stops = j['stops'] == null
          ? const []
          : decodeList(j['stops'], TripStop.fromJson);

  bool get isPrimary => myRole == 'Primary';
  bool get isOpen => status == 'Scheduled' || status == 'Departed';
  String get roleLabel => crewRoleLabels[myRole] ?? 'Tổ lái';
  String get statusLabel => tripStatusLabels[status] ?? status;

  /// Điều kiện xuất bến giống Backend: có xe, đã nhận lệnh, sớm nhất 60 phút trước giờ chạy.
  List<String> departBlockers(DateTime nowUtc) {
    if (status != 'Scheduled') return const [];
    return [
      if (vehiclePlate == null) 'Nhà xe chưa gán xe.',
      if (orderStatus == null) 'Nhà xe chưa cấp lệnh vận chuyển.',
      if (orderStatus == 'Issued') 'Bạn cần nhận lệnh vận chuyển trước.',
      if (nowUtc.isBefore(departureAt.subtract(const Duration(minutes: 60))))
        'Chỉ xuất bến sớm nhất 60 phút trước giờ chạy.',
    ];
  }
}

class OrderEvent {
  final int sequence;
  final String action, actorKind, hash;
  final DateTime occurredAt;
  OrderEvent.fromJson(Object? value)
    : sequence = decodeObject(value)['sequence'] as int,
      action = requiredString(decodeObject(value), 'action'),
      actorKind = decodeObject(value)['actorKind'] as String? ?? '',
      hash = requiredString(decodeObject(value), 'hash'),
      occurredAt = parseUtc(requiredString(decodeObject(value), 'occurredAt'));
}

class TransportOrder {
  final String id, number, status, notice;
  final bool chainValid;
  final int version;
  final List<OrderEvent> events;
  TransportOrder.fromJson(Object? value) : this._(decodeObject(value));
  TransportOrder._(Json j)
    : id = requiredString(j, 'id'),
      number = requiredString(j, 'number'),
      status = requiredString(j, 'status'),
      notice = j['notice'] as String? ?? '',
      chainValid = j['chainValid'] == true,
      version = j['version'] as int,
      events = decodeList(j['events'] ?? const [], OrderEvent.fromJson);
  String get statusLabel => orderStatusLabels[status] ?? status;
}
