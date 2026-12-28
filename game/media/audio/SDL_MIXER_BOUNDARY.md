# SDL mixer boundary

`Audio` receives initial volume values, a trace sink, and callbacks for the
current sound and music owners. The SDL application assembles these bindings
from its ChapterHost; the host and its callbacks must outlive the mixer. Sound
ownership and generation are read dynamically so scene replacement cannot
complete or stop a sample belonging to a newer owner. Music completion retains
the generation captured at playback start.

## Music and sound layouts

The title and gameplay use [MusicLibrary](music_asset.cpp) to look up the
original MP3 leaf name. For example, `p01-1.mp3` resolves to the flat
`p01-1.smp` member of `gamedata/Music.cpk`, then to `p01-1.mp3` inside that
SMP. The outer member must be the unmodified, uncompressed, unencrypted SMP.
The nested [PackageReader](../../core/resources/package.cpp) borrows the same
file and bounds its seeks to that member. It never unpacks the full CPK.
Original SMP codecs are unchanged.

An absent CPK or missing SMP falls back to `gamedata/Music/<track>.smp`.
Corruption of a present archive or member is an error, not a fallback.
The RW Miles adapter shares the packed lookup and retains its native loose
SMP path. The SDL cache still holds at most three extracted tracks and 12 MiB,
keyed by backing file, modification time, length and track name. It holds no
mixer or playback state. Sound effects and dialogue use the independent
`PALSound.cpk` / `PALSound/` lookup; either directory can be packed alone.

Build `pal4_music_asset_contract` on a desktop host. With no arguments it
uses synthetic fixtures; pass a directory containing both audio CPKs to check
the title, every SMP and a sound effect. An optional second argument is an
original `gamedata` directory with loose SMPs for byte-for-byte comparison.
This checks resource resolution and extraction, not speaker playback.

## Spatial audio failure reports

The original PC game uses Miles (see `native_miles_3d_listener_original_tests.cpp`).
The portable field and combat paths use OpenAL Soft for spatial WAVs, including
footsteps. Switch mixes the loopback output into SDL_mixer, but an OpenAL
error is not an MP3 playback status. A preceding music, dialogue or script
event alone does not identify the failed sound.

`OpenAL operation failed` includes the operation, AL name and hex code, and
the number of voices tracked by that backend. Voice operations also identify
the generation, handle and WAV member. Normal stop and completion check for
release errors before the next voice is processed. Destruction and rollback
remain non-throwing.

Run `pal4_openal_sound_3d_contract` with `ALSOFT_DRIVERS=null` on desktop to
exercise source exhaustion and retry against the pinned OpenAL Soft library.
This checks diagnostic attribution, not the cause of older unlabelled reports.
