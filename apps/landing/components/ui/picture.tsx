import { cn } from "@/lib/cn";

/**
 * A product shot served as AVIF with a WebP fallback.
 * `name` is the file name in public/images without extension. When `hasHalf` is set,
 * a half size `-1x` file exists too and is offered to narrow screens through srcset.
 */
export function Picture({
  name,
  alt,
  width,
  height,
  hasHalf = false,
  sizes,
  priority = false,
  className,
  imgClassName,
}: {
  name: string;
  alt: string;
  /** Intrinsic size of the full file in pixels (the 2x export). */
  width: number;
  height: number;
  hasHalf?: boolean;
  sizes?: string;
  priority?: boolean;
  className?: string;
  imgClassName?: string;
}) {
  const src = (ext: string) =>
    hasHalf
      ? `/images/${name}-1x.${ext} ${Math.round(width / 2)}w, /images/${name}.${ext} ${width}w`
      : `/images/${name}.${ext}`;

  return (
    <picture className={cn("block", className)}>
      <source type="image/avif" srcSet={src("avif")} sizes={hasHalf ? sizes : undefined} />
      <source type="image/webp" srcSet={src("webp")} sizes={hasHalf ? sizes : undefined} />
      <img
        src={`/images/${name}.webp`}
        alt={alt}
        width={width}
        height={height}
        loading={priority ? "eager" : "lazy"}
        fetchPriority={priority ? "high" : "auto"}
        decoding="async"
        draggable={false}
        className={cn("block h-auto w-full", imgClassName)}
      />
    </picture>
  );
}
