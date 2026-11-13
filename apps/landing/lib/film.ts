/**
 * The film in the hero.
 *
 * The real film (a 40 s screen recording) is not made yet. film.mp4 is a stand-in built from the
 * product shots by scripts/make-film.sh, with the same length and the same five chapters, so the
 * chapters and captions below stay valid. Replace the two video files when the recording exists.
 */
export const FILM = {
  sources: [{ src: "/media/film.mp4", type: "video/mp4" }],
  /** Muted 8 s preview loop: the first chapter. */
  preview: { src: "/media/film-preview.mp4", type: "video/mp4" },
  captions: "/media/film.en.vtt",
  chapterTrack: "/media/film.chapters.vtt",
  durationLabel: "0:40",
  chapters: [
    { time: 0, label: "0:00", title: "Hover a part", image: "chapter-1" },
    { time: 8, label: "0:08", title: "Record its motion", image: "chapter-2" },
    { time: 16, label: "0:16", title: "Saved with its parts", image: "chapter-3" },
    { time: 24, label: "0:24", title: "Find it in your library", image: "chapter-4" },
    { time: 32, label: "0:32", title: "Copy it for your AI", image: "chapter-5" },
  ],
} as const;

/** The preview starts after the intro timeline, once the toast in the poster has left (spec section 3). */
export const PREVIEW_DELAY_MS = 6500;

/** Window event fired by "Watch the film" so the player can scroll into view and start. */
export const PLAY_FILM_EVENT = "creativevault:play-film";
