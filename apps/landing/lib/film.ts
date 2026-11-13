/**
 * The film in the hero.
 *
 * The real film (40 s, five chapters, WebVTT captions) is not recorded yet. Until then the player
 * plays a stand-in: the 8 s hero intro clip exported from Figma (Motion / Hero intro, 88:9946).
 * Swap `sources` and set `duration` to 40 when the film exists; chapters and captions are ready.
 */
export const FILM = {
  sources: [{ src: "/media/hero-intro.mp4", type: "video/mp4" }],
  captions: "/media/film.en.vtt",
  chapterTrack: "/media/film.chapters.vtt",
  /** Shown on the poster: the length of the real film. */
  durationLabel: "0:40",
  chapters: [
    { time: 0, label: "0:00", title: "Hover a part", image: "chapter-1" },
    { time: 8, label: "0:08", title: "Record its motion", image: "chapter-2" },
    { time: 16, label: "0:16", title: "Saved with its parts", image: "chapter-3" },
    { time: 24, label: "0:24", title: "Find it in your library", image: "chapter-4" },
    { time: 32, label: "0:32", title: "Copy it for your AI", image: "chapter-5" },
  ],
} as const;

/** Window event fired by "Watch the film" so the player can scroll into view and start. */
export const PLAY_FILM_EVENT = "creativevault:play-film";
