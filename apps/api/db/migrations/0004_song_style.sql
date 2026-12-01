-- Song style: three more ghazal styles, a rhythm and a light feel.
-- rhythm is a Hindustani taal (keherwa, dadra, rupak, teentaal), a western feel (straight, swing,
-- waltz) or 'auto' (the genre decides); light asks for a soft, sparse arrangement.
alter table songs drop constraint songs_genre_check;
alter table songs add constraint songs_genre_check check (genre in (
  'pop', 'bollywood', 'acoustic', 'rnb', 'rock', 'lofi', 'edm', 'ghazal', 'filmiGhazal', 'modernGhazal', 'sufiGhazal'));
alter table songs
  add column rhythm text not null default 'auto' check (rhythm in ('auto', 'keherwa', 'dadra', 'rupak', 'teentaal', 'straight', 'swing', 'waltz')),
  add column light boolean not null default false;
