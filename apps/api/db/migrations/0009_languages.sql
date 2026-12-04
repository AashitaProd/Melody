-- 7 more song languages.
alter table songs drop constraint songs_language_check;
alter table songs add constraint songs_language_check check (language in (
  'english', 'hindi', 'hinglish', 'punjabi', 'urdu', 'bengali', 'tamil', 'telugu', 'nepali', 'spanish', 'french'));
