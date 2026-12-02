/**
 * Single import point for @songmate/shared.
 *
 * The shared package has no `"type": "module"`, so when Node/tsx load
 * `@songmate/shared` (src/index.ts) it is treated as CommonJS and the
 * `export * from './x.ts'` re-exports are not visible as named ESM exports.
 * Importing the individual source files works, so the API goes through here.
 * If shared ever adds `"type": "module"`, this file can re-export from
 * '@songmate/shared' instead and nothing else needs to change.
 */
export type * from '@songmate/shared/src/types.ts';
export * from '@songmate/shared/src/music.ts';
export * from '@songmate/shared/src/scoring.ts';
export { buildLines, draftSong, relayoutSong, topicFrom, mockSongs, MOODS, GENRES, LANGUAGES, RHYTHMS, INSTRUMENTS, GHAZAL_GENRES } from '@songmate/shared/src/mock.ts';
