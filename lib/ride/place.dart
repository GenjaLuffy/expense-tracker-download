/// Shown when a shared link came without a name.
const unnamedPlace = 'Shared location';

/// True for links that Google Maps can open.
bool isMapLink(Uri uri) =>
    uri.host == 'maps.app.goo.gl' ||
    uri.host == 'maps.google.com' ||
    (uri.host == 'goo.gl' && uri.path.startsWith('/maps')) ||
    (uri.host == 'www.google.com' && uri.path.startsWith('/maps'));

/// Reads the text Google Maps shares: a name and address, then a link.
({String name, String link})? parseSharedPlace(String text) {
  for (final match in RegExp(r'https?://\S+').allMatches(text)) {
    final link = match.group(0)!;
    final uri = Uri.tryParse(link);
    if (uri == null || !isMapLink(uri)) continue;
    final name = text.replaceFirst(link, '').split('\n').map((line) => line.trim()).where((line) => line.isNotEmpty).join(', ');
    return (name: name.isEmpty ? unnamedPlace : name, link: link);
  }
  return null;
}

/// Directions for a motorcycle to a place name or address.
Uri directionsTo(String destination) =>
    Uri.https('www.google.com', '/maps/dir/', {'api': '1', 'destination': destination, 'travelmode': 'two-wheeler'});
