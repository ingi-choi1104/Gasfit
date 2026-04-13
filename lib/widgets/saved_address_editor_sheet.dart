import 'dart:async';
import 'package:flutter/material.dart';
import '../models/saved_address.dart';
import '../providers/saved_addresses_provider.dart';
import '../services/maps_service.dart';

/// Opens a modal bottom sheet to add or edit a saved address.
/// Returns true if saved, false/null otherwise.
Future<bool?> showSavedAddressEditor(
  BuildContext context, {
  SavedAddress? existing,
  required SavedAddressesProvider provider,
}) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => _SavedAddressEditorSheet(
      existing: existing,
      provider: provider,
    ),
  );
}

class _SavedAddressEditorSheet extends StatefulWidget {
  final SavedAddress? existing;
  final SavedAddressesProvider provider;

  const _SavedAddressEditorSheet({this.existing, required this.provider});

  @override
  State<_SavedAddressEditorSheet> createState() =>
      _SavedAddressEditorSheetState();
}

class _SavedAddressEditorSheetState extends State<_SavedAddressEditorSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _addressCtrl;
  final _maps = MapsService();
  Timer? _debounce;

  List<PlaceSuggestion> _suggestions = [];
  double? _lat;
  double? _lng;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _addressCtrl =
        TextEditingController(text: widget.existing?.address ?? '');
    _lat = widget.existing?.lat;
    _lng = widget.existing?.lng;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  void _onAddressChanged(String value) {
    setState(() {
      _lat = null;
      _lng = null;
      _suggestions = [];
    });
    _debounce?.cancel();
    if (value.trim().length < 2) return;
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      final results = await _maps.searchPlaces(value.trim());
      if (mounted) setState(() => _suggestions = results);
    });
  }

  void _selectSuggestion(PlaceSuggestion s) {
    final text = s.address.isNotEmpty ? s.address : s.name;
    _addressCtrl.text = text;
    _lat = s.lat;
    _lng = s.lng;
    setState(() => _suggestions = []);
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    final address = _addressCtrl.text.trim();

    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('이름을 입력하세요')));
      return;
    }
    if (address.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('주소를 입력하세요')));
      return;
    }

    setState(() => _saving = true);

    // If lat/lng not resolved via suggestion, try geocode
    if (_lat == null || _lng == null) {
      final latLng = await _maps.geocode(address);
      if (!mounted) return;
      if (latLng == null) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('주소를 찾을 수 없습니다')));
        return;
      }
      _lat = latLng.latitude;
      _lng = latLng.longitude;
    }

    if (widget.existing != null) {
      await widget.provider.saveAddress(widget.existing!.copyWith(
        name: widget.existing!.isDefault ? null : name,
        address: address,
        lat: _lat,
        lng: _lng,
      ));
    } else {
      await widget.provider
          .addNew(name: name, address: address, lat: _lat!, lng: _lng!);
    }

    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isDefault = widget.existing?.isDefault ?? false;
    final insets = MediaQuery.of(context).viewInsets;

    return SingleChildScrollView(
      physics: const ClampingScrollPhysics(),
      child: Padding(
        padding: EdgeInsets.only(bottom: insets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
          // Handle bar
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey[400],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 16),
          // Title
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              widget.existing == null ? '자주 쓰는 주소 추가' : '주소 수정',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(height: 16),
          // Name field
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _nameCtrl,
              readOnly: isDefault,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                labelText: '이름',
                hintText: '예: 헬스장, 단골카페',
                prefixIcon: const Icon(Icons.label_outline),
                suffixIcon: isDefault
                    ? const Tooltip(
                        message: '기본 항목은 이름 변경 불가',
                        child: Icon(Icons.lock_outline, size: 18),
                      )
                    : null,
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Address field
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _addressCtrl,
              onChanged: _onAddressChanged,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _save(),
              decoration: const InputDecoration(
                labelText: '주소',
                hintText: '주소를 검색하세요',
                prefixIcon: Icon(Icons.location_on_outlined),
              ),
            ),
          ),
          // Autocomplete suggestions
          if (_suggestions.isNotEmpty)
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 200),
              child: ListView.builder(
                shrinkWrap: true,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                itemCount: _suggestions.length,
                itemBuilder: (_, i) {
                  final s = _suggestions[i];
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.place, size: 18),
                    title:
                        Text(s.name, style: const TextStyle(fontSize: 14)),
                    subtitle: s.address.isNotEmpty
                        ? Text(s.address,
                            style: const TextStyle(fontSize: 12))
                        : null,
                    onTap: () => _selectSuggestion(s),
                  );
                },
              ),
            ),
          const SizedBox(height: 16),
          // Action buttons
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: const Text('취소'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('저장'),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
        ),
      ),
    );
  }
}
