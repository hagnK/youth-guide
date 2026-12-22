import '../data/regions.dart';

export '../data/regions.dart'
    show District, Province, provinces, regionListRetrievedOn;

final _provincesByCode = {for (final item in provinces) item.code: item};
final _districtsByCode = {for (final item in districts) item.code: item};

Province? provinceByCode(String? code) => _provincesByCode[code];

District? districtByCode(String? code) => _districtsByCode[code];

/// Districts of one province, in the official list's order.
List<District> districtsIn(String provinceCode) => [
  for (final item in districts)
    if (item.provinceCode == provinceCode) item,
];

/// '서울 강남구'. 세종 has one district with the province's own name.
String regionLabelOf(District district) {
  final province = provinceByCode(district.provinceCode)!;
  return district.name == province.name
      ? province.name
      : '${province.shortName} ${district.name}';
}

String _compact(String? value) => (value ?? '').replaceAll(RegExp(r'\s+'), '');

/// A province name typed before the official list was used: the official
/// name, its short name, or an older name that points at one province.
String? provinceCodeForName(String? name) {
  final text = _compact(name);
  if (text.isEmpty) return null;
  for (final province in provinces) {
    if (_compact(province.name) == text || province.shortName == text) {
      return province.code;
    }
  }
  return provinceAliases[text];
}

/// The one district with exactly this name in the province, or null when
/// there is none or more than one. 광주 and 전남 are now one province (12),
/// so their old names only accept their own part: 광주 had only 구, and
/// 전남 had no 구.
District? districtForName(
  String provinceCode,
  String? name, {
  String? oldProvinceName,
}) {
  final text = _compact(name);
  if (text.isEmpty) return null;
  final old = _compact(oldProvinceName);
  final matches = [
    for (final district in districtsIn(provinceCode))
      if (_compact(district.name) == text &&
          switch (old) {
            '광주' || '광주광역시' => district.name.endsWith('구'),
            '전남' || '전라남도' => !district.name.endsWith('구'),
            _ => true,
          })
        district,
  ];
  return matches.length == 1 ? matches.single : null;
}

/// How a policy's area relates to one district.
enum RegionMatch {
  /// Every province.
  nationwide,

  /// The whole province the district is in.
  province,

  /// The district itself.
  district,

  /// Not known, or possibly part of the province. Shown so that nobody misses
  /// a policy, but never used for recommendations.
  unknown,

  /// Clearly somewhere else.
  none,
}

/// Reads regionCodes written by functions/src/policy.ts: "all", two-digit
/// codes for whole provinces, five-digit district codes, and "11?" for other
/// parts of a province that may be covered. An empty set means unknown.
RegionMatch matchRegionCodes(Set<String> codes, String districtCode) {
  if (codes.isEmpty) return RegionMatch.unknown;
  if (codes.contains('all')) return RegionMatch.nationwide;
  final provinceCode = districtCode.substring(0, 2);
  if (codes.contains(provinceCode)) return RegionMatch.province;
  if (codes.contains(districtCode)) return RegionMatch.district;
  if (codes.contains('$provinceCode?')) return RegionMatch.unknown;
  return RegionMatch.none;
}

/// Whether a policy may apply to anyone in the province. Used when browsing
/// another province, so any part of it counts.
bool regionCodesTouchProvince(Set<String> codes, String provinceCode) =>
    codes.isEmpty ||
    codes.contains('all') ||
    codes.any((code) => code.startsWith(provinceCode));
