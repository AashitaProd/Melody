import { ListMusic, Mic, Music2, Replace, Save, Scissors, Shuffle, Sparkles, StretchHorizontal, type LucideIcon } from "lucide-react";
import type { ToolId, ToolRun } from "@songmate/shared";

export interface ToolText {
  id: ToolId;
  name: string;
  /** One line for the list of tools. */
  short: string;
  /** Under the title of the tool's page. */
  long: string;
  /** The start button. */
  action: string;
  icon: LucideIcon;
}

const TEXTS: ToolText[] = [
  { id: "singer", name: "Change singer", short: "The same song in another voice", long: "The same melody and words, sung by another voice. The music stays as it is.", action: "Change singer", icon: Mic },
  { id: "stems", name: "Split vocals and music", short: "Get the singing and the music apart", long: "Get the singing and the music as separate files.", action: "Split", icon: Scissors },
  { id: "extend", name: "Make it longer", short: "Add new music at the end", long: "New music that carries on from where the song ends, or from an earlier point.", action: "Make it longer", icon: StretchHorizontal },
  { id: "remix", name: "Remix", short: "The same song in another style", long: "The same song played in another style.", action: "Remix", icon: Shuffle },
  { id: "replace", name: "Replace a part", short: "Make one part again", long: "Make one part again and keep the rest.", action: "Replace", icon: Replace },
  { id: "master", name: "Final polish", short: "Even, clear and as loud as other songs", long: "The last step before sharing: evens out the sound and makes it as loud as other songs.", action: "Polish", icon: Sparkles },
  { id: "midi", name: "Turn into notes", short: "Get a MIDI file you can edit", long: "Writes down what is sung or played as a MIDI note file you can edit and download.", action: "Find the notes", icon: Music2 },
  { id: "song", name: "Save as a song", short: "Put it in your songs", long: "Puts it in your songs on Sing as a new song, with its words timed so you can sing it.", action: "Save as a song", icon: Save },
];

const BY_ID = new Map(TEXTS.map((t) => [t.id, t]));

/** The tools on the Tools page; "Save as a song" is offered on results and recordings. */
export const TOOL_LIST = TEXTS;
export const toolText = (id: string): ToolText | undefined => BY_ID.get(id as ToolId);
export const toolName = (id: ToolId) => BY_ID.get(id)?.name ?? "Tool";
export const ToolFallbackIcon = ListMusic;

/** Whether a result is a whole song: not a separate part of one. */
export const isWholeSong = (run: Pick<ToolRun, "tool">, output: string) => ["master", "extend", "remix", "replace"].includes(run.tool) || (run.tool === "singer" && output === "full");
