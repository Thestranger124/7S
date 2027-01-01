import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

import 'package:maplibre/maplibre.dart';
import 'package:material_ui/material_ui.dart';

import '../services/job_service.dart';
import '../services/location_service.dart';

final RouteObserver<PageRoute<dynamic>> sevenStarsRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

class SmartJobRadarPage extends StatefulWidget {
  const SmartJobRadarPage({
    super.key,
    this.jobService,
    this.isVisible = true,
    this.initialMapMode = true,
    required this.onJobSelected,
  });

  final JobRepository? jobService;
  final bool isVisible;
  final bool initialMapMode;
  final ValueChanged<Job> onJobSelected;

  @override
  State<SmartJobRadarPage> createState() => _SmartJobRadarPageState();
}

class _SmartJobRadarPageState extends State<SmartJobRadarPage>
    with SingleTickerProviderStateMixin, RouteAware {
  static const Geographic _myanmarCenter = Geographic(lon: 96.1, lat: 19.75);
  static const String _mapStyleUrl =
      'https://tiles.openfreemap.org/styles/liberty';

  bool get _supportsMapLibre =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  late final JobRepository _jobs;
  late Future<List<Job>> _loadingJobs;

  MapController? _mapController;
  late final AnimationController _pulseController;
  List<Job> _allJobs = [];
  List<Job> _visibleJobs = [];
  List<Marker> _cachedMarkers = [];
  int _cachedCoordinateCount = 0;
  Job? _selectedJob;

  late bool _mapMode;
  bool _nearbyOnly = false;
  bool _loadingNearby = false;
  bool _nearbySearchPending = false;
  int _nearbyRequestGeneration = 0;
  bool _showPreview = false;

  double _radiusKm = 25;
  Geographic? _searchCenter;
  PageRoute<dynamic>? _subscribedRoute;

  @override
  void initState() {
    super.initState();
    _mapMode = widget.initialMapMode && _supportsMapLibre;
    _jobs = widget.jobService ?? JobService.instance;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _loadingJobs = _loadAllJobs();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _subscribedRoute) {
      if (_subscribedRoute != null) {
        sevenStarsRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      sevenStarsRouteObserver.subscribe(this, route);
    }
  }

  void _syncPulseVisibility() {
    if (widget.isVisible && _nearbyOnly && !_pulseController.isAnimating) {
      _pulseController.repeat();
    } else if (!widget.isVisible || !_nearbyOnly) {
      _pulseController.stop();
    }
  }

  @override
  void didPushNext() {
    _pulseController.stop();
  }

  @override
  void didPopNext() {
    _syncPulseVisibility();
  }

  @override
  void didUpdateWidget(covariant SmartJobRadarPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncPulseVisibility();
  }

  Future<List<Job>> _loadAllJobs() async {
    final jobs = await _jobs.list();
    if (mounted) {
      setState(() {
        _allJobs = jobs;
        _visibleJobs = jobs;
        _refreshMarkerCache();
      });
    }
    return jobs;
  }

  Future<void> _retry() async {
    _nearbyRequestGeneration++;
    _nearbySearchPending = false;
    _pulseController
      ..stop()
      ..value = 0;

    setState(() {
      _selectedJob = null;
      _showPreview = false;
      _nearbyOnly = false;
      _loadingNearby = false;
      _searchCenter = null;
      _loadingJobs = _loadAllJobs();
    });
  }

  bool _hasValidCoordinates(Job job) {
    final lat = job.latitude;
    final lng = job.longitude;
    return lat != null &&
        lng != null &&
        lat.isFinite &&
        lng.isFinite &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180;
  }

  static Widget _buildJobCluster(BuildContext context, MarkerCluster cluster) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: const Color(0xFFD6A63C),
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF49331F), width: 2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x44000000),
            blurRadius: 5,
            offset: Offset(0, 2),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        '${cluster.count}',
        style: const TextStyle(
          color: Color(0xFF49331F),
          fontSize: 15,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  void _refreshMarkerCache() {
    final markers = <Marker>[];
    var coordinateCount = 0;

    for (final job in _visibleJobs) {
      if (!_hasValidCoordinates(job)) continue;
      coordinateCount++;

      markers.add(
        Marker(
          point: Geographic(lon: job.longitude!, lat: job.latitude!),
          size: const Size(46, 52),
          alignment: Alignment.bottomCenter,
          child: GestureDetector(
            onTap: () {
              setState(() {
                _selectedJob = job;
                _showPreview = true;
              });
            },
            child: const SizedBox(
              width: 46,
              height: 52,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Positioned(
                    bottom: 1,
                    child: Icon(
                      Icons.location_on,
                      size: 46,
                      color: Color(0xFF49331F),
                    ),
                  ),
                  Positioned(
                    top: 3,
                    child: Icon(Icons.star, size: 23, color: Color(0xFFFFE7A0)),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    _cachedMarkers = markers;
    _cachedCoordinateCount = coordinateCount;
  }

  Future<void> _searchNearby({Geographic? centerOverride}) async {
    if (_loadingNearby) {
      _nearbySearchPending = true;
      _nearbyRequestGeneration++;
      return;
    }

    final requestGeneration = ++_nearbyRequestGeneration;
    final requestedRadiusKm = _radiusKm;
    final existingCenter = centerOverride ?? _searchCenter;
    Geographic? center;

    setState(() => _loadingNearby = true);

    try {
      if (existingCenter != null) {
        center = existingCenter;
      } else {
        final coordinates = await LocationService.instance
            .getCurrentCoordinates();
        center = Geographic(
          lon: coordinates.longitude,
          lat: coordinates.latitude,
        );
      }

      if (!mounted || requestGeneration != _nearbyRequestGeneration) {
        return;
      }

      _searchCenter = center;
      final repository = _jobs;
      if (repository is! NearbyJobRepository) {
        throw Exception('Nearby job search is unavailable.');
      }

      final nearbyRepository = repository as NearbyJobRepository;
      final nearby = await nearbyRepository.listNearby(
        latitude: center.lat,
        longitude: center.lon,
        radiusKm: requestedRadiusKm,
      );

      if (!mounted || requestGeneration != _nearbyRequestGeneration) {
        return;
      }

      setState(() {
        _searchCenter = center;
        _visibleJobs = nearby;
        _refreshMarkerCache();
        _nearbyOnly = true;
        _selectedJob = null;
        _showPreview = false;
      });

      if (widget.isVisible && !_pulseController.isAnimating) {
        _pulseController.repeat();
      }

      await _mapController?.animateCamera(
        CameraUpdate.position(
          center: center,
          zoom: _zoomForRadius(requestedRadiusKm),
        ),
      );
    } catch (error) {
      if (!mounted || requestGeneration != _nearbyRequestGeneration) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Nearby jobs ရှာမရပါ။ $error')));
    } finally {
      if (mounted && requestGeneration == _nearbyRequestGeneration) {
        setState(() => _loadingNearby = false);
      } else if (mounted && _nearbySearchPending) {
        _nearbySearchPending = false;
        setState(() => _loadingNearby = false);
        _searchNearby(centerOverride: _searchCenter ?? centerOverride);
      }
    }
  }

  double _zoomForRadius(double radius) {
    if (radius <= 5) return 12;
    if (radius <= 10) return 11;
    if (radius <= 25) return 10;
    if (radius <= 50) return 9;
    if (radius <= 100) return 8;
    return 7;
  }

  void _showAllJobs() {
    _nearbyRequestGeneration++;
    _nearbySearchPending = false;
    setState(() {
      _loadingNearby = false;
      _visibleJobs = _allJobs;
      _refreshMarkerCache();
      _nearbyOnly = false;
      _searchCenter = null;
      _selectedJob = null;
      _showPreview = false;
    });

    _pulseController
      ..stop()
      ..value = 0;

    _mapController?.animateCamera(
      CameraUpdate.position(center: _myanmarCenter, zoom: 5),
    );
  }

  String _salary(Job job) {
    if (job.salaryMin == null && job.salaryMax == null) {
      return 'ညှိနှိုင်း';
    }

    final low = job.salaryMin?.toStringAsFixed(0);
    final high = job.salaryMax?.toStringAsFixed(0);

    if (low != null && high != null) {
      return '$low - $high ${job.salaryCurrency}';
    }

    return '${low ?? high} ${job.salaryCurrency}';
  }

  Widget _toolbar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: SegmentedButton<bool>(
                  segments: [
                    if (_supportsMapLibre)
                      const ButtonSegment<bool>(
                        value: true,
                        icon: Icon(Icons.map_outlined),
                        label: Text('Map'),
                      ),
                    const ButtonSegment<bool>(
                      value: false,
                      icon: Icon(Icons.list_alt),
                      label: Text('List'),
                    ),
                  ],
                  selected: {_mapMode},
                  onSelectionChanged: (selection) {
                    setState(() {
                      _mapMode = selection.first;
                      _showPreview = false;
                    });
                  },
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Refresh jobs',
                onPressed: _retry,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.radar, color: Color(0xFFD6A63C)),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButton<double>(
                  isExpanded: true,
                  value: _radiusKm,
                  underline: const SizedBox.shrink(),
                  items: const [
                    DropdownMenuItem(value: 5, child: Text('5 km')),
                    DropdownMenuItem(value: 10, child: Text('10 km')),
                    DropdownMenuItem(value: 25, child: Text('25 km')),
                    DropdownMenuItem(value: 50, child: Text('50 km')),
                    DropdownMenuItem(value: 100, child: Text('100 km')),
                    DropdownMenuItem(value: 250, child: Text('250 km')),
                    DropdownMenuItem(value: 500, child: Text('500 km')),
                  ],
                  onChanged: _loadingNearby
                      ? null
                      : (value) {
                          if (value == null) return;
                          setState(() => _radiusKm = value);
                          if (_nearbyOnly) {
                            _searchNearby(centerOverride: _searchCenter);
                          }
                        },
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _loadingNearby ? null : _searchNearby,
                icon: _loadingNearby
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location),
                label: const Text('Nearby'),
              ),
            ],
          ),
          if (_nearbyOnly)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _showAllJobs,
                icon: const Icon(Icons.public),
                label: const Text('Show all public jobs'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _jobCard(Job job) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      child: ListTile(
        leading: const CircleAvatar(
          backgroundColor: Color(0xFFFFF3D5),
          child: Icon(Icons.star, color: Color(0xFFD6A63C)),
        ),
        title: Text(
          job.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Text(
            '${job.location}\n${job.employmentType} · ${_salary(job)}',
          ),
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.chevron_right),
        onTap: () => widget.onJobSelected(job),
      ),
    );
  }

  Widget _listView() {
    final coordinateCount = _visibleJobs.where(_hasValidCoordinates).length;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${_visibleJobs.length} jobs · $coordinateCount map pins',
                  style: const TextStyle(
                    color: Color(0xFF49331F),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: _visibleJobs.isEmpty
              ? const Center(child: Text('အလုပ်မရှိသေးပါ။'))
              : ListView.builder(
                  itemCount: _visibleJobs.length,
                  itemBuilder: (context, index) =>
                      _jobCard(_visibleJobs[index]),
                ),
        ),
      ],
    );
  }

  Widget _previewCard() {
    final job = _selectedJob;
    if (!_showPreview || job == null) {
      return const SizedBox.shrink();
    }

    return Card(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.star, color: Color(0xFFD6A63C)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    job.title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close preview',
                  onPressed: () {
                    setState(() => _showPreview = false);
                  },
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Text('${job.location} · ${job.employmentType}'),
            const SizedBox(height: 4),
            Text('လစာ - ${_salary(job)}'),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => widget.onJobSelected(job),
                child: const Text('View job details'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<double> _circleCoordinates(Geographic center, double radiusKm) {
    const earthRadiusMeters = 6371008.8;
    const steps = 72;

    final latitude1 = center.lat * math.pi / 180;
    final longitude1 = center.lon * math.pi / 180;
    final angularDistance = radiusKm * 1000 / earthRadiusMeters;
    final coordinates = <double>[];

    for (var i = 0; i < steps; i++) {
      final bearing = 2 * math.pi * i / steps;
      final latitude2 = math.asin(
        math.sin(latitude1) * math.cos(angularDistance) +
            math.cos(latitude1) * math.sin(angularDistance) * math.cos(bearing),
      );
      final longitude2 =
          longitude1 +
          math.atan2(
            math.sin(bearing) * math.sin(angularDistance) * math.cos(latitude1),
            math.cos(angularDistance) -
                math.sin(latitude1) * math.sin(latitude2),
          );

      var longitude = longitude2 * 180 / math.pi;
      longitude = (longitude + 540) % 360 - 180;

      coordinates
        ..add(longitude)
        ..add(latitude2 * 180 / math.pi);
    }

    coordinates
      ..add(coordinates[0])
      ..add(coordinates[1]);

    return coordinates;
  }

  Feature<Polygon> _circleFeature(Geographic center, double radiusKm) {
    return Feature<Polygon>(
      geometry: Polygon([
        PositionSeries.view(_circleCoordinates(center, radiusKm)),
      ]),
    );
  }

  List<Feature<Polygon>> get _nearbyRadiusPolygons {
    final center = _searchCenter;
    if (!_nearbyOnly || center == null) return const [];

    return [_circleFeature(center, _radiusKm)];
  }

  List<Feature<Polygon>> get _pulsePolygons {
    final center = _searchCenter;
    if (!_nearbyOnly || center == null) return const [];

    final progress = _pulseController.value;
    final pulseRadius = _radiusKm * (0.18 + 0.82 * progress);
    return [_circleFeature(center, pulseRadius)];
  }

  Widget _mapView() {
    final coordinateCount = _cachedCoordinateCount;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${_visibleJobs.length} public jobs · $coordinateCount pins',
                  style: const TextStyle(
                    color: Color(0xFF49331F),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Text(
                '★ Job Radar',
                style: TextStyle(
                  color: Color(0xFFD6A63C),
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: AnimatedBuilder(
            animation: _pulseController,
            builder: (context, child) {
              return MapLibreMap(
                options: MapOptions(
                  style: MapStyle.url(_mapStyleUrl),
                  initCamera: const CameraUpdate.position(
                    center: _myanmarCenter,
                    zoom: 5,
                  ),
                ),
                onMapCreated: (controller) {
                  _mapController = controller;
                },
                onClick: (_) {
                  if (_showPreview) {
                    setState(() => _showPreview = false);
                  }
                },
                layers: [
                  if (_nearbyRadiusPolygons.isNotEmpty)
                    PolygonLayer(
                      polygons: _nearbyRadiusPolygons,
                      color: .literal(const Color(0xFFD6A63C)),
                      opacity: .literal(0.06),
                      outlineColor: .literal(const Color(0xFFD6A63C)),
                    ),
                  if (_pulsePolygons.isNotEmpty)
                    PolygonLayer(
                      polygons: _pulsePolygons,
                      color: .literal(const Color(0xFFD6A63C)),
                      opacity: .literal(
                        0.015 + 0.025 * (1 - _pulseController.value),
                      ),
                      outlineColor: .literal(
                        Color(0xFFD6A63C).withValues(
                          alpha: 0.12 + 0.38 * (1 - _pulseController.value),
                        ),
                      ),
                    ),
                ],
                children: [
                  const MapLibreLogo(),
                  const SourceAttribution(),
                  WidgetLayer(
                    markers: _cachedMarkers,
                    allowInteraction: true,
                    cluster: WidgetLayerCluster(
                      builder: _buildJobCluster,
                      size: const Size.square(48),
                      radius: 60,
                      minPoints: 2,
                      maxZoom: 14,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        if (coordinateCount == 0)
          const Padding(
            padding: EdgeInsets.all(10),
            child: Text(
              'Map pin ရှိသောအလုပ် မတွေ့ပါ။ List view တွင် အလုပ်အားလုံးကို ကြည့်နိုင်ပါသည်။',
              textAlign: TextAlign.center,
            ),
          ),
        _previewCard(),
      ],
    );
  }

  @override
  void dispose() {
    sevenStarsRouteObserver.unsubscribe(this);
    _subscribedRoute = null;
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Job>>(
      future: _loadingJobs,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(
            child: CircularProgressIndicator(color: Color(0xFFD6A63C)),
          );
        }

        if (snapshot.hasError) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('အလုပ်များကို ရယူ၍မရပါ။'),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: _retry,
                  icon: const Icon(Icons.refresh),
                  label: const Text('ပြန်ကြိုးစားမည်'),
                ),
              ],
            ),
          );
        }

        return Column(
          children: [
            _toolbar(),
            Expanded(child: _mapMode ? _mapView() : _listView()),
          ],
        );
      },
    );
  }
}
