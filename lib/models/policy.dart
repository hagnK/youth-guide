import 'policy_conditions.dart';
import 'policy_eligibility.dart';
import 'region.dart';

export 'policy_conditions.dart';
export 'policy_eligibility.dart';

class Policy {
  final String id;
  final String name;
  final String keyword;
  final String description;
  final String supportContent;
  final String supervisingOrganization;
  final String applicationUrl;
  final bool isExample;

  /// A deliberately fictional, locally authored recommendation demo.
  /// External API data can never enable this flag.
  final bool isDemo;

  /// Display label, e.g. 서울, 서울 강남구 or 전국. Empty when unknown.
  final String region;

  /// Codes from functions/src/policy.ts; see matchRegionCodes. Null for lists
  /// published before they were added, or for local examples.
  final Set<String>? regionCodes;
  final int? minAge;
  final int? maxAge;
  final List<String> requirements;
  final String recruitmentStatus;
  final bool isRecruiting;
  final String deadline;

  /// The application period has dates, so it ends on a set day. 상시 and
  /// unknown periods have none.
  final bool hasDeadline;
  final String applicationMethod;
  final List<String> documents;
  final String sourceUrl;

  /// Free-text conditions from the source that the app cannot evaluate.
  final String additionalConditions;
  final PolicyEligibility? eligibility;

  /// Official conditions for suggestions; they never confirm eligibility.
  final PolicyConditions? conditions;

  const Policy({
    required this.id,
    required this.name,
    required this.keyword,
    required this.description,
    required this.supportContent,
    required this.supervisingOrganization,
    required this.applicationUrl,
    this.isExample = false,
    this.isDemo = false,
    this.region = '전국',
    this.regionCodes,
    this.minAge,
    this.maxAge,
    this.requirements = const [],
    this.recruitmentStatus = '모집 상태 확인 필요',
    this.isRecruiting = false,
    this.deadline = '공식 공고에서 신청 기한을 확인해 주세요.',
    this.hasDeadline = false,
    this.applicationMethod = '공식 공고에서 신청 절차를 확인해 주세요.',
    this.documents = const [],
    this.sourceUrl = '',
    this.additionalConditions = '',
    this.eligibility,
    this.conditions,
  });

  /// How this policy's area relates to a district of the official list.
  /// Without codes only the label can be read, and a label never confirms a
  /// match, so such a policy is at most unknown.
  /// Whether a schedule alarm can still come: an application period with
  /// dates that is open or ahead. Keep in step with alarmFinished in
  /// functions/src/alarms.ts.
  bool get alarmable =>
      !isDemo &&
      !isExample &&
      (recruitmentStatus == '모집 중' || recruitmentStatus == '모집 예정');

  /// Open all year with no dates, so one can apply any day.
  bool get isAlwaysOpen => recruitmentStatus == '상시 모집';

  RegionMatch regionMatch(String districtCode) {
    final codes = regionCodes;
    if (codes != null) return matchRegionCodes(codes, districtCode);
    return _labelMayCover(districtCode.substring(0, 2))
        ? RegionMatch.unknown
        : RegionMatch.none;
  }

  /// Whether the policy may apply to anyone in the province.
  bool touchesProvince(String provinceCode) {
    final codes = regionCodes;
    return codes != null
        ? regionCodesTouchProvince(codes, provinceCode)
        : _labelMayCover(provinceCode);
  }

  bool _labelMayCover(String provinceCode) {
    final names = region.split(RegExp(r'[·\s]+'));
    if (region.isEmpty || names.contains('전국')) return true;
    final province = provinceByCode(provinceCode);
    return province != null &&
        (names.contains(province.shortName) ||
            names.any((name) => provinceCodeForName(name) == provinceCode));
  }

  String get ageLabel {
    if (minAge != null && maxAge != null) return '만 $minAge~$maxAge세';
    if (minAge != null) return '만 $minAge세 이상';
    if (maxAge != null) return '만 $maxAge세 이하';
    return '연령 확인 필요';
  }

  List<String> get requirementLabels => [
    region.isEmpty ? '지역 확인 필요' : region,
    ageLabel,
    ...requirements,
  ];

  /// One line for lists: the first line of the description, or of the
  /// support content when there is no description. Empty when both are.
  /// The detail screen shows both in full.
  String get summaryLine {
    for (final text in [description, supportContent]) {
      for (final line in text.split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isNotEmpty) return trimmed;
      }
    }
    return '';
  }

  /// 0 or blank means the source did not state a limit, not "no limit".
  static int? _age(Object? value) {
    final age = int.tryParse(value?.toString() ?? '');
    return age == null || age <= 0 ? null : age;
  }

  static final _dateRange = RegExp(r'(\d{8})\s*~\s*(\d{8})');

  // aplyPrdSeCd values from the official API코드정보.xlsx.
  static const _periodSpecific = '0057001';
  static const _periodAlways = '0057002';
  static const _periodClosed = '0057003';

  /// Explicit dates decide whenever they exist, except that 마감 is always
  /// closed. Period codes that are not in the official file stay unknown.
  /// Keep in step with recruitmentState in functions/src/policy.ts.
  static ({bool isOpen, String? label}) _recruitment(
    String periodCode,
    String period,
    DateTime now,
  ) {
    const unknown = (isOpen: false, label: null);
    if (periodCode == _periodClosed) return (isOpen: false, label: '모집 마감');
    if (periodCode.isNotEmpty &&
        periodCode != _periodSpecific &&
        periodCode != _periodAlways) {
      return unknown;
    }
    final ranges = _dateRange.allMatches(period).toList();
    if (ranges.isEmpty) {
      return periodCode == _periodAlways
          ? (isOpen: true, label: '상시 모집')
          : unknown;
    }
    // Korea is UTC+9 all year, so this is the date there on any device.
    final today = now
        .toUtc()
        .add(const Duration(hours: 9))
        .toIso8601String()
        .substring(0, 10)
        .replaceAll('-', '');
    if (ranges.any(
      (range) =>
          range[1]!.compareTo(today) <= 0 && today.compareTo(range[2]!) <= 0,
    )) {
      return (isOpen: true, label: '모집 중');
    }
    return ranges.any((range) => range[1]!.compareTo(today) > 0)
        ? (isOpen: false, label: '모집 예정')
        : (isOpen: false, label: '모집 마감');
  }

  static String _formatPeriod(String period) => period.replaceAllMapped(
    RegExp(r'(\d{4})(\d{2})(\d{2})'),
    (date) => '${date[1]}.${date[2]}.${date[3]}',
  );

  factory Policy.fromJson(Map<String, dynamic> json, {DateTime? now}) {
    String? filled(String key) {
      final value = json[key]?.toString().trim() ?? '';
      return value.isEmpty ? null : value;
    }

    final period = filled('aplyYmd');
    final periodCode = filled('aplyPrdSeCd') ?? '';
    final recruitment = _recruitment(
      periodCode,
      period ?? '',
      now ?? DateTime.now(),
    );
    return Policy(
      id: json['plcyNo']?.toString() ?? '',
      name: json['plcyNm']?.toString() ?? '정책명 없음',
      keyword: filled('keyword') ?? filled('plcyKywdNm') ?? '분야 확인 필요',
      description: json['plcyExplnCn']?.toString() ?? '',
      supportContent: json['plcySprtCn']?.toString() ?? '',
      supervisingOrganization: json['sprvsnInstCdNm']?.toString() ?? '',
      applicationUrl: json['aplyUrlAddr']?.toString() ?? '',
      sourceUrl: json['refUrlAddr1']?.toString() ?? '',
      // Unknown API requirements must never imply eligibility.
      // Recommendation metadata and demo status are never imported from API text.
      region: json['region']?.toString() ?? '',
      regionCodes: switch (json['regionCodes']) {
        final String codes =>
          codes
              .split(',')
              .map((code) => code.trim())
              .where((code) => code.isNotEmpty)
              .toSet(),
        _ => null,
      },
      minAge: _age(json['sprtTrgtMinAge']),
      maxAge: _age(json['sprtTrgtMaxAge']),
      isRecruiting: recruitment.isOpen,
      recruitmentStatus: recruitment.label ?? '모집 상태 확인 필요',
      hasDeadline: period != null && _dateRange.hasMatch(period),
      deadline: period != null
          ? _formatPeriod(period)
          : periodCode == _periodAlways
          ? '상시 신청'
          : '공식 공고에서 신청 기한을 확인해 주세요.',
      applicationMethod: filled('plcyAplyMthdCn') ?? '공식 공고에서 신청 절차를 확인해 주세요.',
      additionalConditions: [
        ?filled('otherConditions'),
        ?filled('earnEtcCn'),
        ?filled('addAplyQlfcCndCn'),
        if (filled('ptcpPrpTrgtCn') case final excluded?) '참여 제한: $excluded',
      ].join('\n\n'),
      conditions: PolicyConditions.fromJson(json),
      documents: [
        if ((json['sbmsnDcmntCn']?.toString() ?? '').isNotEmpty)
          json['sbmsnDcmntCn'].toString(),
      ],
      requirements: [
        if ((json['earnCndSeNm']?.toString() ?? '').isNotEmpty)
          json['earnCndSeNm'].toString()
        else
          '소득 확인 필요',
        if ((json['jobCdNm']?.toString() ?? '').isNotEmpty)
          json['jobCdNm'].toString()
        else
          '취업 상태 확인 필요',
      ],
    );
  }
}
