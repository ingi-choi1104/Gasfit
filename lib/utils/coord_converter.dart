import 'dart:math';

/// WGS84 ↔ KATEC (Korea Transverse Mercator) 좌표 변환
///
/// KATEC 파라미터:
///   타원체  : GRS80 (a=6378137, f=1/298.257222101)
///   원점 위도: 38°N
///   원점 경도: 128°E
///   축척계수 : 0.9999
///   가산수 X : 400000 m (동)
///   가산수 Y : 600000 m (북)
class CoordConverter {
  // GRS80 타원체
  static const double _a = 6378137.0;
  static const double _f = 1 / 298.257222101;

  // KATEC 투영 파라미터
  static const double _lat0deg = 38.0;
  static const double _lon0deg = 128.0;
  static const double _k0 = 0.9999;
  static const double _fe = 400000.0;
  static const double _fn = 600000.0;

  static double get _e2 => 2 * _f - _f * _f;
  static double get _lat0 => _lat0deg * pi / 180;
  static double get _lon0 => _lon0deg * pi / 180;

  /// WGS84 (위도, 경도) → KATEC (x, y)
  static ({double x, double y}) wgs84ToKatec(double latDeg, double lonDeg) {
    final phi = latDeg * pi / 180;
    final lam = lonDeg * pi / 180;
    final e2 = _e2;

    final sinPhi = sin(phi);
    final cosPhi = cos(phi);
    final tanPhi = tan(phi);

    final N = _a / sqrt(1 - e2 * sinPhi * sinPhi);
    final T = tanPhi * tanPhi;
    final C = (e2 / (1 - e2)) * cosPhi * cosPhi;
    final A = (lam - _lon0) * cosPhi;

    final M = _meridianArc(phi, e2);
    final M0 = _meridianArc(_lat0, e2);

    final kx = _k0 * N * (
        A +
        (1 - T + C) * pow(A, 3) / 6 +
        (5 - 18 * T + T * T + 72 * C - 58 * (e2 / (1 - e2))) * pow(A, 5) / 120
    ) + _fe;

    final ky = _k0 * (
        M - M0 +
        N * tanPhi * (
            pow(A, 2) / 2 +
            (5 - T + 9 * C + 4 * C * C) * pow(A, 4) / 24 +
            (61 - 58 * T + T * T + 600 * C - 330 * (e2 / (1 - e2))) * pow(A, 6) / 720
        )
    ) + _fn;

    return (x: kx, y: ky);
  }

  /// KATEC (x, y) → WGS84 (위도, 경도)
  static ({double lat, double lon}) katecToWgs84(double kx, double ky) {
    final e2 = _e2;
    final e1 = (1 - sqrt(1 - e2)) / (1 + sqrt(1 - e2));

    final M0 = _meridianArc(_lat0, e2);
    final M = (ky - _fn) / _k0 + M0;

    final mu = M / (_a * (1 - e2 / 4 - 3 * e2 * e2 / 64 - 5 * e2 * e2 * e2 / 256));

    final phi1 = mu +
        (3 * e1 / 2 - 27 * pow(e1, 3) / 32) * sin(2 * mu) +
        (21 * e1 * e1 / 16 - 55 * pow(e1, 4) / 32) * sin(4 * mu) +
        (151 * pow(e1, 3) / 96) * sin(6 * mu) +
        (1097 * pow(e1, 4) / 512) * sin(8 * mu);

    final sinPhi1 = sin(phi1);
    final cosPhi1 = cos(phi1);
    final tanPhi1 = tan(phi1);

    final N1 = _a / sqrt(1 - e2 * sinPhi1 * sinPhi1);
    final T1 = tanPhi1 * tanPhi1;
    final C1 = (e2 / (1 - e2)) * cosPhi1 * cosPhi1;
    final R1 = _a * (1 - e2) / pow(1 - e2 * sinPhi1 * sinPhi1, 1.5);
    final D = (kx - _fe) / (N1 * _k0);

    final lat = phi1 - (N1 * tanPhi1 / R1) * (
        pow(D, 2) / 2 -
        (5 + 3 * T1 + 10 * C1 - 4 * C1 * C1 - 9 * (e2 / (1 - e2))) * pow(D, 4) / 24 +
        (61 + 90 * T1 + 298 * C1 + 45 * T1 * T1 - 252 * (e2 / (1 - e2)) - 3 * C1 * C1) *
            pow(D, 6) / 720
    );

    final lon = _lon0 + (
        D -
        (1 + 2 * T1 + C1) * pow(D, 3) / 6 +
        (5 - 2 * C1 + 28 * T1 - 3 * C1 * C1 + 8 * (e2 / (1 - e2)) + 24 * T1 * T1) *
            pow(D, 5) / 120
    ) / cosPhi1;

    return (lat: lat * 180 / pi, lon: lon * 180 / pi);
  }

  /// 자오선 호 길이 계산
  static double _meridianArc(double phi, double e2) {
    final e4 = e2 * e2;
    final e6 = e4 * e2;
    return _a * (
        (1 - e2 / 4 - 3 * e4 / 64 - 5 * e6 / 256) * phi -
        (3 * e2 / 8 + 3 * e4 / 32 + 45 * e6 / 1024) * sin(2 * phi) +
        (15 * e4 / 256 + 45 * e6 / 1024) * sin(4 * phi) -
        35 * e6 / 3072 * sin(6 * phi)
    );
  }
}
