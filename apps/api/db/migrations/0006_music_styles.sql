-- 25 more song styles (Bollywood, Sufi, folk, classical, devotional and western).
alter table songs drop constraint songs_genre_check;
alter table songs add constraint songs_genre_check check (genre in (
  'pop', 'dancePop', 'edm', 'house', 'disco',
  'bollywood', 'bollywoodRomantic', 'bollywoodDance', 'bollywood90s', 'retroBollywood',
  'ghazal', 'filmiGhazal', 'modernGhazal', 'sufiGhazal', 'qawwali', 'sufiRock',
  'bhangra', 'punjabiPop', 'garba', 'rajasthaniFolk', 'baul', 'indieFolk',
  'hindustani', 'thumri', 'bhajan', 'indianFusion',
  'rock', 'softRock', 'acoustic', 'country', 'blues',
  'lofi', 'rnb', 'hipHop', 'jazz', 'reggae'));
