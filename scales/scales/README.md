# Guitar scales app for the Sticky

I built this because I realised how often I go looking things up just to find something new to learn on the guitar. Which scale, where the notes are, which chord fits. Now it all lives in one place on a device that fits in my pocket.

## What it looks like
These are photos from my Sticky, running in landscape.

**A minor blues, dots.** The whole neck, with the root as a filled dot. The Label button switches to note names or degrees.

![A minor blues on the neck, dots](images/minor-blues-dots.jpg)

**Same scale, note names.** Handy when you want to know exactly what you are playing.

![A minor blues on the neck, note names](images/minor-blues-notes.jpg)

**Scale picker.** 27 scales in groups: blues and core, modes, minor, jazz, classical and flamenco.

![Scale picker](images/scale-picker.jpg)

**Tuning picker.** Standard, drop D, half step down, the open tunings and DADGAD, so the blues players are covered.

![Tuning picker](images/tuning-picker.jpg)

**Triad finder.** Pick a string set and an inversion and it shows the three notes with the frets to play. Here it is A minor, root position, on the 5-4-3 strings.

![Triad finder showing A minor on strings 5-4-3](images/triad-finder.jpg)

## Install
1. Copy `scales.lua` to the root of the SD card.
2. Optional: copy `add_scales_tile.lua` to the SD card and run it once (`lua /add_scales_tile.lua`) to add a Scales tile to the Apps launcher page. It uses the first free cell, backs up the launcher file first, and is safe to re-run.
3. Run it with `lua /scales.lua` or tap the tile.

Settings are saved in `/scales/cfg.txt`. Written for the Seeed reTerminal Sticky running SolarOS.


## Main screen
- Whole fretboard for a root and scale. Filled dot = root.
- **Root** and **scale** buttons at the top. Scales are grouped: blues and core, modes, minor, jazz, classical, flamenco.
- **Label**: dots, note names, or degrees (1 b3 5).
- **12-24**: flip to the upper frets.
- **Pos**, **Chords**, **Key**, **More** open the other screens.

## Pos (positions)
One playing position at a time, < and > to move through them. Fing shows finger numbers (index on the lowest fret). The strip at the bottom shows where it sits on the neck.

## Key
Pick a key and a style (major, minor, blues, jazz, flamenco, classical). Each row is a chord and the scale that fits it. Tap the chord for its tones, tap the scale name to see the scale.

## Chords
Pick a root and chord type (major, minor, dim, aug, sus2, sus4, dom 7, maj 7, min 7, m7b5, dim 7). Chord tones show on the neck. "Scale: on" adds the notes of the scale you were viewing as small rings.

## Triads and Cards
- **Triads**: three notes on three neighbouring strings. Choose the string set (6-5-4 is the lowest three strings, 3-2-1 the highest) and Root, 1st or 2nd inversion. `x x x 5 4 3` means skip the three low strings, then play frets 5, 4, 3 on the top three. Octave + moves it 12 frets up.
- **Cards**: all three inversions side by side. Tap one to open it.

## More
Tuning (standard, drop D, half step down, open G, D, E, A, C, DADGAD), left or right hand, sharps or flats, Help, Quit.

## Quick reminders
- Minor pentatonic box 1 sits on the root fret: root at the 5th fret = A minor.
- Triad 1st inversion starts on the 3rd, 2nd inversion starts on the 5th.
- Degrees: b3 is the minor third, b7 the flat seventh, d7 the diminished seventh.
