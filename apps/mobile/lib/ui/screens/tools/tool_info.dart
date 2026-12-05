import 'package:flutter/material.dart';

import '../../../api/tools_models.dart';

/// How a tool is shown: names and copy as on the web (toolInfo.ts).
class ToolText {
  const ToolText({
    required this.id,
    required this.name,
    required this.short,
    required this.long,
    required this.action,
    required this.icon,
  });

  final ToolId id;
  final String name;

  /// One line for the list of tools.
  final String short;

  /// Under the title of the tool's page.
  final String long;

  /// The start button.
  final String action;
  final IconData icon;
}

/// Every tool, in the order of the Tools page.
const toolList = <ToolText>[
  ToolText(
    id: ToolId.singer,
    name: 'Change singer',
    short: 'The same song in another voice',
    long: 'The same melody and words, sung by another voice. The music stays as it is.',
    action: 'Change singer',
    icon: Icons.record_voice_over_outlined,
  ),
  ToolText(
    id: ToolId.stems,
    name: 'Split vocals and music',
    short: 'Get the singing and the music apart',
    long: 'Get the singing and the music as separate files.',
    action: 'Split',
    icon: Icons.content_cut_rounded,
  ),
  ToolText(
    id: ToolId.extend,
    name: 'Make it longer',
    short: 'Add new music at the end',
    long: 'New music that carries on from where the song ends, or from an earlier point.',
    action: 'Make it longer',
    icon: Icons.more_time_rounded,
  ),
  ToolText(
    id: ToolId.remix,
    name: 'Remix',
    short: 'The same song in another style',
    long: 'The same song played in another style.',
    action: 'Remix',
    icon: Icons.shuffle_rounded,
  ),
  ToolText(
    id: ToolId.replace,
    name: 'Replace a part',
    short: 'Make one part again',
    long: 'Make one part again and keep the rest.',
    action: 'Replace',
    icon: Icons.find_replace_rounded,
  ),
  ToolText(
    id: ToolId.master,
    name: 'Final polish',
    short: 'Even, clear and as loud as other songs',
    long: 'The last step before sharing: evens out the sound and makes it as loud as other songs.',
    action: 'Polish',
    icon: Icons.auto_awesome_outlined,
  ),
  ToolText(
    id: ToolId.midi,
    name: 'Turn into notes',
    short: 'Get a MIDI file you can edit',
    long: 'Writes down what is sung or played as a MIDI note file you can edit and download.',
    action: 'Find the notes',
    icon: Icons.piano_outlined,
  ),
  ToolText(
    id: ToolId.song,
    name: 'Save as a song',
    short: 'Put it in your songs',
    long: 'Puts it in your songs on Sing as a new song, with its words timed so you can sing it.',
    action: 'Save as a song',
    icon: Icons.library_add_outlined,
  ),
];

ToolText toolText(ToolId id) => toolList.firstWhere((t) => t.id == id);
String toolName(ToolId id) => toolText(id).name;
