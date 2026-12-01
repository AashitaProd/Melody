/** Which singer a lyric line belongs to in a duet. */
export type Part = 'male' | 'female' | 'both';

/** What the user chose to sing in the studio. */
export type SingChoice = 'male' | 'female' | 'both' | 'solo';

export type SectionKind = 'intro' | 'verse' | 'prechorus' | 'chorus' | 'bridge' | 'outro';

export type VoiceType = 'bass' | 'baritone' | 'tenor' | 'alto' | 'mezzo' | 'soprano';

export type Mood = 'happy' | 'sad' | 'romantic' | 'energetic' | 'calm' | 'nostalgic' | 'hopeful';
export type Genre = 'pop' | 'bollywood' | 'acoustic' | 'rnb' | 'rock' | 'lofi' | 'edm' | 'ghazal';
export type Language = 'english' | 'hindi' | 'hinglish' | 'punjabi';

/** One target note of the melody, used for the pitch line and scoring. */
export interface MelodyNote {
  midi: number;
  startMs: number;
  durMs: number;
}

export interface LyricLine {
  id: string;
  section: SectionKind;
  text: string;
  part: Part;
  startMs: number;
  endMs: number;
  notes: MelodyNote[];
}

export interface Song {
  id: string;
  title: string;
  thoughts: string;
  mood: Mood;
  genre: Genre;
  language: Language;
  bpm: number;
  /** Musical key, e.g. "G major". */
  key: string;
  durationMs: number;
  isDuet: boolean;
  createdAt: string;
  coverGradient: [string, string];
  lines: LyricLine[];
  status: 'draft' | 'generating' | 'ready';
  /** Audio URLs once generated (instrumental + per-part guide vocals). */
  audio?: {
    instrumental?: string;
    maleVocal?: string;
    femaleVocal?: string;
    full?: string;
  };
}

export interface CreateSongInput {
  thoughts: string;
  mood: Mood;
  genre: Genre;
  language: Language;
  isDuet: boolean;
  tempo: 'slow' | 'medium' | 'fast';
}

export interface VoiceProfile {
  userId: string;
  lowestMidi: number;
  highestMidi: number;
  /** Comfortable range is a bit narrower than the absolute range. */
  comfortLowMidi: number;
  comfortHighMidi: number;
  voiceType: VoiceType;
  /** 0..100 — how steady sustained notes are. */
  stability: number;
  /** 0..100 — average pitch accuracy over recent takes. */
  accuracy: number;
  consentVerified: boolean;
  /** Recording of the consent phrase from the voice test (PUT /api/profile/voice/consent-audio). */
  consentAudioUrl?: string;
  updatedAt: string;
}

/** One pitch reading captured while singing. */
export interface PitchSample {
  tMs: number;
  /** Detected frequency in Hz, or null when silent/unvoiced. */
  hz: number | null;
}

export interface LineScore {
  lineId: string;
  accuracy: number; // 0..100
  timing: number; // 0..100
  avgCentsOff: number; // signed, + = sharp
  verdict: 'great' | 'good' | 'sharp' | 'flat' | 'late' | 'missed';
}

export interface TakeScore {
  overall: number;
  pitch: number;
  timing: number;
  stability: number;
  lines: LineScore[];
  trickySpots: string[]; // lineIds
  tips: string[];
}

export interface Take {
  id: string;
  songId: string;
  choice: SingChoice;
  createdAt: string;
  durationMs: number;
  score?: TakeScore;
  audioUrl?: string;
}

export type ExerciseKind = 'warmup' | 'range' | 'pitch' | 'breath' | 'tricky-spot';

export interface Exercise {
  id: string;
  kind: ExerciseKind;
  title: string;
  description: string;
  minutes: number;
  /** Notes to sing, generated for the user's comfortable range. */
  notes?: MelodyNote[];
  songId?: string;
  lineId?: string;
  done?: boolean;
}

export interface ProgressPoint {
  date: string; // YYYY-MM-DD
  accuracy: number;
  rangeSemitones: number;
  minutes: number;
}
