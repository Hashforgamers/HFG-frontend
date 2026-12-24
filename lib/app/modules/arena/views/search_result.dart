import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:location/location.dart' as loc;
import 'package:url_launcher/url_launcher.dart';

import 'package:hash/app/modules/arena/controllers/cafe_controller.dart';
import 'package:hash/app/modules/arena/utils/arena_games_extractor.dart';
import 'package:hash/app/modules/arena/utils/cafe_open_state.dart';
import 'package:hash/app/modules/arena/utils/open_cafe.dart';
import 'package:hash/app/modules/arena/views/search_result/cafe_search_skeleton.dart';
import 'package:hash/app/modules/arena/views/search_result/search_result_card.dart';
import 'package:hash/app/modules/arena/views/search_result/search_result_empty_state.dart';
import 'package:hash/app/modules/arena/views/search_result/search_result_filters.dart';
import 'package:hash/app/modules/arena/views/search_result/search_result_header.dart';
import 'package:hash/app/modules/arena/views/search_result/search_result_search_bar.dart';
import 'package:hash/core/repositories/remote/remote_repo_interface.dart';
import 'package:hash/core/service/fb_events_service.dart';
import 'package:hash/core/service/location_permission_service.dart';
import 'package:hash/core/service/segment_sdk_service.dart';
import 'package:hash/core/service_locator.dart';

class SearchResult extends StatefulWidget {
  final String? searchQuery;
  final String? location;

  const SearchResult({super.key, this.searchQuery, this.location});

  @override
  State<SearchResult> createState() => _SearchResultState();
}

class _SearchResultState extends State<SearchResult> {
  // Controllers
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _searchFocusNode = FocusNode();
  late final CybercafesController _cafeController;
  final SegmentSdkService _segmentService = locator<SegmentSdkService>();
  final FbEventsService _fbEventsService = locator<FbEventsService>();
  final LocationPermissionService _locationPermissionService =
      locator<LocationPermissionService>();

  // State
  bool _isSearching = false;
  bool _isSearchFocused = false;
  String _currentQuery = '';
  Timer? _debounce;
  Worker? _cafesWorker;
  List<Map<String, dynamic>> _visibleResults = [];

  // Filters
  String _selectedFilter = 'All';
  final List<String> _filters = ['All', 'Gaming', 'Cafe', 'Nearby', 'Open Now'];

  // Location for distance
  late final loc.Location _loc = _locationPermissionService.location;
  bool _hasLocationPermission = false;
  double? _userLat, _userLng;
  static const _avgCitySpeedKmph = 25;

  // distance cache (id/hash -> km)
  final Map<String, double> _distanceKm = {};

  final List<String> _fallbackImages = const [
    'https://next-level.gg/assets/cafes/11.jpg',
    'https://sm.ign.com/ign_in/screenshot/default/mobile-gaming-3_gsmk.jpg',
    'https://media.assettype.com/afkgaming/2024-04/e11d1515-bb0d-48a5-9ad9-1ddfdef286ef/Untitled_design_117_.png',
    'https://i.ytimg.com/vi/3ZPtQAKKado/maxresdefault.jpg',
    'https://pvplayer.com/wp-content/uploads/2024/04/kafejka-gamingowa.jpg',
  ];

  @override
  void initState() {
    super.initState();
    _cafeController = Get.put(
      CybercafesController(remoteRepo: locator<RemoteRepoInterface>()),
    );

    _searchController.text = widget.searchQuery ?? '';
    _currentQuery = widget.searchQuery ?? '';
    _searchFocusNode.addListener(() {
      if (!mounted) return;
      setState(() => _isSearchFocused = _searchFocusNode.hasFocus);
    });
    _scrollController.addListener(_onScroll);
    _cafesWorker = ever(_cafeController.cybercafes, (_) => _recomputeResults());

    _initLocation();
    _loadCafes(forceRefresh: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final city = (widget.location ?? '').trim();
      unawaited(
        _segmentService.onCustomEvent('Nearby Cafes Viewed', {
          'city': city.isEmpty ? 'unknown' : city,
        }),
      );
      unawaited(
        _fbEventsService.onNearbyCafesViewed(
          city: city.isEmpty ? 'unknown' : city,
        ),
      );
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _cafesWorker?.dispose();
    _scrollController.removeListener(_onScroll);
    _searchFocusNode.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _initLocation() async {
    try {
      final service = await _locationPermissionService.ensureServiceEnabled();
      if (!service) return;

      final perm = await _locationPermissionService.ensurePermission();
      if (perm != loc.PermissionStatus.granted &&
          perm != loc.PermissionStatus.grantedLimited) {
        return;
      }

      final ld = await _loc.getLocation();
      if (!mounted) return;
      setState(() {
        _hasLocationPermission = (ld.latitude != null && ld.longitude != null);
        _userLat = ld.latitude;
        _userLng = ld.longitude;
      });
      _recomputeResults();
    } catch (_) {
      // ignore and proceed without distances
    }
  }

  Future<void> _loadCafes({bool forceRefresh = false}) async {
    setState(() => _isSearching = true);

    try {
      // If you have a server-side search endpoint, call it here with _currentQuery
      // await _cafeController.searchCybercafes(query: _currentQuery);
      // else:
      await _cafeController.fetchCybercafes(forceRefresh: forceRefresh);
      _recomputeResults();
    } finally {
      if (mounted) {
        setState(() => _isSearching = false);
      }
    }
  }

  // ───────────────────────────────── helpers ─────────────────────────────────

  double? _toDouble(dynamic v) => double.tryParse('$v');

  (double?, double?) _cafeLatLng(Map<String, dynamic> cafe) {
    final addr = (cafe['address'] ?? cafe['location'] ?? {}) as Map?;
    if (addr == null) return (null, null);
    return (_toDouble(addr['latitude']), _toDouble(addr['longitude']));
  }

  // Haversine distance in KM
  double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
    const R = 6371.0;
    final dLat = _deg2rad(lat2 - lat1);
    final dLon = _deg2rad(lon2 - lon1);
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_deg2rad(lat1)) *
            math.cos(_deg2rad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return R * c;
  }

  double _deg2rad(double d) => d * math.pi / 180.0;

  String _pickImage(Map<String, dynamic> cafe, int index) {
    final cover = cafe['cover'];
    if (cover is String && cover.isNotEmpty) return cover;
    final imgs = cafe['images'];
    if (imgs is List && imgs.isNotEmpty) {
      final first = imgs.first;
      if (first is Map &&
          first['url'] is String &&
          first['url'].toString().isNotEmpty) {
        return first['url'];
      }
      if (first is String && first.isNotEmpty) return first;
    } else if (imgs is String && imgs.isNotEmpty) {
      return imgs;
    }
    return _fallbackImages[index % _fallbackImages.length];
  }

  String _normalizeFeatureLabel(dynamic value) {
    var raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return '';
    raw = raw
        .replaceAll('{', '')
        .replaceAll('}', '')
        .replaceAll('[', '')
        .replaceAll(']', '')
        .replaceAll('"', '')
        .replaceAll("'", '')
        .replaceAll('_', ' ')
        .trim();
    if (raw.isEmpty) return '';
    return raw
        .split(RegExp(r'\s+'))
        .map((word) {
          if (word.isEmpty) return word;
          return '${word[0].toUpperCase()}${word.substring(1)}';
        })
        .join(' ');
  }

  List<String> _extractFeatureValues(dynamic source) {
    final values = <String>[];
    if (source == null) return values;

    if (source is String) {
      final parts = source.split(RegExp(r'[,|]|/(?!\d)'));
      for (final part in parts) {
        final label = _normalizeFeatureLabel(part);
        if (label.isNotEmpty) values.add(label);
      }
      return values;
    }

    if (source is List) {
      for (final item in source) {
        values.addAll(_extractFeatureValues(item));
      }
      return values;
    }

    if (source is Map) {
      final candidateKeys = [
        'name',
        'title',
        'facility',
        'feature',
        'amenity',
        'label',
        'value',
      ];
      for (final key in candidateKeys) {
        final v = source[key];
        if (v == null) continue;
        values.addAll(_extractFeatureValues(v));
      }
      if (values.isEmpty) {
        for (final v in source.values) {
          values.addAll(_extractFeatureValues(v));
        }
      }
      return values;
    }

    final label = _normalizeFeatureLabel(source);
    if (label.isNotEmpty) values.add(label);
    return values;
  }

  List<String> _features(Map<String, dynamic> cafe) {
    final normalized = <String>[];
    final seen = <String>{};

    void addFrom(dynamic source, {int? limit}) {
      if (source == null) return;
      for (final item in _extractFeatureValues(source)) {
        final clean = item.trim();
        if (clean.isEmpty) continue;
        final key = clean.toLowerCase();
        if (seen.contains(key)) continue;
        seen.add(key);
        normalized.add(clean);
        if (limit != null && normalized.length >= limit) return;
      }
    }

    addFrom(cafe['facilities'], limit: 6);
    addFrom(cafe['features'], limit: 6);
    addFrom(cafe['amenities'], limit: 6);
    addFrom(cafe['services'], limit: 6);
    addFrom(cafe['tags'], limit: 6);

    final details = cafe['vendor_details'];
    if (details is Map) {
      addFrom(details['facilities'], limit: 6);
      addFrom(details['features'], limit: 6);
      addFrom(details['amenities'], limit: 6);
    }

    final profile = cafe['profile'];
    if (profile is Map) {
      addFrom(profile['facilities'], limit: 6);
      addFrom(profile['features'], limit: 6);
      addFrom(profile['amenities'], limit: 6);
    }

    addFrom(cafe['games'], limit: 6);

    return normalized.take(6).toList();
  }

  List<String> _resultHighlights(Map<String, dynamic> cafe) {
    final availableGames = extractArenaAvailableGames(cafe, limit: 6);
    if (availableGames.isNotEmpty) {
      return availableGames;
    }
    return _features(cafe);
  }

  // Distance + ETA (cached)
  (String dist, String? eta) _distanceLabel(Map<String, dynamic> cafe) {
    final (lat, lng) = _cafeLatLng(cafe);
    if (_userLat == null || _userLng == null || lat == null || lng == null) {
      return ('-- km', null);
    }
    final key = '${lat.toStringAsFixed(5)},${lng.toStringAsFixed(5)}';
    final km = _distanceKm.putIfAbsent(
      key,
      () => _haversineKm(_userLat!, _userLng!, lat, lng),
    );
    final etaMin = (_avgCitySpeedKmph > 0)
        ? (km / _avgCitySpeedKmph * 60).round()
        : null;
    final dist = km < 1
        ? '${(km * 1000).round()} m'
        : km < 100
        ? '${km.toStringAsFixed(1)} km'
        : '${km.round()} km';
    // A drive time only means something for cafes across town.
    return (dist, etaMin != null && etaMin <= 120 ? '~$etaMin min' : null);
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    if (_scrollController.position.extentAfter < 600) {
      _maybeLoadMore();
    }
  }

  void _maybeLoadMore() {
    // No paginated endpoint yet; kept as hook for future server-side pagination.
  }

  // ────────────────────────────── derived results ─────────────────────────────
  void _recomputeResults() {
    // IMPORTANT: clone before sorting/filtering to avoid mutating RxList in-place.
    List<Map<String, dynamic>> results = List<Map<String, dynamic>>.from(
      _cafeController.cybercafes.cast<Map<String, dynamic>>(),
    );

    // search client-side (name/address/games)
    if (_currentQuery.isNotEmpty) {
      final q = _currentQuery.trim().toLowerCase();
      results = results.where((cafe) {
        final name = (cafe['cafe_name'] ?? '').toString().toLowerCase();
        final addr = cafeAddress(cafe).toLowerCase();
        return name.contains(q) ||
            addr.contains(q) ||
            extractArenaAvailableGames(
              cafe,
              limit: 1000,
            ).any((game) => game.toLowerCase().contains(q));
      }).toList();
    }

    // filter by category
    if (_selectedFilter != 'All') {
      results = results.where((cafe) {
        switch (_selectedFilter) {
          case 'Gaming':
            return cafe['type'] == 'gaming' ||
                (cafe['cafe_name']?.toString().toLowerCase().contains(
                      'gaming',
                    ) ??
                    false);
          case 'Cafe':
            return cafe['type'] == 'cafe' ||
                (cafe['cafe_name']?.toString().toLowerCase().contains('cafe') ??
                    false);
          case 'Open Now':
            return cafeOpenState(cafe).isOpen;
          case 'Nearby':
            // keep all for now; we will sort by distance below
            return true;
        }
        return true;
      }).toList();
    }

    // always sort nearest first when user location is available
    if (_hasLocationPermission) {
      final distByCafe = <String, double>{};
      results.sort((a, b) {
        final (la, loa) = _cafeLatLng(a);
        final (lb, lob) = _cafeLatLng(b);
        if (la == null || loa == null) return 1;
        if (lb == null || lob == null) return -1;
        final ka = '${la.toStringAsFixed(5)},${loa.toStringAsFixed(5)}';
        final kb = '${lb.toStringAsFixed(5)},${lob.toStringAsFixed(5)}';
        final da = distByCafe.putIfAbsent(
          ka,
          () => _haversineKm(_userLat!, _userLng!, la, loa),
        );
        final db = distByCafe.putIfAbsent(
          kb,
          () => _haversineKm(_userLat!, _userLng!, lb, lob),
        );
        return da.compareTo(db);
      });
    }

    if (!mounted) return;
    setState(() => _visibleResults = results);
  }

  // ───────────────────────────────── UI ──────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            SearchResultHeader(location: widget.location, onBack: _goBack),
            SearchResultSearchBar(
              controller: _searchController,
              focusNode: _searchFocusNode,
              isFocused: _isSearchFocused,
              onChanged: _onSearchChanged,
              onSubmitted: (_) {
                final query = _searchController.text.trim();
                if (query.isNotEmpty) {
                  unawaited(
                    _segmentService.onCustomEvent('Search Performed', {
                      'query': query,
                      'source': 'search_result',
                    }),
                  );
                  unawaited(
                    _fbEventsService.onSearchPerformed(
                      query: query,
                      source: 'search_result',
                    ),
                  );
                }
                _loadCafes();
              },
              onClear: _clearSearch,
              showClear: _searchController.text.isNotEmpty,
            ),
            SearchResultFilters(
              filters: _filters,
              selected: _selectedFilter,
              onSelected: (filter) {
                setState(() => _selectedFilter = filter);
                unawaited(
                  _segmentService.onCustomEvent('Filters Applied', {
                    'screen': 'search_result',
                    'filters': [filter],
                  }),
                );
                unawaited(
                  _fbEventsService.onFiltersApplied(
                    screen: 'search_result',
                    filters: [filter],
                  ),
                );
                if (filter == 'Nearby') {
                  unawaited(
                    _segmentService.onCustomEvent('Sort Changed', {
                      'screen': 'search_result',
                      'sort_by': 'distance',
                    }),
                  );
                  unawaited(
                    _fbEventsService.onSortChanged(
                      screen: 'search_result',
                      sortBy: 'distance',
                    ),
                  );
                }
                _recomputeResults();
              },
            ),
            // Quiet refresh indicator while a cached list is on screen.
            Obx(
              () => AnimatedOpacity(
                duration: const Duration(milliseconds: 200),
                opacity:
                    _cafeController.isLoading.value &&
                        _cafeController.cybercafes.isNotEmpty
                    ? 1
                    : 0,
                child: const LinearProgressIndicator(
                  minHeight: 2,
                  color: Color(0xFF30D158),
                  backgroundColor: Colors.transparent,
                ),
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                backgroundColor: Colors.black,
                onRefresh: () => _loadCafes(forceRefresh: true),
                child: _buildResults(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      _currentQuery = value;
      // search_performed is logged on submit only; typing fired it per keystroke.
      _recomputeResults();
    });
  }

  /// Pops this screen's own route. `Get.back()` can target the wrong
  /// navigator (or just close a snackbar), which left Back unresponsive.
  void _goBack() {
    FocusManager.instance.primaryFocus?.unfocus();
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      Get.back();
    }
  }

  Future<void> _suggestCafe() async {
    final opened = await launchUrl(
      Uri.parse('https://onboard.hashforgamers.com/'),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Visit onboard.hashforgamers.com to suggest a cafe.'),
        ),
      );
    }
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() {
      _currentQuery = '';
      _selectedFilter = 'All';
    });
    _recomputeResults();
  }

  Widget _buildResults() {
    return Obx(() {
      final loading = _cafeController.isLoading.value || _isSearching;
      final items = _visibleResults;
      // Only block on a first load; with data on screen, refresh quietly.
      if (loading && _cafeController.cybercafes.isEmpty) {
        return const CafeSearchSkeleton();
      }
      if (items.isEmpty) {
        return CafeSearchEmptyState(
          query: _currentQuery,
          filter: _selectedFilter,
          onClear: _clearSearch,
          onInvite: _suggestCafe,
        );
      }

      return LayoutBuilder(
        builder: (context, constraints) => Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 760,
              minHeight: constraints.maxHeight,
              maxHeight: constraints.maxHeight,
            ),
            child: ListView.builder(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 20),
              itemCount: items.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(2, 5, 2, 13),
                    child: Row(
                      children: [
                        Text(
                          '${items.length} ${items.length == 1 ? 'CAFE' : 'CAFES'} FOUND',
                          style: GoogleFonts.inter(
                            color: Colors.white70,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const Spacer(),
                        if (_hasLocationPermission)
                          Text(
                            'NEAREST FIRST',
                            style: GoogleFonts.inter(
                              color: const Color(0xFF00DC00),
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: .8,
                            ),
                          ),
                      ],
                    ),
                  );
                }
                final itemIndex = index - 1;
                return RepaintBoundary(
                  child: _buildResultCard(items[itemIndex], itemIndex),
                );
              },
            ),
          ),
        ),
      );
    });
  }

  Widget _buildResultCard(Map<String, dynamic> cafe, int index) {
    final imageUrl = _pickImage(cafe, index);
    final address = cafeAddress(cafe);
    final feats = _resultHighlights(cafe);
    final (dist, eta) = _distanceLabel(cafe);
    final title = (cafe['cafe_name'] ?? 'Unknown Cafe').toString();
    final type = (cafe['type'] ?? 'Gaming').toString();

    return SearchResultCard(
      title: title,
      type: type,
      imageUrl: imageUrl,
      address: address,
      features: feats,
      openState: cafeOpenState(cafe),
      distanceLabel: dist,
      etaLabel: eta,
      onViewDetails: () {
        final images = cafe['images'];
        openCafe(
          cafe,
          images: images is List && images.isNotEmpty
              ? images
              : [
                  {'url': imageUrl},
                ],
        );
        final cafeId = (cafe['vendor_id'] ?? '').toString();
        final availableGames = extractArenaAvailableGames(cafe);
        unawaited(
          _segmentService.onGamingCafeViewed(
            cafeId: cafeId,
            cafeName: title,
            location: address,
            availableGames: availableGames,
            email: (cafe['email'] ?? '').toString(),
          ),
        );
        unawaited(
          _fbEventsService.onGamingCafeViewed(
            cafeId: cafeId,
            location: address,
            availableGames: availableGames,
          ),
        );
      },
    );
  }
}
