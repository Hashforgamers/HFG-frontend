/// One key per console model, so a cafe's PS4 and PS5 (or two Xbox models)
/// never overwrite each other.
String consoleKey(String raw) {
  final name = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[_\-/]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (name.isEmpty) return '';
  final playstation = RegExp(
    r'(?:play ?station|\bps) ?([345])?',
  ).firstMatch(name);
  if (playstation != null && !name.contains('vr')) {
    final model = playstation.group(1);
    return model == null ? 'playstation' : 'ps$model';
  }
  if (name.contains('xbox')) {
    final model = RegExp(
      r'xbox (360|one|series(?: [xs]\b(?! [xs]\b))?)',
    ).firstMatch(name)?.group(1);
    return model == null ? 'xbox' : 'xbox_${model.replaceAll(' ', '_')}';
  }
  if (name.contains('vr') || name.contains('virtual')) return 'vr_headset';
  if (name.contains('nintendo') || name.contains('switch')) {
    return 'nintendo_switch';
  }
  if (name.contains('steam') || name.contains('deck')) return 'steam_deck';
  if (name.contains('arcade')) return 'arcade_cabinet';
  if (name.contains('racing') || name.contains('rig')) return 'racing_rig';
  if (name.contains('simulator')) return 'simulator';
  if (name.contains('private') && name.contains('room')) return 'private_room';
  if (name.contains('vip') && name.contains('room')) return 'vip_room';
  if (name.contains('bootcamp') && name.contains('room')) {
    return 'bootcamp_room';
  }
  if (name.contains('pc') || name.contains('computer')) return 'pc';
  return name.replaceAll(' ', '_');
}

/// The brand behind a [consoleKey]: every PlayStation is 'playstation', every
/// Xbox is 'xbox'. Other keys are their own family.
String consoleFamily(String key) {
  if (RegExp(r'^ps[345]$').hasMatch(key)) return 'playstation';
  return key.startsWith('xbox') ? 'xbox' : key;
}

/// Label shown to gamers for any console name or [consoleKey].
String consoleLabel(String raw) => switch (consoleKey(raw)) {
  'vr_headset' => 'VR',
  final key => key.replaceAll('_', ' ').toUpperCase(),
};
