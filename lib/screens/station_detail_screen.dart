import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';
import '../models/user_settings.dart';
import '../providers/favorites_provider.dart';
import '../providers/settings_provider.dart';
import '../services/opinet_service.dart';
import '../services/maps_service.dart';
import '../utils/calculator.dart';
import '../theme/app_theme.dart';
import '../widgets/banner_ad_widget.dart';
import '../widgets/tutorial_skip_bar.dart';

final _won = NumberFormat('#,###', 'ko_KR');
final _dec = NumberFormat('#,###.0#', 'ko_KR');

class StationDetailScreen extends StatefulWidget {
  final OptimizationResult result;
  final bool isRouteMode;
  /// 경로 모드일 때 최종 목적지 좌표
  final LatLng? destination;

  const StationDetailScreen({
    super.key,
    required this.result,
    this.isRouteMode = false,
    this.destination,
  });

  @override
  State<StationDetailScreen> createState() => _StationDetailScreenState();
}

const String _detailTutorialKey = 'tutorial_detail_v1';
const int _detailTotalSteps = 2;

class _StationDetailScreenState extends State<StationDetailScreen> {
  final _opinet = OpinetService();
  final _maps = MapsService();
  bool _loadingDetail = false;

  // ─── 튜토리얼 ────────────────────────────────────────────
  final _tutorialStep = ValueNotifier<int>(1);
  final _naviButtonKey = GlobalKey();
  final _summaryCardKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    final station = widget.result.station;
    if (!station.detailLoaded) {
      _loadDetail(station);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 400));
      if (mounted) await _checkAndStartTutorial();
    });
  }

  @override
  void dispose() {
    _tutorialStep.dispose();
    super.dispose();
  }

  Future<void> _checkAndStartTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    final shown = prefs.getBool(_detailTutorialKey) ?? false;
    if (!shown && mounted) _startTutorial();
  }

  void _startTutorial() {
    _tutorialStep.value = 1;
    ShowcaseView.get().startShowCase([
      _summaryCardKey,
      _naviButtonKey,
    ]);
  }

  Future<void> _onTutorialFinish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_detailTutorialKey, true);
  }

  Future<void> _loadDetail(dynamic station) async {
    setState(() => _loadingDetail = true);

    final detail = await _opinet.fetchStationDetail(station.id);
    if (detail != null) {
      station.address = detail.address;
      station.tel = detail.tel;
      station.carWashYn = detail.carWash;
      station.detailLoaded = true;
    }

    // 주소가 비어있으면 역지오코딩 폴백
    if ((station.address as String).isEmpty) {
      final geo = await _maps.reverseGeocode(station.latitude, station.longitude);
      if (geo.isNotEmpty) station.address = geo;
    }

    if (mounted) setState(() => _loadingDetail = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.result.station;
    final savings = widget.result.savingsWon;
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return ShowCaseWidget(
      onFinish: _onTutorialFinish,
      onStart: (index, key) {
        _tutorialStep.value = (index ?? 0) + 1;
      },
      globalFloatingActionWidget: (context) => FloatingActionWidget(
        left: 16,
        right: 16,
        bottom: bottomInset + 72,
        child: TutorialSkipBar(
          prefKey: _detailTutorialKey,
          totalSteps: _detailTotalSteps,
          currentStepNotifier: _tutorialStep,
        ),
      ),
      blurValue: 2,
      builder: (ctx) => Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.name),
              if (_loadingDetail)
                const Text('정보 로딩 중...', style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal))
              else if (s.address.isNotEmpty)
                Text(
                  s.address,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.normal),
                  overflow: TextOverflow.ellipsis,
                ),
            ],
          ),
          actions: [
            IconButton(
              icon: const Icon(Icons.help_outline),
              tooltip: '도움말',
              onPressed: _startTutorial,
            ),
            Consumer<FavoritesProvider>(
              builder: (ctx, favProv, _) {
                final isFav = favProv.isFavorite(s.id);
                return IconButton(
                  icon: Icon(
                    isFav ? Icons.star : Icons.star_border,
                    color: isFav ? Colors.amber : null,
                  ),
                  tooltip: isFav ? '즐겨찾기 해제' : '즐겨찾기 추가',
                  onPressed: () async {
                    final ok = await favProv.toggleFavorite(s);
                    if (!ok && ctx.mounted) {
                      ScaffoldMessenger.of(ctx).showSnackBar(
                        const SnackBar(
                          content: Text('즐겨찾기는 최대 10개까지 저장 가능합니다.'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                );
              },
            ),
          ],
        ),
        body: SafeArea(
          top: false,
          minimum: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            children: [
              Expanded(
                child: SafeArea(
                  bottom: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      tutorialCard(
                        key: _summaryCardKey,
                        title: '비용 요약',
                        description: '총 비용 = 주유비 + 이동 연료비\n\n실질 단가: 카드 할인 적용 후 단가\n거리: 주유소까지 이동 거리\n\n🏆 표시가 있으면 가장 유리한 주유소!',
                        child: _SummaryCard(result: widget.result, isRouteMode: widget.isRouteMode),
                      ),
                      const SizedBox(height: 16),
                      tutorialCard(
                        key: _naviButtonKey,
                        title: '길 안내 시작',
                        description: widget.isRouteMode && widget.destination != null
                            ? '설정에서 선택한 네비 앱으로 바로 실행!\n\nT맵·네이버지도: 주유소를 경유지로\n자동 설정해 목적지까지 안내\n카카오맵: 주유소까지만 안내\n(경유지 미지원)\n\n설정 > 선호 네비 앱에서 변경 가능'
                            : '설정에서 선택한 네비 앱으로 바로 실행!\n\n카카오맵 버튼: 지도에서 위치 확인\n길 안내 버튼: 내비게이션 즉시 시작\n\n설정 > 선호 네비 앱에서 변경 가능',
                        child: _ActionButtons(
                          station: s,
                          address: s.address,
                          isRouteMode: widget.isRouteMode,
                          destination: widget.destination,
                        ),
                      ),
                    const SizedBox(height: 16),
                    _SectionTitle('비용 분석'),
                    _CostBreakdownCard(result: widget.result, isRouteMode: widget.isRouteMode),
                    const SizedBox(height: 16),
                    if (widget.result.appliedDiscount != null) ...[
                      _SectionTitle('적용 카드 할인'),
                      _DiscountCard(result: widget.result),
                      const SizedBox(height: 16),
                    ],
                    if (widget.result.savingsWon != null) ...[
                      _SectionTitle('절감 분석'),
                      _SavingsCard(savings: widget.result.savingsWon!),
                      const SizedBox(height: 16),
                    ],
                    _SectionTitle('주유소 정보'),
                    _StationInfoCard(station: s),
                  ],
                ),
              ),
            ),
          ),
          const BannerAdWidget(),
        ],
      ),
    ),
  ),
);
  }
}

class _ActionButtons extends StatefulWidget {
  final dynamic station;
  final String address;
  final bool isRouteMode;
  final LatLng? destination;

  const _ActionButtons({
    required this.station,
    required this.address,
    required this.isRouteMode,
    required this.destination,
  });

  @override
  State<_ActionButtons> createState() => _ActionButtonsState();
}

class _ActionButtonsState extends State<_ActionButtons> {
  final _maps = MapsService();
  LatLng? _resolvedLatLng;
  bool _resolving = false;

  dynamic get station => widget.station;
  String get address => widget.address;
  bool get isRouteMode => widget.isRouteMode;
  LatLng? get destination => widget.destination;

  /// 주소로 geocode하여 정확한 좌표를 얻은 뒤 콜백 실행
  Future<void> _withResolvedCoords(Future<void> Function(double lat, double lng) action) async {
    if (_resolvedLatLng != null) {
      await action(_resolvedLatLng!.latitude, _resolvedLatLng!.longitude);
      return;
    }

    if (address.isNotEmpty) {
      setState(() => _resolving = true);
      final latLng = await _maps.geocode(address);
      if (mounted) setState(() => _resolving = false);
      if (latLng != null) {
        _resolvedLatLng = latLng;
        await action(latLng.latitude, latLng.longitude);
        return;
      }
    }

    // geocode 실패 시 기존 좌표 사용
    await action(station.latitude as double, station.longitude as double);
  }

  /// 카카오맵으로 주유소 위치 보기 (주소 기반 검색)
  Future<void> _openKakaoMap() async {
    final query = address.isNotEmpty ? address : station.name;
    final appUrl = Uri.parse(
        'kakaomap://search?q=${Uri.encodeComponent(query)}&p=${station.latitude},${station.longitude}');
    final webUrl = Uri.parse(
        'https://map.kakao.com/link/search/${Uri.encodeComponent(query)}');
    if (await canLaunchUrl(appUrl)) {
      await launchUrl(appUrl);
    } else {
      await launchUrl(webUrl, mode: LaunchMode.externalApplication);
    }
  }

  /// T맵 네비
  Future<void> _openTmap() async {
    await _withResolvedCoords((lat, lng) async {
      final stationLabel = address.isNotEmpty ? address : station.name as String;
      final Uri url;
      if (isRouteMode && destination != null) {
        url = Uri.parse(
          'tmap://route'
          '?goalx=${destination!.longitude}&goaly=${destination!.latitude}'
          '&via1x=$lng&via1y=$lat'
          '&via1name=${Uri.encodeComponent(stationLabel)}',
        );
      } else {
        url = Uri.parse(
          'tmap://route'
          '?goalx=$lng&goaly=$lat'
          '&name=${Uri.encodeComponent(stationLabel)}',
        );
      }
      try {
        await launchUrl(url);
      } catch (_) {
        await launchUrl(
          Uri.parse('market://details?id=com.skt.tmap.ku'),
          mode: LaunchMode.externalApplication,
        );
      }
    });
  }

  /// 카카오내비
  Future<void> _openKakaoNavi() async {
    await _withResolvedCoords((lat, lng) async {
      final Uri url;
      if (isRouteMode && destination != null) {
        // 카카오맵 URL scheme은 경유지 미지원 → 주유소까지 안내
        url = Uri.parse(
          'kakaomap://route'
          '?ep=$lat,$lng'
          '&by=CAR',
        );
      } else {
        url = Uri.parse(
          'kakaomap://route'
          '?ep=$lat,$lng'
          '&by=CAR',
        );
      }
      try {
        if (await canLaunchUrl(url)) {
          await launchUrl(url);
        } else {
          await launchUrl(
            Uri.parse('market://details?id=com.locnall.KimGiSa'),
            mode: LaunchMode.externalApplication,
          );
        }
      } catch (_) {
        await launchUrl(
          Uri.parse('market://details?id=com.locnall.KimGiSa'),
          mode: LaunchMode.externalApplication,
        );
      }
    });
  }

  /// 네이버지도
  Future<void> _openNaverMap() async {
    await _withResolvedCoords((lat, lng) async {
      final stationLabel = address.isNotEmpty ? address : station.name as String;
      final name = Uri.encodeComponent(stationLabel);
      final Uri url;
      if (isRouteMode && destination != null) {
        // 네이버지도는 경유지 지원: via1
        url = Uri.parse(
          'nmap://route/car'
          '?dlat=${destination!.latitude}&dlng=${destination!.longitude}&dname=${Uri.encodeComponent("목적지")}'
          '&v1lat=$lat&v1lng=$lng&v1name=$name',
        );
      } else {
        url = Uri.parse(
          'nmap://route/car'
          '?dlat=$lat&dlng=$lng&dname=$name',
        );
      }
      try {
        if (await canLaunchUrl(url)) {
          await launchUrl(url);
        } else {
          await launchUrl(
            Uri.parse('market://details?id=com.nhn.android.nmap'),
            mode: LaunchMode.externalApplication,
          );
        }
      } catch (_) {
        await launchUrl(
          Uri.parse('market://details?id=com.nhn.android.nmap'),
          mode: LaunchMode.externalApplication,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final navi = context.watch<SettingsProvider>().settings.preferredNavi;

    final String naviLabel;
    final VoidCallback naviAction;
    switch (navi) {
      case NaviApp.tmap:
        naviLabel = isRouteMode && destination != null ? 'T맵 경유 안내' : 'T맵 길 안내';
        naviAction = _openTmap;
      case NaviApp.kakao:
        naviLabel = isRouteMode && destination != null ? '카카오 주유소 안내' : '카카오 길 안내';
        naviAction = _openKakaoNavi;
      case NaviApp.naver:
        naviLabel = isRouteMode && destination != null ? '네이버 경유 안내' : '네이버 길 안내';
        naviAction = _openNaverMap;
    }

    return Row(
      children: [
        Expanded(
          child: OutlinedButton.icon(
            onPressed: _openKakaoMap,
            icon: const Icon(Icons.map),
            label: const Text('카카오맵'),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton.icon(
            onPressed: _resolving ? null : naviAction,
            icon: _resolving
                ? const SizedBox(
                    width: 16, height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.navigation),
            label: Text(_resolving ? '좌표 확인 중...' : naviLabel),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
      );
}

class _SummaryCard extends StatelessWidget {
  final OptimizationResult result;
  final bool isRouteMode;

  const _SummaryCard({required this.result, required this.isRouteMode});

  @override
  Widget build(BuildContext context) {
    final isBest = result.isBestValue;
    return Card(
      color: isBest ? AppTheme.bestValue : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (isBest)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  '🏆 최적 주유소',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                _StatItem(
                  label: '총 비용',
                  value: '${_won.format(result.totalCostWon)}원',
                  textColor: isBest ? Colors.white : null,
                  large: true,
                ),
                _StatItem(
                  label: '실질 단가',
                  value: '${_won.format(result.effectivePricePerLiter)}원/L',
                  textColor: isBest ? Colors.white : null,
                ),
                _StatItem(
                  label: isRouteMode ? '우회 거리' : '거리',
                  value: isRouteMode && result.detourMinutes != null
                      ? '${_dec.format(result.travelDistanceKm)}km (+${result.detourMinutes}분)'
                      : '${_dec.format(result.travelDistanceKm)}km',
                  textColor: isBest ? Colors.white : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StatItem extends StatelessWidget {
  final String label;
  final String value;
  final Color? textColor;
  final bool large;

  const _StatItem({
    required this.label,
    required this.value,
    this.textColor,
    this.large = false,
  });

  @override
  Widget build(BuildContext context) => Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: large ? 20 : 16,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              color: textColor?.withValues(alpha: 0.8) ?? Colors.grey[600],
            ),
          ),
        ],
      );
}

class _CostBreakdownCard extends StatelessWidget {
  final OptimizationResult result;
  final bool isRouteMode;

  const _CostBreakdownCard({required this.result, required this.isRouteMode});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            _Row('표시 단가', '${_won.format(result.pricePerLiter)}원/L'),
            if (result.discountPerLiter > 0)
              _Row(
                '카드 할인',
                '-${_won.format(result.discountPerLiter)}원/L',
                valueColor: AppTheme.saving,
              ),
            _Row(
              '실질 단가',
              '${_won.format(result.effectivePricePerLiter)}원/L',
              bold: true,
            ),
            const Divider(),
            _Row('주유 용량', '${_dec.format(result.liters)}L'),
            _Row('주유비', '${_won.format(result.fuelCostWon)}원'),
            _Row(
              isRouteMode
                  ? (result.detourMinutes != null
                      ? '우회 이동 비용 (+${result.detourMinutes}분)'
                      : '우회 이동 비용')
                  : '왕복 이동 비용',
              '+${_won.format(result.roundTripCostWon)}원',
              valueColor: Colors.orange[700],
            ),
            const Divider(),
            _Row(
              '총 비용',
              '${_won.format(result.totalCostWon)}원',
              bold: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  final bool bold;

  const _Row(this.label, this.value, {this.valueColor, this.bold = false});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: TextStyle(color: Colors.grey[700])),
            Text(
              value,
              style: TextStyle(
                fontWeight: bold ? FontWeight.bold : FontWeight.normal,
                color: valueColor,
                fontSize: bold ? 15 : 14,
              ),
            ),
          ],
        ),
      );
}

class _DiscountCard extends StatelessWidget {
  final OptimizationResult result;
  const _DiscountCard({required this.result});

  @override
  Widget build(BuildContext context) {
    final d = result.appliedDiscount!;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.credit_card, color: Colors.purple),
        title: Text(d.cardName),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (d.perLiterDiscount != null)
              Text('리터당 ${_won.format(d.perLiterDiscount)}원 할인'),
            if (d.percentDiscount != null)
              Text('${d.percentDiscount}% 할인'),
            if (d.monthlyLimitWon != null)
              Text('월 한도 ${_won.format(d.monthlyLimitWon)}원'),
            Text(
              '실제 적용: ${_won.format(result.discountPerLiter)}원/L',
              style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.purple),
            ),
          ],
        ),
      ),
    );
  }
}

class _SavingsCard extends StatelessWidget {
  final double savings;
  const _SavingsCard({required this.savings});

  @override
  Widget build(BuildContext context) {
    final isSaving = savings >= 0;
    return Card(
      color: isSaving
          ? AppTheme.saving.withValues(alpha: 0.1)
          : AppTheme.losing.withValues(alpha: 0.1),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              isSaving ? Icons.trending_down : Icons.trending_up,
              color: isSaving ? AppTheme.saving : AppTheme.losing,
              size: 32,
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isSaving ? '다른 주유소 대비 절약' : '다른 주유소 대비 추가 비용',
                  style: TextStyle(color: Colors.grey[700]),
                ),
                Text(
                  '${_won.format(savings.abs())}원',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: isSaving ? AppTheme.saving : AppTheme.losing,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _StationInfoCard extends StatelessWidget {
  final dynamic station;
  const _StationInfoCard({required this.station});

  @override
  Widget build(BuildContext context) {
    final addr = station.address as String;
    final tel = station.tel as String?;
    final carWash = station.carWashYn as bool?;

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.store),
            title: Text(station.name),
            subtitle: Text(station.brandName),
          ),
          ListTile(
            leading: const Icon(Icons.location_on),
            title: Text(
              addr.isNotEmpty ? addr : '주소 정보 없음',
              style: addr.isEmpty ? TextStyle(color: Colors.grey[400]) : null,
            ),
          ),
          if (tel != null && tel.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.phone),
              title: Text(tel),
              onTap: () => launchUrl(Uri.parse('tel:$tel')),
            ),
          if (carWash != null)
            ListTile(
              leading: Icon(
                Icons.local_car_wash,
                color: carWash ? Colors.blue : Colors.grey[400],
              ),
              title: Text(carWash ? '세차장 있음' : '세차장 없음'),
            ),
        ],
      ),
    );
  }
}
