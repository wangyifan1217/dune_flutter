// 灯塔 · 供给（省份）的显示名（2026-12-16）
//
//   中石油 / 中石化分类下的省份行写成「广东中石油」「内蒙古中石化」，一眼看出是哪家；
//   不筛分类时那一行是全省合计，仍叫「广东省」；其他分类（民营…）不动。
//   只改显示：权限、谁能看到、权益联动、资金池按省对数都还用原名（row['name']）。

const List<String> _kProvinceSuffixes = [
  '维吾尔自治区',
  '壮族自治区',
  '回族自治区',
  '特别行政区',
  '自治区',
  '省',
  '市',
];

/// 广东省 → 广东，内蒙古自治区 → 内蒙古，广西壮族自治区 → 广西，北京市 → 北京。
String lighthouseShortProvince(String name) {
  final s = name.trim();
  for (final suffix in _kProvinceSuffixes) {
    if (s.length > suffix.length + 1 && s.endsWith(suffix)) {
      return s.substring(0, s.length - suffix.length);
    }
  }
  return s;
}

/// 分类是中石油 / 中石化时返回「品牌」，否则空。
String lighthouseSupplyBrand(String group) {
  final g = group.trim();
  if (g.contains('中石油')) return '中石油';
  if (g.contains('中石化')) return '中石化';
  return '';
}

/// 供给行的显示名：中石油 / 中石化下「广东中石油」；名字里已经带品牌、或别的分类，原样返回。
String lighthouseSupplyDisplayName(String name, String group) {
  final brand = lighthouseSupplyBrand(group);
  final n = name.trim();
  if (brand.isEmpty || n.isEmpty || n.contains('中石油') || n.contains('中石化')) return n;
  return '${lighthouseShortProvince(n)}$brand';
}
