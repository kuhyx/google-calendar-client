import 'package:design_system/design_system.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_calendar_client/core/place.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

/// A still map with a place in the middle.
class PlaceMap extends StatelessWidget {
  /// Shows where [link] leads.
  const new(this.link, {this.onTap, super.key});

  /// The place.
  final MapLink link;

  /// Opens a real map.
  final VoidCallback? onTap;

  // The web page of the app may not load anything from other servers.
  static const _site = bool.fromEnvironment('SITE_APP');

  @override
  Widget build(BuildContext context) {
    if (_site) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final spot = LatLng(link.latitude, link.longitude);
    final map = SizedBox(
      height: 220,
      // It lies in a list that scrolls, so it does not move by itself.
      child: IgnorePointer(
        child: FlutterMap(
          // Another place needs another map: this one stays where it began.
          key: ValueKey(link),
          options: MapOptions(
            initialCenter: spot,
            initialZoom: link.rough ? 11 : 16,
            backgroundColor: colors.surfaceContainerHighest,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.none,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.kuhy.google_calendar_client',
              // Without a network there is just the pin.
              tileProvider: NetworkTileProvider(silenceExceptions: true),
              tileBuilder: Theme.of(context).brightness == Brightness.dark
                  ? darkModeTileBuilder
                  : null,
            ),
            if (link.rough)
              CircleLayer(
                circles: [
                  CircleMarker(
                    point: spot,
                    radius: 3000,
                    useRadiusInMeter: true,
                    color: colors.error.withValues(alpha: 0.2),
                    borderColor: colors.error,
                    borderStrokeWidth: 2,
                  ),
                ],
              )
            else
              MarkerLayer(
                markers: [
                  Marker(
                    point: spot,
                    width: 44,
                    height: 44,
                    // The tip of the pin is on the spot.
                    alignment: Alignment.topCenter,
                    // The halo keeps the pin apart from whatever the map shows.
                    child: Icon(
                      Icons.place,
                      size: 44,
                      color: context.statusColors.danger,
                      shadows: [Shadow(color: colors.surface, blurRadius: 6)],
                    ),
                  ),
                ],
              ),
            Align(
              alignment: Alignment.bottomRight,
              child: ColoredBox(
                color: colors.surface.withValues(alpha: 0.7),
                child: Text(
                  '© OpenStreetMap',
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    return onTap == null
        ? map
        : AppTap(label: 'Open the map', onTap: onTap, child: map);
  }
}
