-- Voice-test consent recording: the user reading the consent phrase, uploaded with
-- PUT /api/profile/voice/consent-audio (stored under the `consent/` storage prefix).
-- Null until the client uploads one; replaced (old file deleted) on re-upload and removed with the profile.
alter table voice_profiles add column consent_audio_url text check (char_length(consent_audio_url) <= 2048);
