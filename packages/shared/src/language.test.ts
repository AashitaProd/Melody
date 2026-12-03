import { test } from 'node:test';
import assert from 'node:assert/strict';
import { isHindi } from './language.ts';

test('isHindi: Hindi in Devanagari', () => {
  for (const t of ['मुझे अपने पुराने दोस्तों की याद आती है', 'दिल', 'पहली बारिश और चाय, Mumbai में']) assert.ok(isHindi(t), t);
});

test('isHindi: spoken Hindi that came back in Urdu script', () => {
  assert.ok(isHindi('مجھے تمہاری یاد آتی ہے'));
});

test('isHindi: Hindi in English letters, as people type it', () => {
  for (const t of [
    'mujhe tumhari yaad aati hai',
    'Meri maa ke liye ek gaana, unki chai aur subah ki baatein',
    'pehli baarish mein hum mile the',
    'bachpan ke dost ki yaad, school ke din',
    'Main apne ghar se bahut door hoon',
  ])
    assert.ok(isHindi(t), t);
});

test('isHindi: English stays English, also with a Hindi word or name in it', () => {
  for (const t of [
    '',
    'hai',
    'Missing my best friend who moved to another city',
    'Late-night drives with you and old songs on the radio',
    'Monsoon evening, chai, and the first time we met',
    'Finally believing in myself after a hard year',
    'One tab open, jab and hook, the din of the crowd, a blue hue',
    'My dil belongs to the girl I met in Mumbai last summer',
    'The main thing is to hum in the rain, par for the course, are you with me',
  ])
    assert.ok(!isHindi(t), t);
});
