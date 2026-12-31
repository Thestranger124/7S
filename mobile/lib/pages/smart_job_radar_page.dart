import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:flutter/material.dart' show AnimationController, AnimatedBuilder, ModalRoute, PageRoute, RouteAware, RouteObserver, SingleTickerProviderStateMixin;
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
    required this.onJobSelected,
  });

  final JobRepository? jobService;
  final bool isVisible;
  final ValueChanged<Job> onJobSelected;

  @override
  State<SmartJobRadarPage> createState() => _SmartJobRadarPageState();
}

class _SmartJobRadarPageState extends State<SmartJobRadarPage>
    with SingleTickerProviderStateMixin, RouteAware {
  static const LatLng _myanmarCenter = LatLng(19.75, 96.1);
  static const ClusterManagerId _clusterId =
      ClusterManagerId('seven-stars-public-jobs');

  late final JobRepository _jobs;
  late Future<List<Job>> _loadingJobs;

  GoogleMapController? _mapController;
  late final AnimationController _pulseController;
  late BitmapDescriptor _jobMarkerIcon;
  List<Job> _allJobs = [];
  List<Job> _visibleJobs = [];
  Set<Marker> _cachedMarkers = {};
  int _cachedCoordinateCount = 0;
  Job? _selectedJob;

  bool _mapMode = true;
  bool _nearbyOnly = false;
  bool _loadingNearby = false;
  bool _nearbySearchPending = false;
  int _nearbyRequestGeneration = 0;
  bool _showPreview = false;

  double _radiusKm = 25;
  LatLng? _searchCenter;
  PageRoute<dynamic>? _subscribedRoute;

  @override
  void initState() {
    super.initState();
    _jobs = widget.jobService ?? JobService.instance;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    _jobMarkerIcon = BitmapDescriptor.defaultMarkerWithHue(
      BitmapDescriptor.hueYellow,
    );
    _loadGoldStarMarker();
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

  Future<void> _loadGoldStarMarker() async {
    try {
      final icon = await _createGoldStarMarker();
      if (!mounted) return;
      setState(() {
        _jobMarkerIcon = icon;
        _refreshMarkerCache();
      });
    } catch (_) {
      // Keep the default yellow marker if custom rendering is unavailable.
    }
  }

  Future<BitmapDescriptor> _createGoldStarMarker() async {
    const width = 96;
    const height = 112;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);

    final points = <ui.Offset>[];
    for (var i = 0; i < 10; i++) {
      final radius = i.isEven ? 39.0 : 18.0;
      final angle = -math.pi / 2 + i * math.pi / 5;
      points.add(
        ui.Offset(
          width / 2 + math.cos(angle) * radius,
          47 + math.sin(angle) * radius,
        ),
      );
    }

    final star = ui.Path()..moveTo(points.first.dx, points.first.dy);
    for (final point in points.skip(1)) {
      star.lineTo(point.dx, point.dy);
    }
    star.close();

    final tail = ui.Path()
      ..moveTo(37, 72)
      ..lineTo(48, 105)
      ..lineTo(59, 72)
      ..close();

    final shadowPaint = ui.Paint()
      ..color = const ui.Color(0x55000000)
      ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 5);

    canvas.drawPath(tail.shift(const ui.Offset(0, 3)), shadowPaint);
    canvas.drawPath(star.shift(const ui.Offset(0, 3)), shadowPaint);

    final outlinePaint = ui.Paint()
      ..color = const ui.Color(0xFF49331F)
      ..style = ui.PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeJoin = ui.StrokeJoin.round;

    final tailFill = ui.Paint()
      ..shader = ui.Gradient.linear(
        const ui.Offset(35, 70),
        const ui.Offset(60, 105),
        const [ui.Color(0xFFD6A63C), ui.Color(0xFFB77B20)],
      );

    final starFill = ui.Paint()
      ..shader = ui.Gradient.linear(
        const ui.Offset(20, 12),
        const ui.Offset(75, 82),
        const [ui.Color(0xFFFFE7A0), ui.Color(0xFFD6A63C), ui.Color(0xFFB77B20)],
        const [0.0, 0.55, 1.0],
      );

    canvas.drawPath(tail, tailFill);
    canvas.drawPath(tail, outlinePaint);
    canvas.drawPath(star, starFill);
    canvas.drawPath(star, outlinePaint);

    final highlightPaint = ui.Paint()
      ..color = const ui.Color(0x99FFFFFF);
    canvas.drawCircle(const ui.Offset(37, 29), 5, highlightPaint);

    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();

    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) {
        throw StateError('Could not encode gold star marker.');
      }
      return BitmapDescriptor.bytes(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  }

  void _refreshMarkerCache() {
    final markers = <Marker>{};
    var coordinateCount = 0;

    for (final job in _visibleJobs) {
      if (!_hasValidCoordinates(job)) continue;

      coordinateCount++;
      markers.add(
        Marker(
          markerId: MarkerId(job.id),
          position: LatLng(job.latitude!, job.longitude!),
          clusterManagerId: _clusterId,
          icon: _jobMarkerIcon,
          consumeTapEvents: true,
          infoWindow: InfoWindow(
            title: job.title,
            snippet: job.location,
          ),
          onTap: () {
            setState(() {
              _selectedJob = job;
              _showPreview = true;
            });
          },
        ),
      );
    }

    _cachedMarkers = markers;
    _cachedCoordinateCount = coordinateCount;
  }

  Future<void> _searchNearby({LatLng? centerOverride}) async {
    if (_loadingNearby) {
      _nearbySearchPending = true;
      _nearbyRequestGeneration++;
      return;
    }

    final requestGeneration = ++_nearbyRequestGeneration;
    final requestedRadiusKm = _radiusKm;
    final existingCenter = centerOverride ?? _searchCenter;
    setState(() => _loadingNearby = true);

    try {
      final LatLng center;
      if (existingCenter != null) {
        center = existingCenter;
      } else {
        final coordinates =
            await LocationService.instance.getCurrentCoordinates();
        center = LatLng(
          coordinates.latitude,
          coordinates.longitude,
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

      final nearby = await repository.listNearby(
        latitude: center.latitude,
        longitude: center.longitude,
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
        CameraUpdate.newLatLngZoom(center, _zoomForRadius(requestedRadiusKm)),
      );
    } catch (error) {
      if (!mounted || requestGeneration != _nearbyRequestGeneration) {
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Nearby jobs ရှာမရပါ။ $error')),
      );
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
      CameraUpdate.newCameraPosition(
        const CameraPosition(target: _myanmarCenter, zoom: 5),
      ),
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
                  segments: const [
                    ButtonSegment<bool>(
                      value: true,
                      icon: Icon(Icons.map_outlined),
                      label: Text('Map'),
                    ),
                    ButtonSegment<bool>(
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
    final coordinateCount =
        _visibleJobs.where(_hasValidCoordinates).length;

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

  Set<Circle> get _pulseCircles {
    if (!_nearbyOnly || _searchCenter == null) return const {};

    final progress = _pulseController.value;
    return {
      Circle(
        circleId: const CircleId('nearby-radar-pulse'),
        center: _searchCenter!,
        radius: _radiusKm * 1000 * (0.18 + 0.82 * progress),
        fillColor: const Color(0xFFD6A63C).withValues(
          alpha: 0.015 + 0.025 * (1 - progress),
        ),
        strokeColor: const Color(0xFFD6A63C).withValues(
          alpha: 0.12 + 0.38 * (1 - progress),
        ),
        strokeWidth: 2,
      ),
    };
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
              return GoogleMap(
            initialCameraPosition: const CameraPosition(
              target: _myanmarCenter,
              zoom: 5,
            ),
            onMapCreated: (controller) {
              _mapController = controller;
            },
            markers: _cachedMarkers,
            clusterManagers: {
              ClusterManager(
                clusterManagerId: _clusterId,
              ),
            },
            circles: {
              if (_nearbyOnly && _searchCenter != null)
                Circle(
                  circleId: const CircleId('nearby-search-radius'),
                  center: _searchCenter!,
                  radius: _radiusKm * 1000,
                  fillColor:
                      const Color(0xFFD6A63C).withValues(alpha: 0.06),
                  strokeColor:
                      const Color(0xFFD6A63C).withValues(alpha: 0.35),
                  strokeWidth: 1,
                ),
              if (_nearbyOnly && _searchCenter != null)
                ..._pulseCircles,
            },
            myLocationEnabled: false,
            myLocationButtonEnabled: false,
            zoomControlsEnabled: true,
                mapToolbarEnabled: false,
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
            child: CircularProgressIndicator(
              color: Color(0xFFD6A63C),
            ),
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
            Expanded(
              child: _mapMode ? _mapView() : _listView(),
            ),
          ],
        );
      },
    );
  }
}
