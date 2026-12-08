import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

class IsolatedMapsAcceptanceScreen extends StatelessWidget {
  const IsolatedMapsAcceptanceScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Maps kabul testi')),
      body: const GoogleMap(
        initialCameraPosition: CameraPosition(
          target: LatLng(41.0082, 28.9784),
          zoom: 12,
        ),
        myLocationEnabled: false,
        myLocationButtonEnabled: false,
        zoomControlsEnabled: true,
      ),
    );
  }
}
