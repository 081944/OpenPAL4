# Video playback boundary

`MoviePlayer` is the narrow playback interface used by the SDL ChapterHost
media coordinator. It owns decoding, frame production and pause/speed state;
the coordinator owns archive selection, script completion and graphics handoff.
The SDL Vulkan build selects one factory. Windows and Linux use libmpv;
Android, iOS, macOS and Switch use the FFmpeg Bink adapter. The latter reads
the package member directly and mixes the movie into SDL_mixer. It can own
the output for standalone playback, but must reuse an existing game mixer.
Destruction removes the movie callback before freeing its audio stream and
before the coordinator restores scene audio.
