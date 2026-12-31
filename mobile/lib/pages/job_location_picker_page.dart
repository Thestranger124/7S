import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../services/location_service.dart';

class JobLocationPickerPage extends StatefulWidget {
  const JobLocationPickerPage({
    super.key,
    this.initialLatitude,
    this.initialLongitude,
  });

  final double? initialLatitude;
  final double? initialLongitude;

  @override
  State<JobLocationPickerPage> createState() =>
      _JobLocationPickerPageState();
}

class _JobLocationPickerPageState extends State<JobLocationPickerPage> {
  static const LatLng _myanmarCenter = LatLng(19.75, 96.1);

  GoogleMapController? _mapController;
  LatLng? _selected;
  bool _gettingLocation = false;

  @override
  void initState() {
    super.initState();

    final latitude = widget.initialLatitude;
    final longitude = widget.initialLongitude;

    if (latitude != null &&
        longitude != null &&
        latitude.isFinite &&
        longitude.isFinite &&
        latitude >= -90 &&
        latitude <= 90 &&
        longitude >= -180 &&
        longitude <= 180) {
      _selected = LatLng(latitude, longitude);
    }
  }

  Future<void> _useCurrentLocation() async {
    if (_gettingLocation) return;

    setState(() => _gettingLocation = true);

    try {
      final coordinates =
          await LocationService.instance.getCurrentCoordinates();
      if (!mounted) return;

      final position = LatLng(
        coordinates.latitude,
        coordinates.longitude,
      );

      setState(() => _selected = position);
      await _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(position, 16),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('GPS တည်နေရာ ရယူ၍မရပါ။ $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _gettingLocation = false);
      }
    }
  }

  void _confirm() {
    final selected = _selected;
    if (selected == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Map ပေါ်တွင် အလုပ်တည်နေရာကို အရင်ရွေးပါ။'),
        ),
      );
      return;
    }

    Navigator.of(context).pop(selected);
  }


  @override
  Widget build(BuildContext context) {
    final initialTarget = _selected ?? _myanmarCenter;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose Job Location'),
        backgroundColor: const Color(0xFFD6A63C),
        foregroundColor: const Color(0xFF49331F),
      ),
      body: Column(
        children: [
          const Padding(
            padding: EdgeInsets.all(12),
            child: Text(
              'Map ကိုနှိပ်၍ pin ချပါ။ Pin ကိုရွှေ့ပြီး '
              'အလုပ်တည်နေရာကို တိတိကျကျရွေးနိုင်ပါသည်။',
            ),
          ),
          Expanded(
            child: GoogleMap(
              initialCameraPosition: CameraPosition(
                target: initialTarget,
                zoom: _selected == null ? 5 : 15,
              ),
              onMapCreated: (controller) {
                _mapController = controller;
              },
              onTap: (position) {
                setState(() => _selected = position);
              },
              markers: {
                if (_selected != null)
                  Marker(
                    markerId: const MarkerId('selected-job-location'),
                    position: _selected!,
                    draggable: true,
                    onDragEnd: (position) {
                      setState(() => _selected = position);
                    },
                    icon: BitmapDescriptor.defaultMarkerWithHue(
                      BitmapDescriptor.hueYellow,
                    ),
                    infoWindow: const InfoWindow(
                      title: 'Job location',
                    ),
                  ),
              },
              myLocationEnabled: false,
              myLocationButtonEnabled: false,
              zoomControlsEnabled: true,
              mapToolbarEnabled: false,
            ),
          ),
          if (_selected != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(
                'GPS: ${_selected!.latitude.toStringAsFixed(6)}, '
                '${_selected!.longitude.toStringAsFixed(6)}',
                key: const ValueKey('selected-job-coordinates'),
                textAlign: TextAlign.center,
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        _gettingLocation ? null : _useCurrentLocation,
                    icon: _gettingLocation
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                            ),
                          )
                        : const Icon(Icons.my_location),
                    label: Text(
                      _gettingLocation
                          ? 'Getting GPS...'
                          : 'Use current location',
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _confirm,
                    icon: const Icon(Icons.check),
                    label: const Text('Confirm pin'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFFD6A63C),
                      foregroundColor: const Color(0xFF49331F),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
