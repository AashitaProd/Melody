-- When each word of a lyric line is sung, measured from the song's vocal (music/timing.ts placeWords).
-- LineWord[]: [{ startMs, endMs }], one per word of `text` split on spaces. Null on songs timed
-- before this, and when the words could not be measured: the apps estimate them then.
alter table song_lines add column words jsonb;
