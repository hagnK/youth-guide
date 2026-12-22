import 'region.dart';

export 'region.dart';

enum ActivityStatus {
  student('학생'),
  jobSeeking('취업 준비 중'),
  employed('재직 중'),
  selfEmployed('자영업·프리랜서'),
  takingBreak('휴직·휴식 중'),
  other('기타');

  const ActivityStatus(this.label);

  final String label;
}

/// The only saved conditions that leave the device. The district code also
/// gives the province: its first two digits.
typedef PolicyFilter = ({int age, String districtCode});

class UserProfile {
  const UserProfile({
    int? age,
    DateTime? birthDate,
    required this.province,
    required this.district,
    this.provinceCode,
    this.districtCode,
    this.activityStatus,
    this.annualIncomeManwon,
  }) : assert(age != null || birthDate != null),
       _legacyAge = age,
       _birthDate = birthDate;

  /// A profile in one district of the official list, with its names.
  factory UserProfile.inDistrict(
    District district, {
    int? age,
    DateTime? birthDate,
    ActivityStatus? activityStatus,
    int? annualIncomeManwon,
  }) => UserProfile(
    age: age,
    birthDate: birthDate,
    province: provinceByCode(district.provinceCode)!.name,
    provinceCode: district.provinceCode,
    district: district.name,
    districtCode: district.code,
    activityStatus: activityStatus,
    annualIncomeManwon: annualIncomeManwon,
  );

  final int? _legacyAge;
  final DateTime? _birthDate;

  /// Names as shown. For a region typed before the official list was used and
  /// not found in it, these keep what the person typed.
  final String province;
  final String district;

  /// Official 온통청년 codes, the same as a policy's zipCd. Null when the
  /// region has to be selected again.
  final String? provinceCode;
  final String? districtCode;
  final ActivityStatus? activityStatus;

  /// Personal annual income before tax, in whole units of 10,000 KRW.
  /// Null is not provided; zero explicitly means no income.
  final int? annualIncomeManwon;

  static const maxAnnualIncomeManwon = 999999999;

  bool get hasValidAnnualIncome {
    final income = annualIncomeManwon;
    return income == null || (income >= 0 && income <= maxAnnualIncomeManwon);
  }

  /// True when the codes name one district of the official list.
  bool get hasRegion {
    final found = districtByCode(districtCode);
    return found != null && found.provinceCode == provinceCode;
  }

  /// The region typed before the official list, for asking to select it again.
  String get previousRegion => '$province $district'.trim();

  String get regionLabel => hasRegion
      ? regionLabelOf(districtByCode(districtCode)!)
      : '거주지역 다시 선택 필요';

  /// Dates are calendar values, not instants; never convert a birthday to UTC.
  DateTime? get birthDate {
    final date = _birthDate;
    return date == null ? null : DateTime(date.year, date.month, date.day);
  }

  int get age => ageOn(DateTime.now());

  /// Legacy profiles keep their explicitly entered age until a birthday is set.
  int ageOn(DateTime today) {
    final date = birthDate;
    if (date == null) return _legacyAge ?? -1;
    final birthdayPending =
        today.month < date.month ||
        (today.month == date.month && today.day < date.day);
    return today.year - date.year - (birthdayPending ? 1 : 0);
  }

  bool hasValidAgeOn(DateTime today) {
    final date = birthDate;
    if (date == null) {
      return _legacyAge != null && _legacyAge >= 0 && _legacyAge <= 120;
    }
    final lastDate = DateTime(today.year, today.month, today.day);
    return !date.isBefore(DateTime(1900)) && !date.isAfter(lastDate);
  }

  String get summary => '$regionLabel · 만 $age세';

  String get formattedAnnualIncome {
    final income = annualIncomeManwon;
    if (income == null) return '미입력';
    final grouped = income.toString().replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
      (match) => '${match[1]},',
    );
    return '$grouped만원';
  }

  String get activityAndIncomeSummary =>
      '${activityStatus?.label ?? '활동 상태 미입력'} · '
      '연간 소득 $formattedAnnualIncome${annualIncomeManwon == null ? '' : ' (세전)'}';

  /// The only saved conditions that leave the device, and only for the policy
  /// assistant. The server uses them to search and never sends them to Gemini.
  PolicyFilter? get policyFilter {
    final years = age;
    return !hasRegion || years < 1 || years > 120
        ? null
        : (age: years, districtCode: districtCode!);
  }

  Map<String, dynamic> toJson() => {
    if (birthDate case final date?)
      'birthDate':
          '${date.year.toString().padLeft(4, '0')}-'
          '${date.month.toString().padLeft(2, '0')}-'
          '${date.day.toString().padLeft(2, '0')}'
    else
      'age': _legacyAge,
    'province': province,
    'provinceCode': ?provinceCode,
    'district': district,
    'districtCode': ?districtCode,
    if (activityStatus != null) 'activityStatus': activityStatus!.name,
    if (annualIncomeManwon != null) 'annualIncomeManwon': annualIncomeManwon,
  };

  /// A region that cannot be matched to the official list never fails the
  /// load: the other conditions are kept and the region is selected again.
  factory UserProfile.fromJson(Map<String, dynamic> json, {DateTime? today}) {
    final age = json['age'];
    final rawBirthDate = json['birthDate'];
    final rawActivityStatus = json['activityStatus'];
    final rawAnnualIncome = json['annualIncomeManwon'];
    ActivityStatus? activityStatus;
    if (rawActivityStatus != null) {
      for (final option in ActivityStatus.values) {
        if (option.name == rawActivityStatus) activityStatus = option;
      }
      if (activityStatus == null) {
        throw const FormatException('저장된 활동 상태를 확인할 수 없습니다.');
      }
    }
    if (rawAnnualIncome != null &&
        (rawAnnualIncome is! int ||
            rawAnnualIncome < 0 ||
            rawAnnualIncome > maxAnnualIncomeManwon)) {
      throw const FormatException('저장된 연간 소득을 확인할 수 없습니다.');
    }
    DateTime? birthDate;
    if (rawBirthDate != null) {
      if (rawBirthDate is! String ||
          !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(rawBirthDate)) {
        throw const FormatException('저장된 생년월일 형식이 올바르지 않습니다.');
      }
      final parts = rawBirthDate.split('-').map(int.parse).toList();
      birthDate = DateTime(parts[0], parts[1], parts[2]);
      // DateTime normalizes impossible dates; reject instead of silently moving
      // birthdays such as February 30 into the next month.
      if (birthDate.year != parts[0] ||
          birthDate.month != parts[1] ||
          birthDate.day != parts[2]) {
        throw const FormatException('저장된 생년월일이 존재하지 않는 날짜입니다.');
      }
    } else if (age is! int || age < 0 || age > 120) {
      throw const FormatException('저장된 나이를 확인할 수 없습니다.');
    }

    String text(Object? value) => value is String ? value.trim() : '';
    final province = text(json['province']);
    final district = text(json['district']);
    final savedCode = json['districtCode'];
    final District? found;
    String? provinceCode;
    if (savedCode != null) {
      found = districtByCode(text(savedCode));
      // A code that a later list no longer has keeps only its province.
      provinceCode = provinceByCode(text(json['provinceCode']))?.code;
    } else {
      // Saved before the official list: convert only an exact, single match.
      provinceCode = provinceCodeForName(province);
      found = provinceCode == null
          ? null
          : districtForName(provinceCode, district, oldProvinceName: province);
    }
    final legacyAge = rawBirthDate == null ? age as int : null;
    final profile = found != null
        ? UserProfile.inDistrict(
            found,
            age: legacyAge,
            birthDate: birthDate,
            activityStatus: activityStatus,
            annualIncomeManwon: rawAnnualIncome as int?,
          )
        : UserProfile(
            age: legacyAge,
            birthDate: birthDate,
            province: province,
            district: district,
            provinceCode: provinceCode,
            activityStatus: activityStatus,
            annualIncomeManwon: rawAnnualIncome as int?,
          );
    if (!profile.hasValidAgeOn(today ?? DateTime.now())) {
      throw const FormatException('생년월일은 1900년부터 오늘 사이여야 합니다.');
    }
    return profile;
  }
}

/// "3분 전", "2일 전" and so on, for review dates.
String relativeTimeLabel(DateTime time, DateTime now) {
  final elapsed = now.isBefore(time) ? Duration.zero : now.difference(time);
  if (elapsed.inSeconds < 60) return '${elapsed.inSeconds}초 전';
  if (elapsed.inMinutes < 60) return '${elapsed.inMinutes}분 전';
  if (elapsed.inHours < 24) return '${elapsed.inHours}시간 전';
  if (elapsed.inDays < 30) return '${elapsed.inDays}일 전';
  if (elapsed.inDays < 365) return '${elapsed.inDays ~/ 30}개월 전';
  return '${elapsed.inDays ~/ 365}년 전';
}

/// A private memo kept on this device, or this device's copy of a public
/// review it wrote ([publicVersion] set). The server holds the public one.
class LocalReview {
  const LocalReview({
    required this.id,
    required this.policyId,
    required this.policyName,
    required this.body,
    required this.createdAt,
    this.updatedAt,
    this.publicVersion,
  });

  final String id;
  final String policyId;
  final String policyName;
  final String body;
  final DateTime createdAt;
  final DateTime? updatedAt;

  /// The server version of a public review; null for a private memo.
  final int? publicVersion;

  bool get isEdited => updatedAt != null;
  bool get isPublic => publicVersion != null;

  String relativeCreatedAt(DateTime now) => relativeTimeLabel(createdAt, now);

  LocalReview copyWith({String? body, DateTime? updatedAt}) => LocalReview(
    id: id,
    policyId: policyId,
    policyName: policyName,
    body: body ?? this.body,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    publicVersion: publicVersion,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'policyId': policyId,
    'policyName': policyName,
    'body': body,
    'createdAt': createdAt.toIso8601String(),
    'updatedAt': updatedAt?.toIso8601String(),
    'publicVersion': ?publicVersion,
  };

  factory LocalReview.fromJson(Map<String, dynamic> json) {
    final policyId = json['policyId'] as String;
    final createdAt = DateTime.parse(json['createdAt'] as String);
    return LocalReview(
      // Older snapshots did not have an id. This deterministic fallback keeps
      // those reviews editable and deletable without a storage migration.
      id:
          json['id'] as String? ??
          '${policyId}_${createdAt.microsecondsSinceEpoch}',
      policyId: policyId,
      policyName: json['policyName'] as String,
      body: json['body'] as String,
      createdAt: createdAt,
      updatedAt: switch (json['updatedAt']) {
        final String value => DateTime.parse(value),
        _ => null,
      },
      publicVersion: (json['publicVersion'] as num?)?.toInt(),
    );
  }
}
