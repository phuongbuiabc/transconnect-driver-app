import 'dart:math';
import '../../../core/network/json.dart';
import '../../trips/models/trip.dart' show parseUtc;

// M4a — danh sách vé và soát vé offline của tổ lái (contract booking-endpoints.md).

const actionBoard = 'Board', actionAlight = 'Alight', actionNoShow = 'NoShow';

const boardingLabels = {
  'NotBoarded': 'Chưa lên',
  'Boarded': 'Đã lên xe',
  'Alighted': 'Đã xuống',
  'NoShow': 'Vắng',
};

const actionLabels = {
  actionBoard: 'Lên xe',
  actionAlight: 'Xuống xe',
  actionNoShow: 'Vắng',
};

const resultLabels = {
  'Applied': 'Đã ghi nhận',
  'Duplicate': 'Đã gửi trước đó',
  'AlreadyDone': 'Vé đã ở trạng thái này',
  'Invalid': 'Vé không hợp lệ cho chuyến này',
  'Void': 'Đặt chỗ đã hủy/hết hạn',
};

class ManifestTicket {
  final String ticketCode, qrPayload, seatLabel, bookingCode, channel;
  final int fromSequence, toSequence;
  final String fromName, toName, contactName, contactPhone;
  final String boardingStatus;
  const ManifestTicket({
    required this.ticketCode,
    required this.qrPayload,
    required this.seatLabel,
    required this.bookingCode,
    required this.channel,
    required this.fromSequence,
    required this.toSequence,
    required this.fromName,
    required this.toName,
    required this.contactName,
    required this.contactPhone,
    required this.boardingStatus,
  });
  factory ManifestTicket.fromJson(Object? value) {
    final j = decodeObject(value);
    return ManifestTicket(
      ticketCode: requiredString(j, 'ticketCode'),
      qrPayload: requiredString(j, 'qrPayload'),
      seatLabel: requiredString(j, 'seatLabel'),
      bookingCode: requiredString(j, 'bookingCode'),
      channel: j['channel'] as String? ?? '',
      fromSequence: j['fromSequence'] as int,
      toSequence: j['toSequence'] as int,
      fromName: j['fromName'] as String? ?? '',
      toName: j['toName'] as String? ?? '',
      contactName: j['contactName'] as String? ?? '',
      contactPhone: j['contactPhone'] as String? ?? '',
      boardingStatus: j['boardingStatus'] as String? ?? 'NotBoarded',
    );
  }
  Json toJson() => {
    'ticketCode': ticketCode,
    'qrPayload': qrPayload,
    'seatLabel': seatLabel,
    'bookingCode': bookingCode,
    'channel': channel,
    'fromSequence': fromSequence,
    'toSequence': toSequence,
    'fromName': fromName,
    'toName': toName,
    'contactName': contactName,
    'contactPhone': contactPhone,
    'boardingStatus': boardingStatus,
  };
  ManifestTicket withStatus(String status) => ManifestTicket(
    ticketCode: ticketCode,
    qrPayload: qrPayload,
    seatLabel: seatLabel,
    bookingCode: bookingCode,
    channel: channel,
    fromSequence: fromSequence,
    toSequence: toSequence,
    fromName: fromName,
    toName: toName,
    contactName: contactName,
    contactPhone: contactPhone,
    boardingStatus: status,
  );
  String get statusLabel => boardingLabels[boardingStatus] ?? boardingStatus;
}

class ManifestStop {
  final int sequence;
  final String name;
  final DateTime plannedAt;
  const ManifestStop(this.sequence, this.name, this.plannedAt);
  factory ManifestStop.fromJson(Object? value) {
    final j = decodeObject(value);
    return ManifestStop(
      j['sequence'] as int,
      requiredString(j, 'name'),
      parseUtc(requiredString(j, 'plannedAt')),
    );
  }
  Json toJson() => {
    'sequence': sequence,
    'name': name,
    'plannedAt': plannedAt.toIso8601String(),
  };
}

class Manifest {
  final String tripId, routeName;
  final String? vehiclePlate;
  final DateTime departureAt, generatedAt;
  final List<ManifestStop> stops;
  final List<ManifestTicket> tickets;

  /// Vé đã soát lên xe (kể cả đã xuống), gợi ý số khách khi xuất bến/kết thúc.
  int get boardedCount => tickets
      .where(
        (t) => t.boardingStatus == 'Boarded' || t.boardingStatus == 'Alighted',
      )
      .length;
  const Manifest({
    required this.tripId,
    required this.routeName,
    required this.vehiclePlate,
    required this.departureAt,
    required this.generatedAt,
    required this.stops,
    required this.tickets,
  });
  factory Manifest.fromJson(Object? value) {
    final j = decodeObject(value);
    return Manifest(
      tripId: requiredString(j, 'tripId'),
      routeName: j['routeName'] as String? ?? '',
      vehiclePlate: j['vehiclePlate'] as String?,
      departureAt: parseUtc(requiredString(j, 'departureAt')),
      generatedAt: parseUtc(requiredString(j, 'generatedAt')),
      stops: decodeList(j['stops'] ?? const [], ManifestStop.fromJson),
      tickets: decodeList(j['tickets'] ?? const [], ManifestTicket.fromJson),
    );
  }
  Json toJson() => {
    'tripId': tripId,
    'routeName': routeName,
    'vehiclePlate': vehiclePlate,
    'departureAt': departureAt.toIso8601String(),
    'generatedAt': generatedAt.toIso8601String(),
    'stops': [for (final s in stops) s.toJson()],
    'tickets': [for (final t in tickets) t.toJson()],
  };
  Manifest withTickets(List<ManifestTicket> next) => Manifest(
    tripId: tripId,
    routeName: routeName,
    vehiclePlate: vehiclePlate,
    departureAt: departureAt,
    generatedAt: generatedAt,
    stops: stops,
    tickets: List.unmodifiable(next),
  );
}

/// Một lần quét chưa gửi lên máy chủ; `checkId` giúp gửi lại không bị ghi trùng.
class PendingCheck {
  final String checkId, code, action;
  final DateTime scannedAt;
  const PendingCheck(this.checkId, this.code, this.action, this.scannedAt);
  factory PendingCheck.fromJson(Object? value) {
    final j = decodeObject(value);
    return PendingCheck(
      requiredString(j, 'checkId'),
      requiredString(j, 'code'),
      requiredString(j, 'action'),
      parseUtc(requiredString(j, 'scannedAt')),
    );
  }
  Json toJson() => {
    'checkId': checkId,
    'code': code,
    'action': action,
    'scannedAt': scannedAt.toUtc().toIso8601String(),
  };
}

final _random = Random.secure();

/// UUID v4 cho `checkId`.
String newCheckId() {
  final b = List<int>.generate(16, (_) => _random.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}

/// Tìm vé theo nội dung QR (khớp đúng bản đã tải, chữ ký do máy chủ cấp)
/// hoặc mã vé gõ tay (không phân biệt hoa thường).
ManifestTicket? findTicket(List<ManifestTicket> tickets, String code) {
  final value = code.trim();
  if (value.isEmpty) return null;
  if (value.contains('.')) {
    for (final t in tickets) {
      if (t.qrPayload == value) return t;
    }
    return null;
  }
  final upper = value.toUpperCase();
  for (final t in tickets) {
    if (t.ticketCode == upper) return t;
  }
  return null;
}

/// Trạng thái kế tiếp theo cùng quy tắc Backend; null = vé đã ở bước đó / không áp dụng.
String? nextStatus(String action, String current) =>
    switch ((action, current)) {
      (actionBoard, 'NotBoarded' || 'NoShow') => 'Boarded',
      (actionAlight, 'Boarded') => 'Alighted',
      (actionNoShow, 'NotBoarded') => 'NoShow',
      _ => null,
    };

class LocalCheck {
  final String result;
  final ManifestTicket? ticket;
  const LocalCheck(this.result, this.ticket);
  String get label => resultLabels[result] ?? result;
}

/// Đếm theo trạng thái để hiện tóm tắt trên màn soát vé.
Map<String, int> boardingCounts(List<ManifestTicket> tickets) {
  final counts = {for (final k in boardingLabels.keys) k: 0};
  for (final t in tickets) {
    counts[t.boardingStatus] = (counts[t.boardingStatus] ?? 0) + 1;
  }
  return counts;
}
