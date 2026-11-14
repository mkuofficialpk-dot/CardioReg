// Statistics for the Analyse tab. Pure Dart; every function is checked against SciPy in test/stats_test.dart.
import 'dart:math' as math;

double lgamma(double z) {
  const c = [
    0.99999999999980993, 676.5203681218851, -1259.1392167224028, 771.32342877765313, -176.61502916214059,
    12.507343278686905, -0.13857109526572012, 9.9843695780195716e-6, 1.5056327351493116e-7,
  ];
  if (z < 0.5) return math.log(math.pi / math.sin(math.pi * z)) - lgamma(1 - z);
  z -= 1;
  var x = c[0];
  for (var i = 1; i < 9; i++) {
    x += c[i] / (z + i);
  }
  final t = z + 7.5;
  return 0.5 * math.log(2 * math.pi) + (z + 0.5) * math.log(t) - t + math.log(x);
}

/// Regularised lower incomplete gamma P(a, x).
double gammp(double a, double x) {
  if (x <= 0) return 0;
  final gln = lgamma(a);
  if (x < a + 1) {
    var ap = a, sum = 1 / a, del = sum;
    for (var n = 0; n < 500; n++) {
      ap++;
      del *= x / ap;
      sum += del;
      if (del.abs() < sum.abs() * 1e-14) break;
    }
    return sum * math.exp(-x + a * math.log(x) - gln);
  }
  var b = x + 1 - a, c = 1e300, d = 1 / b, h = d;
  for (var i = 1; i < 500; i++) {
    final an = -i * (i - a);
    b += 2;
    d = an * d + b;
    if (d.abs() < 1e-300) d = 1e-300;
    c = b + an / c;
    if (c.abs() < 1e-300) c = 1e-300;
    d = 1 / d;
    final del = d * c;
    h *= del;
    if ((del - 1).abs() < 1e-14) break;
  }
  return 1 - math.exp(-x + a * math.log(x) - gln) * h;
}

double chi2p(double x, double df) => (1 - gammp(df / 2, x / 2)).clamp(0.0, 1.0);

double _betacf(double a, double b, double x) {
  final qab = a + b, qap = a + 1, qam = a - 1;
  var c = 1.0, d = 1 - qab * x / qap;
  if (d.abs() < 1e-300) d = 1e-300;
  d = 1 / d;
  var h = d;
  for (var m = 1; m <= 500; m++) {
    final m2 = 2 * m;
    var aa = m * (b - m) * x / ((qam + m2) * (a + m2));
    d = 1 + aa * d;
    if (d.abs() < 1e-300) d = 1e-300;
    c = 1 + aa / c;
    if (c.abs() < 1e-300) c = 1e-300;
    d = 1 / d;
    h *= d * c;
    aa = -(a + m) * (qab + m) * x / ((a + m2) * (qap + m2));
    d = 1 + aa * d;
    if (d.abs() < 1e-300) d = 1e-300;
    c = 1 + aa / c;
    if (c.abs() < 1e-300) c = 1e-300;
    d = 1 / d;
    final del = d * c;
    h *= del;
    if ((del - 1).abs() < 1e-14) break;
  }
  return h;
}

/// Regularised incomplete beta I_x(a, b).
double betai(double a, double b, double x) {
  if (x <= 0) return 0;
  if (x >= 1) return 1;
  final bt = math.exp(lgamma(a + b) - lgamma(a) - lgamma(b) + a * math.log(x) + b * math.log(1 - x));
  return x < (a + 1) / (a + b + 2) ? bt * _betacf(a, b, x) / a : 1 - bt * _betacf(b, a, 1 - x) / b;
}

/// Two-sided p for Student t.
double tp(double t, double df) => betai(df / 2, 0.5, df / (df + t * t));

/// Upper tail p for F.
double fp(double f, double d1, double d2) => betai(d2 / 2, d1 / 2, d2 / (d2 + d1 * f));

/// Two-sided p from a z score.
double zp(double z) => chi2p(z * z, 1);

/// Sample skewness (adjusted Fisher–Pearson, as Excel SKEW and SPSS). 0 when it cannot be worked out.
double skewness(List<double> v) {
  final n = v.length;
  if (n < 3) return 0;
  final m = mean(v), s = sd(v);
  if (s == 0) return 0;
  final m3 = v.fold<double>(0, (a, x) => a + math.pow((x - m) / s, 3).toDouble());
  return n / ((n - 1) * (n - 2)) * m3;
}

/// Inverse of the chi-square upper tail: x with chi2p(x, df) == p.
double chi2Inv(double p, double df) {
  var lo = 0.0, hi = math.max(10.0, df * 10);
  while (chi2p(hi, df) > p) {
    hi *= 2;
  }
  for (var i = 0; i < 200; i++) {
    final mid = (lo + hi) / 2;
    if (chi2p(mid, df) > p) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return (lo + hi) / 2;
}

/// Exact 95% interval for observed/expected deaths (Poisson on the observed count, Ulm / Garwood method).
(double, double) oeInterval(int observed, double expected) {
  if (expected <= 0) return (double.nan, double.nan);
  final lo = observed == 0 ? 0.0 : chi2Inv(0.975, 2.0 * observed) / 2;
  final hi = chi2Inv(0.025, 2.0 * observed + 2) / 2;
  return (lo / expected, hi / expected);
}

double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;

double sd(List<double> v) {
  if (v.length < 2) return 0;
  final m = mean(v);
  return math.sqrt(v.fold<double>(0, (a, b) => a + (b - m) * (b - m)) / (v.length - 1));
}

double quantile(List<double> v, double q) {
  final s = [...v]..sort();
  final p = (s.length - 1) * q;
  final lo = p.floor(), hi = p.ceil();
  return s[lo] + (s[hi] - s[lo]) * (p - lo);
}

class TestResult {
  final String test;
  final double p;
  final String? effect; // e.g. "difference 2.1 (95% CI 1.0 to 3.2)"
  final String? warning;
  const TestResult(this.test, this.p, {this.effect, this.warning});
}

/// Welch's t-test (unequal variances).
TestResult welch(List<double> a, List<double> b) {
  final ma = mean(a), mb = mean(b), va = math.pow(sd(a), 2), vb = math.pow(sd(b), 2);
  final se2 = va / a.length + vb / b.length;
  if (se2 == 0) return TestResult('Welch t-test', ma == mb ? 1 : 0);
  final t = (ma - mb) / math.sqrt(se2);
  final df = se2 * se2 / (math.pow(va / a.length, 2) / (a.length - 1) + math.pow(vb / b.length, 2) / (b.length - 1));
  final p = tp(t, df);
  final tc = _tCrit(df);
  final d = ma - mb, half = tc * math.sqrt(se2);
  return TestResult('Welch t-test', p, effect: 'difference ${fmt(d)} (95% CI ${fmt(d - half)} to ${fmt(d + half)})');
}

/// 97.5th percentile of t by bisection.
double _tCrit(double df) {
  var lo = 0.0, hi = 50.0;
  for (var i = 0; i < 80; i++) {
    final mid = (lo + hi) / 2;
    if (tp(mid, df) > 0.05) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return (lo + hi) / 2;
}

List<double> _ranks(List<double> all) {
  final idx = List<int>.generate(all.length, (i) => i)..sort((x, y) => all[x].compareTo(all[y]));
  final r = List<double>.filled(all.length, 0);
  var i = 0;
  while (i < idx.length) {
    var j = i;
    while (j + 1 < idx.length && all[idx[j + 1]] == all[idx[i]]) {
      j++;
    }
    final avg = (i + j) / 2 + 1;
    for (var k = i; k <= j; k++) {
      r[idx[k]] = avg;
    }
    i = j + 1;
  }
  return r;
}

double _tieTerm(List<double> all) {
  final counts = <double, int>{};
  for (final v in all) {
    counts[v] = (counts[v] ?? 0) + 1;
  }
  return counts.values.fold<double>(0, (s, t) => s + (t * t * t - t).toDouble());
}

/// Mann–Whitney U, as SciPy's default: the exact p when the smaller group has 8 or fewer values and no
/// values are tied; otherwise the normal approximation with tie and continuity correction.
TestResult mannWhitney(List<double> a, List<double> b) {
  final all = [...a, ...b];
  final r = _ranks(all);
  final r1 = r.take(a.length).fold<double>(0, (s, v) => s + v);
  final n1 = a.length.toDouble(), n2 = b.length.toDouble(), n = n1 + n2;
  final u1 = r1 - n1 * (n1 + 1) / 2;
  final mu = n1 * n2 / 2;
  final tieTerm = _tieTerm(all);
  if (tieTerm == 0 && math.min(a.length, b.length) <= 8) {
    final u = math.max(u1, n1 * n2 - u1).round();
    return TestResult('Mann–Whitney U (exact)', (2 * _uUpperTail(a.length, b.length, u)).clamp(0.0, 1.0));
  }
  final sigma = math.sqrt(n1 * n2 / 12 * ((n + 1) - tieTerm / (n * (n - 1))));
  if (sigma == 0) return const TestResult('Mann–Whitney U', 1);
  final z = ((u1 - mu).abs() - 0.5) / sigma;
  return TestResult('Mann–Whitney U', zp(z < 0 ? 0 : z));
}

/// P(U >= u) under no difference, from the exact distribution of U (no ties).
/// Counts come from the Gaussian binomial [m+n choose m], built factor by factor.
double _uUpperTail(int n1, int n2, int u) {
  final m = math.min(n1, n2), n = math.max(n1, n2);
  final deg = m * n;
  // Work with probabilities scaled per step to stay inside double range.
  var c = List<double>.filled(deg + 1, 0)..[0] = 1;
  for (var i = 1; i <= m; i++) {
    // multiply by (1 - q^(n+i)) then divide by (1 - q^i); result stays a polynomial with non-negative terms
    final k = n + i;
    for (var j = deg; j >= k; j--) {
      c[j] -= c[j - k];
    }
    for (var j = i; j <= deg; j++) {
      c[j] += c[j - i];
    }
    // scale to probabilities of this step's distribution to avoid overflow
    final total = c.fold<double>(0, (s, v) => s + v);
    c = [for (final v in c) v / total];
  }
  var tail = 0.0;
  for (var j = u; j <= deg; j++) {
    tail += c[j] < 0 ? 0.0 : c[j];
  }
  return tail;
}

/// One-way ANOVA.
TestResult anova(List<List<double>> groups) {
  final all = groups.expand((g) => g).toList();
  final gm = mean(all);
  var ssb = 0.0, ssw = 0.0;
  for (final g in groups) {
    final m = mean(g);
    ssb += g.length * (m - gm) * (m - gm);
    for (final v in g) {
      ssw += (v - m) * (v - m);
    }
  }
  final d1 = groups.length - 1.0, d2 = all.length - groups.length.toDouble();
  if (ssw == 0) return TestResult('One-way ANOVA', ssb == 0 ? 1 : 0);
  return TestResult('One-way ANOVA', fp((ssb / d1) / (ssw / d2), d1, d2));
}

/// Kruskal–Wallis H with tie correction.
TestResult kruskal(List<List<double>> groups) {
  final all = groups.expand((g) => g).toList();
  final r = _ranks(all);
  final n = all.length.toDouble();
  var h = 0.0, k = 0;
  for (final g in groups) {
    final s = r.sublist(k, k + g.length).fold<double>(0, (a, b) => a + b);
    h += s * s / g.length;
    k += g.length;
  }
  h = 12 / (n * (n + 1)) * h - 3 * (n + 1);
  final corr = 1 - _tieTerm(all) / (n * n * n - n);
  if (corr == 0) return const TestResult('Kruskal–Wallis', 1);
  return TestResult('Kruskal–Wallis', chi2p(h / corr, groups.length - 1.0));
}

double _lf(int x) => lgamma(x + 1.0);

/// Fisher's exact test for 2×2 (two-sided, as SciPy).
TestResult fisher(int a, int b, int c, int d) {
  final n = a + b + c + d, r = a + b, k = a + c;
  double p(int x) => math.exp(_lf(r) + _lf(n - r) + _lf(k) + _lf(n - k) - _lf(n) - _lf(x) - _lf(r - x) - _lf(k - x) - _lf(n - r - k + x));
  final p0 = p(a);
  var s = 0.0;
  for (var x = math.max(0, r + k - n); x <= math.min(r, k); x++) {
    final px = p(x);
    if (px <= p0 * (1 + 1e-7)) s += px;
  }
  return TestResult("Fisher's exact", s.clamp(0.0, 1.0));
}

/// Chi-square test of independence (no continuity correction). Warns when expected counts are small.
TestResult chiSquare(List<List<int>> table) {
  final rows = table.map((r) => r.fold<int>(0, (a, b) => a + b)).toList();
  final cols = List<int>.generate(table.first.length, (j) => table.fold<int>(0, (a, r) => a + r[j]));
  final n = rows.fold<int>(0, (a, b) => a + b);
  var x2 = 0.0, small = 0, cells = 0;
  for (var i = 0; i < table.length; i++) {
    for (var j = 0; j < cols.length; j++) {
      final e = rows[i] * cols[j] / n;
      if (e == 0) continue;
      cells++;
      if (e < 5) small++;
      x2 += math.pow(table[i][j] - e, 2) / e;
    }
  }
  final usedRows = rows.where((r) => r > 0).length, usedCols = cols.where((c) => c > 0).length;
  final df = (usedRows - 1) * (usedCols - 1);
  if (df <= 0) return const TestResult('Chi-square', 1);
  return TestResult('Chi-square', chi2p(x2, df.toDouble()),
      warning: cells > 0 && small / cells > 0.2 ? 'Some groups are small; treat this p-value with caution.' : null);
}

/// Wilson 95% interval for a proportion.
(double, double) wilson(int k, int n) {
  if (n == 0) return (0, 0);
  const z = 1.959963984540054;
  final p = k / n;
  final den = 1 + z * z / n;
  final centre = (p + z * z / (2 * n)) / den;
  final half = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den;
  return ((centre - half).clamp(0.0, 1.0), (centre + half).clamp(0.0, 1.0));
}

String fmt(double v) {
  if (v.isNaN || v.isInfinite) return '—';
  final a = v.abs();
  if (a >= 100) return v.toStringAsFixed(0);
  if (a >= 10) return v.toStringAsFixed(1);
  return v.toStringAsFixed(2);
}

String fmtP(double p) => p < 0.001 ? '<0.001' : p.toStringAsFixed(3);
