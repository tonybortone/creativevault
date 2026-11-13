"use client";

import { Play } from "lucide-react";
import { PLAY_FILM_EVENT } from "@/lib/film";

/** "Watch the film": scrolls to the player and starts the film. */
export function WatchFilmButton() {
  return (
    <button
      type="button"
      onClick={() => window.dispatchEvent(new Event(PLAY_FILM_EVENT))}
      className="type-label inline-flex min-h-11 items-center justify-center gap-1.5 rounded-pill px-2.5 py-2 text-fg transition-colors duration-500 ease-spring hover:bg-control focus-visible:bg-control"
    >
      <Play size={16} strokeWidth={2} aria-hidden="true" />
      Watch the film
    </button>
  );
}
