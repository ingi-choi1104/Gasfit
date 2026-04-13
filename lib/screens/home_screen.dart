import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';
import '../providers/station_provider.dart';
import '../providers/settings_provider.dart';
import '../services/location_service.dart';
import '../theme/app_theme.dart';
import '../widgets/station_list_tile.dart';
import '../widgets/banner_ad_widget.dart';
import '../widgets/native_ad_list_item.dart';
import '../widgets/tutorial_skip_bar.dart';
import '../screens/station_detail_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/route_screen.dart';
import '../screens/favorites_screen.dart';
import '../utils/calculator.dart';

final _won = NumberFormat('#,###', 'ko_KR');
final _dec = NumberFormat('#,###.##', 'ko_KR');

const String _tutorialPrefKey = 'tutorial_home_v1';
const int _homeTotalSteps = 6;
const String _settingsTutorialPendingKey = 'tutorial_settings_pending';
const String _routeTutorialPendingKey = 'tutorial_route_pending';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _showMap = false;
  bool _searching = false;
  bool _initialLoadDone = false;
  SettingsProvider? _settingsProv;
  StreamSubscription<Position>? _positionSub;

  // ─── 튜토리얼 ────────────────────────────────────────────
  final _tutorialStep = ValueNotifier<int>(1);
  final _sortKey = GlobalKey();
  final _fuelChipKey = GlobalKey();
  final _mapToggleKey = GlobalKey();
  final _favKey = GlobalKey();
  final _settingsKey = GlobalKey();
  final _routeKey = GlobalKey();
  /// Phase 1 (설정 전) 진행 중 여부 — Phase 2는 경로 단계
  bool _tutorialPhase1Active = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _settingsProv = context.read<SettingsProvider>();
      _settingsProv!.addListener(_onSettingsChanged);
      await _initialSearch();
      _positionSub = LocationService.positionStream().listen(_onPositionUpdate);
      // 첫 실행 시 튜토리얼 자동 시작
      await Future.delayed(const Duration(milliseconds: 400));
      if (mounted) await _checkAndStartTutorial();
    });
  }

  @override
  void dispose() {
    _tutorialStep.dispose();
    _positionSub?.cancel();
    _settingsProv?.removeListener(_onSettingsChanged);
    super.dispose();
  }

  // ─── 튜토리얼 ─────────────────────────────────────────────

  Future<void> _checkAndStartTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    final shown = prefs.getBool(_tutorialPrefKey) ?? false;
    if (!shown && mounted) _startTutorial();
  }

  /// Phase 1: 정렬·연료·지도·즐겨찾기·경로탐색 (5단계)
  /// Phase 2: 설정 버튼 (6단계) — 경로 화면에서 돌아온 뒤 자동 시작
  void _startTutorial() {
    _tutorialPhase1Active = true;
    _tutorialStep.value = 1;
    ShowcaseView.get().startShowCase([
      _sortKey,
      _fuelChipKey,
      _mapToggleKey,
      _favKey,
      _routeKey,
    ]);
  }

  void _startSettingsTutorialStep() {
    _tutorialStep.value = _homeTotalSteps;
    ShowcaseView.get().startShowCase([_settingsKey]);
  }

  Future<void> _onTutorialFinish() async {
    if (_tutorialPhase1Active) {
      // Phase 1 완료 → 경로 탐색 화면으로 이동
      _tutorialPhase1Active = false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_routeTutorialPendingKey, true);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const RouteScreen()),
      );
      // 경로 화면에서 돌아온 뒤 설정 단계 시작
      if (!mounted) return;
      await Future.delayed(const Duration(milliseconds: 400));
      _startSettingsTutorialStep();
    } else {
      // Phase 2 (설정 단계) 완료 → 설정 화면 이동 후 전체 완료
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_settingsTutorialPendingKey, true);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const SettingsScreen()),
      );
      if (!mounted) return;
      final prefs2 = await SharedPreferences.getInstance();
      await prefs2.setBool(_tutorialPrefKey, true);
    }
  }

  // ─── 위치 / 검색 ──────────────────────────────────────────

  void _onPositionUpdate(Position pos) {
    if (!mounted) return;
    final stationProv = context.read<StationProvider>();
    if (stationProv.needsRefetch(pos)) {
      stationProv.updateCurrentPosition(pos);
      _doSearch();
    }
  }

  void _onSettingsChanged() {
    if (!_initialLoadDone) return;
    _doSearch();
  }

  Future<void> _initialSearch() async {
    final settingsProv = context.read<SettingsProvider>();
    final stationProv = context.read<StationProvider>();
    if (!settingsProv.loaded) await settingsProv.load();
    await stationProv.refreshLocation();
    await _doSearch();
    _initialLoadDone = true;
  }

  Future<void> _doSearch() async {
    if (_searching) return;
    setState(() => _searching = true);
    final stationProv = context.read<StationProvider>();
    final settingsProv = context.read<SettingsProvider>();
    await stationProv.searchNearby(settingsProv.settings);
    if (mounted) setState(() => _searching = false);
  }

  Future<void> _editPlannedAmount() async {
    final settingsProv = context.read<SettingsProvider>();
    final s = settingsProv.settings;
    bool byLiters = s.fillByLiters;
    final ctrl = TextEditingController(
      text: byLiters
          ? s.plannedLiters.toStringAsFixed(1)
          : s.plannedAmountWon.toStringAsFixed(0),
    );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('주유량 설정'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('리터(L)')),
                  ButtonSegment(value: false, label: Text('금액(원)')),
                ],
                selected: {byLiters},
                onSelectionChanged: (v) {
                  setDlgState(() {
                    byLiters = v.first;
                    ctrl.text = byLiters
                        ? s.plannedLiters.toStringAsFixed(1)
                        : s.plannedAmountWon.toStringAsFixed(0);
                  });
                },
              ),
              const SizedBox(height: 16),
              TextField(
                controller: ctrl,
                autofocus: true,
                keyboardType: byLiters
                    ? const TextInputType.numberWithOptions(decimal: true)
                    : TextInputType.number,
                inputFormatters: byLiters
                    ? []
                    : [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  suffixText: byLiters ? 'L' : '원',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('취소'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('저장'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;
    final v = double.tryParse(ctrl.text);
    if (v == null || v <= 0) return;
    await settingsProv.updatePlannedAmount(
      fillByLiters: byLiters,
      liters: byLiters ? v : null,
      amountWon: byLiters ? null : v,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ShowCaseWidget(
      onFinish: _onTutorialFinish,
      blurValue: 2,
      onStart: (index, key) {
        // Phase 1: 1~5단계, Phase 2: 항상 마지막(6번째) 단계로 표시
        _tutorialStep.value = _tutorialPhase1Active
            ? (index ?? 0) + 1
            : _homeTotalSteps;
      },
      globalFloatingActionWidget: (_) => FloatingActionWidget(
        left: 16,
        right: 16,
        bottom: 72,
        child: TutorialSkipBar(
          prefKey: _tutorialPrefKey,
          totalSteps: _homeTotalSteps,
          currentStepNotifier: _tutorialStep,
        ),
      ),
      builder: (ctx) {
        return Consumer2<StationProvider, SettingsProvider>(
          builder: (context, stationProv, settingsProv, _) {
            final state = stationProv.nearbyState;
            final results = stationProv.nearbyResults;
            final s = settingsProv.settings;

            return Scaffold(
              appBar: AppBar(
                title: const Text('주유핏'),
                actions: [
                  // 도움말
                  IconButton(
                    icon: const Icon(Icons.help_outline),
                    tooltip: '도움말',
                    onPressed: _startTutorial,
                  ),
                  // 지도/리스트 전환
                  tutorialCard(
                    key: _mapToggleKey,
                    title: '지도 / 목록 전환',
                    description: '지도에서 주유소 위치를 한눈에 확인하거나\n목록으로 순위를 비교할 수 있어요.',
                    child: IconButton(
                      icon: Icon(_showMap ? Icons.list : Icons.map),
                      onPressed: () => setState(() => _showMap = !_showMap),
                      tooltip: _showMap ? '목록 보기' : '지도 보기',
                    ),
                  ),
                  // 즐겨찾기
                  tutorialCard(
                    key: _favKey,
                    title: '즐겨찾기',
                    description: '자주 가는 주유소를 즐겨찾기에 추가하면\n빠르게 찾아볼 수 있어요.',
                    child: IconButton(
                      icon: const Icon(Icons.star),
                      tooltip: '즐겨찾기',
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const FavoritesScreen()),
                      ),
                    ),
                  ),
                  // 설정
                  tutorialCard(
                    key: _settingsKey,
                    title: '마지막! 설정 화면',
                    description: '차량 연비·연료 종류·네비 앱·\n카드 할인 등 내 스타일에 맞게\n설정할 수 있어요.\n\n이 안내를 닫으면 설정 화면으로\n자동으로 이동합니다.',
                    disableDefaultTargetGestures: true,
                    child: IconButton(
                      icon: const Icon(Icons.settings),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const SettingsScreen()),
                      ),
                    ),
                  ),
                ],
              ),
              body: SafeArea(
                top: false,
                child: Column(
                  children: [
                    // 상단 옵션 바
                    _OptionsBar(
                      fuelLabel: s.preferredFuel.label,
                      plannedDesc: s.fillByLiters
                          ? '${s.plannedLiters.toStringAsFixed(0)}L'
                          : '${_won.format(s.plannedAmountWon)}원',
                      sortMode: stationProv.nearbySortMode,
                      onSortChanged: stationProv.setNearbySortMode,
                      onSearch: _doSearch,
                      onPlannedTap: _editPlannedAmount,
                      isLoading: state == LoadState.loading,
                      sortKey: _sortKey,
                      fuelChipKey: _fuelChipKey,
                    ),

                    // 결과 요약 배너
                    if (results.isNotEmpty)
                      _SummaryBanner(results: results, settings: s),

                    // 본문
                    Expanded(
                      child: _buildBody(
                          context, stationProv, state, results),
                    ),

                    // 경로 탐색 버튼
                    tutorialCard(
                      key: _routeKey,
                      title: '경로 탐색',
                      description: '목적지까지 가는 길에 들를 수 있는\n최적의 주유소를 찾아드려요!\n\n이 안내를 닫으면 경로 탐색 화면이\n자동으로 열리며 상세 가이드가\n계속됩니다.',
                      disableDefaultTargetGestures: true,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 8),
                        child: SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const RouteScreen()),
                            ),
                            icon: const Icon(Icons.route),
                            label: const Text('경로 탐색'),
                          ),
                        ),
                      ),
                    ),

                    // 배너 광고
                    const BannerAdWidget(),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildBody(BuildContext context, StationProvider prov,
      LoadState state, List<OptimizationResult> results) {
    if (state == LoadState.loading) {
      return const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('주유소 정보를 불러오는 중...'),
          ],
        ),
      );
    }

    if (state == LoadState.error) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: Colors.red),
              const SizedBox(height: 16),
              Text(
                prov.nearbyError ?? '오류가 발생했습니다.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.red),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _doSearch,
                icon: const Icon(Icons.refresh),
                label: const Text('다시 시도'),
              ),
            ],
          ),
        ),
      );
    }

    if (results.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off, size: 64, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              '반경 5km 내 주유소가 없습니다.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.grey[600]),
            ),
          ],
        ),
      );
    }

    if (_showMap && prov.currentPosition != null) {
      return _MapWithList(
        results: results,
        currentLat: prov.currentPosition!.latitude,
        currentLng: prov.currentPosition!.longitude,
        onStationTap: (r) => _openDetail(context, r),
        onMapCreated: null,
      );
    }

    return RefreshIndicator(
      onRefresh: _doSearch,
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        itemCount: adInterleavedCount(results.length),
        itemBuilder: (_, i) {
          if (isAdSlot(i)) return const NativeAdListItem();
          final si = stationIndexOf(i);
          if (si >= results.length) return const SizedBox.shrink();
          return StationListTile(
            result: results[si],
            rank: si + 1,
            onTap: () => _openDetail(context, results[si]),
          );
        },
      ),
    );
  }

  void _openDetail(BuildContext context, OptimizationResult r) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => StationDetailScreen(result: r)),
    );
  }
}

class _OptionsBar extends StatelessWidget {
  final String fuelLabel;
  final String plannedDesc;
  final NearbySortMode sortMode;
  final ValueChanged<NearbySortMode> onSortChanged;
  final VoidCallback onSearch;
  final VoidCallback onPlannedTap;
  final bool isLoading;
  final GlobalKey? sortKey;
  final GlobalKey? fuelChipKey;

  const _OptionsBar({
    required this.fuelLabel,
    required this.plannedDesc,
    required this.sortMode,
    required this.onSortChanged,
    required this.onSearch,
    required this.onPlannedTap,
    required this.isLoading,
    this.sortKey,
    this.fuelChipKey,
  });

  @override
  Widget build(BuildContext context) {
    final segBtn = SegmentedButton<NearbySortMode>(
      segments: const [
        ButtonSegment(
          value: NearbySortMode.optimal,
          label: Text('최적화', style: TextStyle(fontSize: 11)),
        ),
        ButtonSegment(
          value: NearbySortMode.lowestPrice,
          label: Text('최저가', style: TextStyle(fontSize: 11)),
        ),
      ],
      selected: {sortMode},
      onSelectionChanged: (v) => onSortChanged(v.first),
      style: const ButtonStyle(
        visualDensity: VisualDensity.compact,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );

    final chip = ActionChip(
      avatar: const Icon(Icons.local_gas_station, size: 16),
      label: Text(
        '$fuelLabel · $plannedDesc',
        style: const TextStyle(fontSize: 12),
        overflow: TextOverflow.ellipsis,
      ),
      visualDensity: VisualDensity.compact,
      onPressed: onPlannedTap,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Theme.of(context)
          .colorScheme
          .surfaceContainerHighest
          .withValues(alpha: 0.5),
      child: Row(
        children: [
          sortKey != null
              ? tutorialCard(
                  key: sortKey!,
                  title: '정렬 방식',
                  description: '• 최적화: 거리와 가격을 종합 고려해\n  가장 유리한 주유소를 추천해요.\n• 최저가: 리터당 가격이 저렴한\n  순서로 정렬합니다.',
                  child: segBtn,
                )
              : segBtn,
          const SizedBox(width: 8),
          Flexible(
            child: fuelChipKey != null
                ? tutorialCard(
                    key: fuelChipKey!,
                    title: '연료 · 주유량 설정',
                    description: '탭하면 연료 종류(휘발유/경유/LPG)와\n주유할 양(리터 또는 금액)을\n빠르게 변경할 수 있어요.\n이 설정이 주유소 순위에 반영됩니다.',
                    child: chip,
                  )
                : chip,
          ),
          const SizedBox(width: 4),
          IconButton(
            icon: isLoading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed: isLoading ? null : onSearch,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}

class _SummaryBanner extends StatelessWidget {
  final List<OptimizationResult> results;
  final dynamic settings;

  const _SummaryBanner({required this.results, required this.settings});

  @override
  Widget build(BuildContext context) {
    final best = results.first;
    final amountMode = best.isAmountMode;

    final badgeText = amountMode
        ? (best.extraLiters != null && best.extraLiters! > 0.01
            ? '최대 +${_dec.format(best.extraLiters!)}L 더'
            : null)
        : (best.savingsWon != null && best.savingsWon! > 0
            ? '최대 ${_won.format(best.savingsWon!)}원 절약'
            : null);

    final subText = amountMode
        ? '${_dec.format(best.liters)}L 주유 가능 · 총 ${results.length}개 발견'
        : '총 비용 ${_won.format(best.totalCostWon)}원 · 총 ${results.length}개 발견';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: AppTheme.bestValue.withValues(alpha: 0.1),
      child: Row(
        children: [
          const Icon(Icons.emoji_events, color: AppTheme.bestValue, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '최적: ${best.station.name}',
                  style: const TextStyle(
                      fontWeight: FontWeight.bold, fontSize: 13),
                ),
                Text(
                  subText,
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ),
          ),
          if (badgeText != null)
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.saving,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                badgeText,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}

class _MapWithList extends StatelessWidget {
  final List<OptimizationResult> results;
  final double currentLat;
  final double currentLng;
  final Function(OptimizationResult) onStationTap;
  final VoidCallback? onMapCreated;

  const _MapWithList({
    required this.results,
    required this.currentLat,
    required this.currentLng,
    required this.onStationTap,
    this.onMapCreated,
  });

  @override
  Widget build(BuildContext context) {
    final markers = results.asMap().entries.map((e) {
      final r = e.value;
      final s = r.station;
      Color pinColor;
      if (e.key == 0) {
        pinColor = Colors.green;
      } else if (e.key <= 2) {
        pinColor = Colors.orange;
      } else {
        pinColor = Colors.red;
      }
      return Marker(
        point: LatLng(s.latitude, s.longitude),
        width: 44,
        height: 56,
        child: GestureDetector(
          onTap: () => onStationTap(r),
          child: Column(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: pinColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${e.key + 1}위',
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold),
                ),
              ),
              Icon(Icons.location_pin, color: pinColor, size: 28),
            ],
          ),
        ),
      );
    }).toList();

    return FlutterMap(
      options: MapOptions(
        initialCenter: LatLng(currentLat, currentLng),
        initialZoom: 13,
      ),
      children: [
        TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.gasfit.app',
        ),
        MarkerLayer(markers: markers),
        MarkerLayer(markers: [
          Marker(
            point: LatLng(currentLat, currentLng),
            width: 20,
            height: 20,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.blue,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ]),
        const SimpleAttributionWidget(
          source: Text('© OpenStreetMap contributors'),
        ),
      ],
    );
  }
}
