import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:showcaseview/showcaseview.dart';
import '../models/saved_address.dart';
import '../models/saved_route.dart';
import '../widgets/saved_address_editor_sheet.dart';
import '../widgets/tutorial_skip_bar.dart';
import '../providers/saved_addresses_provider.dart';
import '../providers/saved_routes_provider.dart';
import '../providers/station_provider.dart';
import '../providers/settings_provider.dart';
import '../services/ad_helper.dart';
import '../services/maps_service.dart';
import '../widgets/banner_ad_widget.dart';
import '../widgets/native_ad_list_item.dart';
import '../widgets/station_list_tile.dart';
import '../screens/station_detail_screen.dart';

final _won = NumberFormat('#,###', 'ko_KR');

const int _detourLimitKm = 5;
const String _routeTutorialKey = 'tutorial_route_v1';
const int _routeTotalSteps = 5;
const String _routeTutorialPendingKey = 'tutorial_route_pending';

class RouteScreen extends StatefulWidget {
  const RouteScreen({super.key});

  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> {
  final _originCtrl = TextEditingController();
  final _destCtrl = TextEditingController();
  final _maps = MapsService();

  // 자동완성 관련 — 출발지/도착지 공용
  final _originLayerLink = LayerLink();
  final _destLayerLink = LayerLink();
  final _originAnchorKey = GlobalKey();
  final _destAnchorKey = GlobalKey();
  OverlayEntry? _overlayEntry;
  Timer? _debounce;
  bool _suppressQuery = false;

  /// 현재 자동완성이 어느 필드를 위한 것인지 ('origin' or 'dest')
  String _activeField = 'dest';

  /// 선택된 출발지/도착지 좌표 (null이면 텍스트 geocode 필요)
  LatLng? _originLatLng;
  LatLng? _destLatLng;

  /// 출발지를 현재 위치로 사용 중인지
  bool _useCurrentLocation = true;

  /// 현재 검색 중인 저장된 경로 ID (검색 완료 후 캐시 업데이트용)
  String? _activeRouteId;

  InterstitialAd? _interstitialAd;

  // ─── 튜토리얼 ────────────────────────────────────────────
  final _tutorialStep = ValueNotifier<int>(1);
  final _detourKey = GlobalKey();
  final _fuelChipKey = GlobalKey();
  final _originKey = GlobalKey();
  final _destKey = GlobalKey();
  final _searchBtnKey = GlobalKey();

  /// 홈 튜토리얼에서 연결된 경우 튜토리얼 완료 시 자동으로 홈으로 돌아감
  bool _returnToHomeAfterTutorial = false;

  void _startTutorial() {
    _tutorialStep.value = 1;
    ShowcaseView.get().startShowCase([
      _detourKey,
      _fuelChipKey,
      _originKey,
      _destKey,
      _searchBtnKey,
    ]);
  }

  Future<void> _checkAndStartTutorial() async {
    final prefs = await SharedPreferences.getInstance();
    final pending = prefs.getBool(_routeTutorialPendingKey) ?? false;
    if (pending) {
      // 홈 튜토리얼에서 연결된 경우 → 무조건 시작, 완료 시 자동 복귀
      _returnToHomeAfterTutorial = true;
      await prefs.remove(_routeTutorialPendingKey);
      if (mounted) _startTutorial();
    } else {
      final shown = prefs.getBool(_routeTutorialKey) ?? false;
      if (!shown && mounted) _startTutorial();
    }
  }

  Future<void> _onTutorialFinish() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_routeTutorialKey, true);
    // 홈에서 연결된 경우 자동으로 홈 화면으로 복귀
    if (_returnToHomeAfterTutorial && mounted) {
      _returnToHomeAfterTutorial = false;
      Navigator.pop(context);
    }
  }

  @override
  void initState() {
    super.initState();
    _originCtrl.text = '현재 위치';
    _loadInterstitial();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 300));
      if (mounted) await _checkAndStartTutorial();
    });
  }

  @override
  void dispose() {
    _tutorialStep.dispose();
    _hideSuggestions();
    _debounce?.cancel();
    _interstitialAd?.dispose();
    _originCtrl.dispose();
    _destCtrl.dispose();
    super.dispose();
  }

  // ─── 자동완성 ──────────────────────────────────────────

  void _onOriginQueryChanged(String value) {
    if (_suppressQuery) return;
    // 사용자가 직접 수정한 경우에만 현재 위치 해제
    if (value != '현재 위치') {
      _useCurrentLocation = false;
      _originLatLng = null;
    }
    _activeField = 'origin';
    _onQueryChanged(value);
  }

  void _onDestQueryChanged(String value) {
    if (_suppressQuery) return;
    _destLatLng = null;
    _activeField = 'dest';
    _onQueryChanged(value);
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      _hideSuggestions();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      final results = await _maps.searchPlaces(query);
      if (!mounted) return;
      if (results.isNotEmpty) {
        _showSuggestions(results);
      } else {
        _hideSuggestions();
      }
    });
  }

  void _showSuggestions(List<PlaceSuggestion> suggestions) {
    _overlayEntry?.remove();

    final isOrigin = _activeField == 'origin';
    final anchorKey = isOrigin ? _originAnchorKey : _destAnchorKey;
    final layerLink = isOrigin ? _originLayerLink : _destLayerLink;

    final box = anchorKey.currentContext?.findRenderObject() as RenderBox?;
    final panelHeight = box?.size.height ?? 48.0;
    final panelWidth = box?.size.width ?? 300.0;

    _overlayEntry = OverlayEntry(
      builder: (_) => CompositedTransformFollower(
        link: layerLink,
        showWhenUnlinked: false,
        offset: Offset(0, panelHeight),
        child: Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 8,
            child: SizedBox(
              width: panelWidth,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: EdgeInsets.zero,
                  itemCount: suggestions.length,
                  itemBuilder: (_, i) {
                    final place = suggestions[i];
                    return ListTile(
                      leading: const Icon(Icons.place, size: 20),
                      title: Text(place.name,
                          style: const TextStyle(fontSize: 14)),
                      subtitle: place.address.isNotEmpty
                          ? Text(place.address,
                              style: const TextStyle(fontSize: 12))
                          : null,
                      dense: true,
                      onTap: () => _selectSuggestion(place),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );

    Overlay.of(context).insert(_overlayEntry!);
  }

  void _hideSuggestions() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  void _selectSuggestion(PlaceSuggestion suggestion) {
    final latLng = LatLng(suggestion.lat, suggestion.lng);
    final isOrigin = _activeField == 'origin';

    _suppressQuery = true;
    if (isOrigin) {
      _originCtrl.text = suggestion.name;
    } else {
      _destCtrl.text = suggestion.name;
    }
    _suppressQuery = false;

    // 텍스트 설정 후 상태 확정 (onChanged 비동기 호출 방어)
    if (isOrigin) {
      _originLatLng = latLng;
      _useCurrentLocation = false;
    } else {
      _destLatLng = latLng;
    }

    _hideSuggestions();
    FocusScope.of(context).unfocus();

    // 도착지 선택 시 출발지도 있으면 즉시 검색
    if (!isOrigin && _destCtrl.text.trim().isNotEmpty &&
        (_useCurrentLocation || _originLatLng != null || _originCtrl.text.trim().isNotEmpty)) {
      final stationProv = context.read<StationProvider>();
      final settingsProv = context.read<SettingsProvider>();
      _doSearch(context, stationProv, settingsProv);
    }
  }

  void _resetOriginToCurrentLocation() {
    _suppressQuery = true;
    _originCtrl.text = '현재 위치';
    _suppressQuery = false;
    _useCurrentLocation = true;
    _originLatLng = null;
    _hideSuggestions();
    setState(() {});
  }

  void _swapOriginDest() {
    // Capture current origin (handle "현재 위치" case)
    String newDestText;
    LatLng? newDestLatLng;
    if (_useCurrentLocation) {
      final pos = context.read<StationProvider>().currentPosition;
      newDestText = '현재 위치';
      newDestLatLng =
          pos != null ? LatLng(pos.latitude, pos.longitude) : null;
    } else {
      newDestText = _originCtrl.text;
      newDestLatLng = _originLatLng;
    }

    final newOriginText = _destCtrl.text;
    final newOriginLatLng = _destLatLng;

    _suppressQuery = true;
    _originCtrl.text = newOriginText;
    _destCtrl.text = newDestText;
    _suppressQuery = false;

    _originLatLng = newOriginLatLng;
    _destLatLng = newDestLatLng;
    _useCurrentLocation = false;

    _hideSuggestions();
    setState(() {});
  }

  Future<void> _onAddressChipTapped(
      SavedAddress addr, SavedAddressesProvider addressesProv) async {
    if (!addr.hasAddress) {
      await showSavedAddressEditor(context,
          existing: addr, provider: addressesProv);
      return;
    }

    final result = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.trip_origin),
              title: const Text('출발지로 설정'),
              onTap: () => Navigator.pop(ctx, 'origin'),
            ),
            ListTile(
              leading: const Icon(Icons.place),
              title: const Text('도착지로 설정'),
              onTap: () => Navigator.pop(ctx, 'dest'),
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('수정'),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
          ],
        ),
      ),
    );

    if (!mounted) return;

    if (result == 'origin') {
      _suppressQuery = true;
      _originCtrl.text = addr.name;
      _suppressQuery = false;
      _originLatLng = LatLng(addr.lat!, addr.lng!);
      _useCurrentLocation = false;
      setState(() {});
    } else if (result == 'dest') {
      _suppressQuery = true;
      _destCtrl.text = addr.name;
      _suppressQuery = false;
      _destLatLng = LatLng(addr.lat!, addr.lng!);
      setState(() {});
    } else if (result == 'edit') {
      await showSavedAddressEditor(context,
          existing: addr, provider: addressesProv);
    }
  }

  Future<void> _confirmDeleteAddress(
      SavedAddress addr, SavedAddressesProvider addressesProv) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${addr.name} 삭제'),
        content: const Text('이 주소를 삭제하시겠습니까?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('취소')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('삭제')),
        ],
      ),
    );
    if (confirmed == true) {
      await addressesProv.removeAddress(addr.id);
    }
  }

  // ─── 광고 ──────────────────────────────────────────────

  Future<void> _loadInterstitial() {
    final completer = Completer<void>();
    InterstitialAd.load(
      adUnitId: AdHelper.interstitialAdUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          if (mounted) setState(() => _interstitialAd = ad);
          completer.complete();
        },
        onAdFailedToLoad: (error) {
          debugPrint('[Ad] Interstitial 로드 실패: $error');
          completer.complete();
        },
      ),
    );
    return completer.future;
  }

  Future<void> _showInterstitial() async {
    if (_interstitialAd == null) return;
    final ad = _interstitialAd!;
    _interstitialAd = null;
    final completer = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _loadInterstitial();
        completer.complete();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        ad.dispose();
        _loadInterstitial();
        completer.complete();
      },
    );
    await ad.show();
    await completer.future;
  }

  // ─── 브랜드 / 주유량 다이얼로그 ──────────────────────────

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

  // ─── 저장된 경로 ───────────────────────────────────────

  void _applySavedRoute(SavedRoute route) {
    // 텍스트 설정 전에 상태를 먼저 확정
    final destLatLng = LatLng(route.destLat, route.destLng);
    final LatLng? originLatLng;
    final bool useCurrentLocation;
    if (route.isOriginCurrentLocation) {
      useCurrentLocation = true;
      originLatLng = null;
    } else {
      useCurrentLocation = false;
      originLatLng = LatLng(route.originLat, route.originLng);
    }

    _suppressQuery = true;
    _originCtrl.text = route.originName;
    _destCtrl.text = route.destName;
    _suppressQuery = false;

    // onChanged가 비동기로 호출되더라도 덮어쓰지 않도록 텍스트 설정 후 상태 확정
    _useCurrentLocation = useCurrentLocation;
    _originLatLng = originLatLng;
    _destLatLng = destLatLng;
    _activeRouteId = route.id;

    setState(() {});

    // 당일 캐시가 있으면 바로 표시
    if (route.isCacheToday) {
      final stationProv = context.read<StationProvider>();
      stationProv.setRouteResultsFromCache(
        route.cachedResults!,
        destLatLng,
      );
      return;
    }

    // 캐시 없거나 다른 날짜 → 새로 검색 (광고 포함)
    final stationProv = context.read<StationProvider>();
    final settingsProv = context.read<SettingsProvider>();
    _doSearch(context, stationProv, settingsProv);
  }

  Future<void> _saveCurrentRoute() async {
    if (_destCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('도착지를 입력하세요')),
      );
      return;
    }

    // 도착지 좌표가 없으면 geocode
    if (_destLatLng == null) {
      final latLng = await _maps.geocode(_destCtrl.text.trim());
      if (latLng == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('도착지 주소를 찾을 수 없습니다')),
          );
        }
        return;
      }
      _destLatLng = latLng;
    }

    // 출발지 좌표 결정
    double originLat = 0;
    double originLng = 0;
    String originName = '현재 위치';

    if (_useCurrentLocation) {
      final pos = context.read<StationProvider>().currentPosition;
      if (pos != null) {
        originLat = pos.latitude;
        originLng = pos.longitude;
      }
    } else if (_originLatLng != null) {
      originLat = _originLatLng!.latitude;
      originLng = _originLatLng!.longitude;
      originName = _originCtrl.text.trim();
    } else {
      // geocode origin
      final latLng = await _maps.geocode(_originCtrl.text.trim());
      if (latLng == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('출발지 주소를 찾을 수 없습니다')),
          );
        }
        return;
      }
      _originLatLng = latLng;
      originLat = latLng.latitude;
      originLng = latLng.longitude;
      originName = _originCtrl.text.trim();
    }

    // 현재 검색 결과도 함께 캐시
    final stationProv = context.read<StationProvider>();
    final currentResults = stationProv.routeResults;
    final now = DateTime.now();
    final today =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    final route = SavedRoute(
      originName: originName,
      originLat: originLat,
      originLng: originLng,
      destName: _destCtrl.text.trim(),
      destLat: _destLatLng!.latitude,
      destLng: _destLatLng!.longitude,
      cachedResults: currentResults.isNotEmpty ? currentResults : null,
      cachedDate: currentResults.isNotEmpty ? today : null,
    );

    final savedRoutesProv = context.read<SavedRoutesProvider>();
    await savedRoutesProv.addRoute(route);
    _activeRouteId = route.id;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('경로가 저장되었습니다'), duration: Duration(seconds: 1)),
      );
    }
  }

  // ─── 검색 ──────────────────────────────────────────────

  Future<void> _doSearch(BuildContext context, StationProvider stationProv,
      SettingsProvider settingsProv) async {
    _hideSuggestions();
    if (_destCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('도착지를 입력하세요')),
      );
      return;
    }

    if (!_useCurrentLocation && _originCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('출발지를 입력하세요')),
      );
      return;
    }

    FocusScope.of(context).unfocus();

    // 출발지 좌표 결정
    LatLng? originLatLng;
    debugPrint('[RouteScreen] 검색 시작 — 현재위치 사용: $_useCurrentLocation, 출발지 좌표: $_originLatLng, 출발지 텍스트: "${_originCtrl.text}"');
    if (!_useCurrentLocation) {
      if (_originLatLng != null) {
        originLatLng = _originLatLng;
      } else {
        // geocode origin
        final latLng = await _maps.geocode(_originCtrl.text.trim());
        if (latLng == null) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('출발지 주소를 찾을 수 없습니다')),
            );
          }
          return;
        }
        _originLatLng = latLng;
        originLatLng = latLng;
      }
    }

    await stationProv.searchAlongRoute(
      destinationAddress: _destCtrl.text.trim(),
      settings: settingsProv.settings,
      detourLimitKm: _detourLimitKm,
      originLatLng: originLatLng,
      destLatLng: _destLatLng,
      onRouteObtained: () async {
        await _showInterstitial();
        if (stationProv.routeInfo != null && stationProv.routeInfo!.distanceKm >= 300) {
          await _loadInterstitial();
          await _showInterstitial();
        }
      },
    );

    if (stationProv.routeError != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(stationProv.routeError!)),
      );
    }

    // 검색 성공 시 저장된 경로 캐시 업데이트
    if (_activeRouteId != null &&
        stationProv.routeState == LoadState.success &&
        stationProv.routeResults.isNotEmpty) {
      context
          .read<SavedRoutesProvider>()
          .updateCache(_activeRouteId!, stationProv.routeResults);
    }
  }

  // ─── UI ────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    // ShowCaseWidget이 MediaQuery padding을 소비하므로
    // 여기서 미리 시스템 내비바 높이를 캡처해둡니다.
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

    return ShowCaseWidget(
      onFinish: _onTutorialFinish,
      blurValue: 0,
      onStart: (index, key) {
        _tutorialStep.value = (index ?? 0) + 1;
      },
      globalFloatingActionWidget: (context) => FloatingActionWidget(
        left: 16,
        right: 16,
        bottom: bottomInset + 72,
        child: TutorialSkipBar(
          prefKey: _routeTutorialKey,
          totalSteps: _routeTotalSteps,
          currentStepNotifier: _tutorialStep,
        ),
      ),
      builder: (ctx) {
        return Consumer4<StationProvider, SettingsProvider, SavedRoutesProvider, SavedAddressesProvider>(
          builder: (context, stationProv, settingsProv, savedRoutesProv, savedAddressesProv, _) {
            final state = stationProv.routeState;
            final results = stationProv.routeResults;
            final s = settingsProv.settings;
            // 키보드가 올라와 있을 때는 minimum 패딩을 0으로 — overflow 방지
            final keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;
            final safeBottom = keyboardOpen ? 0.0 : bottomInset;

            final plannedDesc = s.fillByLiters
                ? '${s.plannedLiters.toStringAsFixed(0)}L'
                : '${_won.format(s.plannedAmountWon)}원';

            return Scaffold(
              appBar: AppBar(
                title: const Text('경로 최적 주유소'),
                actions: [
                  // 도움말
                  IconButton(
                    icon: const Icon(Icons.help_outline),
                    tooltip: '도움말',
                    onPressed: _startTutorial,
                  ),
                  if (state != LoadState.idle)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        stationProv.clearRoute();
                        _destCtrl.clear();
                        _destLatLng = null;
                      },
                    ),
                ],
              ),
              body: SafeArea(
                top: false,
                minimum: EdgeInsets.only(bottom: safeBottom),
                child: Column(
                  children: [
                    // 주유량 설정 바
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.5),
                      child: Row(
                        children: [
                          Expanded(
                            child: tutorialCard(
                              key: _detourKey,
                              title: '우회 허용 범위',
                              description: '경로에서 5km 이내로 우회 가능한\n주유소만 탐색해요.\n목적지까지 크게 돌아가지 않아도 되는\n최적의 주유소를 찾아드려요.',
                              child: const Chip(
                                avatar: Icon(Icons.alt_route, size: 16),
                                label: Text('우회 5km', style: TextStyle(fontSize: 12)),
                                visualDensity: VisualDensity.compact,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: tutorialCard(
                              key: _fuelChipKey,
                              title: '연료 · 주유량',
                              description: '탭하면 이번 경로에서\n주유할 양이나 금액을\n조정할 수 있어요.',
                              child: ActionChip(
                                avatar: const Icon(Icons.local_gas_station, size: 16),
                                label: Text(
                                  '${s.preferredFuel.label} · $plannedDesc',
                                  style: const TextStyle(fontSize: 12),
                                ),
                                visualDensity: VisualDensity.compact,
                                onPressed: _editPlannedAmount,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // 출발지 / 도착지 검색 패널
                    _buildSearchPanel(state, stationProv, settingsProv),

                    // 자주 쓰는 주소 칩
                    _buildSavedAddressChips(savedAddressesProv),

                    Expanded(
                      child: _buildBody(context, stationProv, settingsProv, savedRoutesProv, state, results),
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

  Widget _buildSearchPanel(LoadState state, StationProvider stationProv, SettingsProvider settingsProv) {
    final isLoading = state == LoadState.loading;
    final cs = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: const BoxDecoration(
        boxShadow: [BoxShadow(color: Colors.black12, blurRadius: 4)],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 출발지
          tutorialCard(
            key: _originKey,
            title: '출발지',
            description: '기본값은 현재 내 위치입니다.\n다른 장소를 입력하면 자동완성으로\n장소를 선택할 수 있어요.\n📍 아이콘을 누르면 현재 위치로 돌아와요.',
            child: CompositedTransformTarget(
              key: _originAnchorKey,
              link: _originLayerLink,
              child: Row(
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: cs.primary,
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: Text('출', style: TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        controller: _originCtrl,
                        onChanged: _onOriginQueryChanged,
                        style: TextStyle(
                          fontSize: 14,
                          color: _useCurrentLocation ? cs.primary : null,
                        ),
                        decoration: InputDecoration(
                          hintText: '출발지 입력',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                          suffixIcon: !_useCurrentLocation
                              ? IconButton(
                                  icon: const Icon(Icons.my_location, size: 18),
                                  tooltip: '현재 위치로',
                                  onPressed: _resetOriginToCurrentLocation,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                )
                              : const Icon(Icons.my_location, size: 18),
                        ),
                        onSubmitted: (_) {},
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          // 교환 버튼
          Row(
            children: [
              const SizedBox(width: 20),
              SizedBox(
                width: 28,
                height: 28,
                child: IconButton(
                  icon: const Icon(Icons.swap_vert, size: 18),
                  tooltip: '출발지/도착지 교환',
                  onPressed: _swapOriginDest,
                  padding: EdgeInsets.zero,
                  constraints:
                      const BoxConstraints(minWidth: 28, minHeight: 28),
                ),
              ),
            ],
          ),
          // 도착지 + 검색 버튼
          tutorialCard(
            key: _destKey,
            title: '도착지',
            description: '가고자 하는 목적지를 입력하세요.\n2글자 이상 입력하면\n자동완성 목록이 나타나요.\n목록에서 선택하면 자동으로 검색 시작!',
            child: CompositedTransformTarget(
              key: _destAnchorKey,
              link: _destLayerLink,
              child: Row(
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: Colors.red.shade600,
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: Text('도', style: TextStyle(fontSize: 10, color: Colors.white, fontWeight: FontWeight.bold)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 40,
                      child: TextField(
                        controller: _destCtrl,
                        onChanged: _onDestQueryChanged,
                        style: const TextStyle(fontSize: 14),
                        decoration: InputDecoration(
                          hintText: '도착지 입력',
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        ),
                        onSubmitted: (_) {
                          _hideSuggestions();
                          _doSearch(context, stationProv, settingsProv);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  tutorialCard(
                    key: _searchBtnKey,
                    title: '경로 탐색 검색',
                    description: '출발지 → 도착지 경로를 계산하고\n경로 상에서 들르기 좋은\n최적의 주유소를 찾아드려요!\n결과에서 [경로 저장]을 누르면\n자주 쓰는 경로를 저장해\n다음에 빠르게 재검색 가능해요.',
                    child: SizedBox(
                      height: 40,
                      child: FilledButton.icon(
                        onPressed: isLoading
                            ? null
                            : () {
                                _hideSuggestions();
                                _doSearch(context, stationProv, settingsProv);
                              },
                        icon: isLoading
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Icon(Icons.search, size: 18),
                        label: const Text('검색'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSavedAddressChips(SavedAddressesProvider addressesProv) {
    final addresses = addressesProv.addresses;
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        itemCount: addresses.length + 1, // +1 for "추가" chip
        separatorBuilder: (_, index) => const SizedBox(width: 6),
        itemBuilder: (ctx, i) {
          if (i == addresses.length) {
            return ActionChip(
              avatar: const Icon(Icons.add, size: 15),
              label: const Text('추가', style: TextStyle(fontSize: 12)),
              visualDensity: VisualDensity.compact,
              onPressed: () => showSavedAddressEditor(context,
                  provider: addressesProv),
            );
          }
          final addr = addresses[i];
          final icon = addr.id == SavedAddress.homeId
              ? Icons.home_outlined
              : addr.id == SavedAddress.workId
                  ? Icons.work_outline
                  : Icons.place_outlined;

          return InputChip(
            avatar: Icon(icon, size: 15),
            label: Text(addr.name, style: const TextStyle(fontSize: 12)),
            visualDensity: VisualDensity.compact,
            selected: addr.hasAddress,
            selectedColor: cs.primaryContainer,
            showCheckmark: false,
            onPressed: () => _onAddressChipTapped(addr, addressesProv),
            onDeleted: addr.isDefault
                ? null
                : () => _confirmDeleteAddress(addr, addressesProv),
            deleteIcon: addr.isDefault
                ? null
                : const Icon(Icons.close, size: 13),
          );
        },
      ),
    );
  }

  /// 세로 공간이 부족해도(검색 직후 키보드가 내려가는 프레임, 작은 화면,
  /// 가로 모드 등) 오버플로우가 발생하지 않도록 중앙 정렬 콘텐츠를 감싼다.
  /// 공간이 충분하면 평소처럼 정중앙에 배치되고, 부족하면 넘치는 대신
  /// 스크롤 영역으로 처리되어 노란/검정 오버플로우 줄무늬가 뜨지 않는다.
  Widget _fitCentered(BoxConstraints constraints, Widget child) {
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: constraints.maxHeight),
        child: Center(child: child),
      ),
    );
  }

  Widget _buildBody(BuildContext context, StationProvider stationProv,
      SettingsProvider settingsProv, SavedRoutesProvider savedRoutesProv,
      LoadState state, List results) {
    if (state == LoadState.idle) {
      return _buildIdleBody(savedRoutesProv);
    }

    if (state == LoadState.loading) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 120;
          return _fitCentered(
            constraints,
            Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const CircularProgressIndicator(),
                SizedBox(height: compact ? 8.0 : 16.0),
                if (!compact)
                  const Text('경로 상 주유소를 탐색 중...'),
              ],
            ),
          );
        },
      );
    }

    if (state == LoadState.error) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 120;
          return _fitCentered(
            constraints,
            Padding(
              padding: EdgeInsets.all(compact ? 12.0 : 24.0),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline,
                      size: compact ? 32.0 : 48.0, color: Colors.red),
                  SizedBox(height: compact ? 4.0 : 8.0),
                  Text(
                    stationProv.routeError ?? '오류가 발생했습니다.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        color: Colors.red,
                        fontSize: compact ? 12.0 : 14.0),
                  ),
                ],
              ),
            ),
          );
        },
      );
    }

    if (results.isEmpty) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 120;
          return _fitCentered(
            constraints,
            Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.search_off,
                    size: compact ? 32.0 : 48.0, color: Colors.grey),
                SizedBox(height: compact ? 4.0 : 8.0),
                Text(
                  '우회 ${_detourLimitKm}km 내 주유소가 없습니다.',
                  style: TextStyle(
                      color: Colors.grey,
                      fontSize: compact ? 12.0 : 14.0),
                ),
              ],
            ),
          );
        },
      );
    }

    return Column(
      children: [
        // 경로 저장 버튼
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Text(
                '${results.length}개 주유소',
                style: TextStyle(fontSize: 13, color: Colors.grey[600]),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _saveCurrentRoute,
                icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                label: const Text('경로 저장', style: TextStyle(fontSize: 13)),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: adInterleavedCount(results.length),
            itemBuilder: (_, i) {
              if (isAdSlot(i)) return const NativeAdListItem();
              final si = stationIndexOf(i);
              if (si >= results.length) return const SizedBox.shrink();
              return StationListTile(
                result: results[si],
                rank: si + 1,
                isRouteMode: true,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => StationDetailScreen(
                      result: results[si],
                      isRouteMode: true,
                      destination: stationProv.destination,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildIdleBody(SavedRoutesProvider savedRoutesProv) {
    final savedRoutes = savedRoutesProv.routes;

    if (savedRoutes.isEmpty) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 160;
          return _fitCentered(
            constraints,
            Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.route,
                    size: compact ? 40.0 : 64.0,
                    color: Colors.grey[400]),
                SizedBox(height: compact ? 8.0 : 16.0),
                Text(
                  '출발지와 도착지를 입력하면\n경로 상 최적 주유소를 찾아드립니다.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.grey[600],
                    fontSize: compact ? 12.0 : 15.0,
                  ),
                ),
              ],
            ),
          );
        },
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            '저장된 경로',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: Colors.grey[700],
            ),
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            itemCount: savedRoutes.length,
            itemBuilder: (_, i) {
              final route = savedRoutes[i];
              return Dismissible(
                key: Key(route.id),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.only(right: 16),
                  color: Colors.red,
                  child: const Icon(Icons.delete, color: Colors.white),
                ),
                onDismissed: (_) {
                  savedRoutesProv.removeRoute(route.id);
                },
                child: Card(
                  margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                  child: ListTile(
                    leading: Icon(Icons.route, color: Theme.of(context).colorScheme.primary),
                    title: Text(
                      route.destName,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      route.originName,
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: const Icon(Icons.chevron_right, size: 20),
                    dense: true,
                    onTap: () => _applySavedRoute(route),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
