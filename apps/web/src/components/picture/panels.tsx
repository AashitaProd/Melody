"use client";

import { SHAYARI_FONTS, type ShayariFontId } from "@/lib/shayariFonts";
import type { Backdrop } from "@/lib/pictureText";
import { Segmented, cx } from "@/components/ui";
import { MenuSection, PANEL_COLORS, Slider, Swatches, TEXT_COLORS } from "@/components/picture/controls";

/** The Font menu: the style (family), the size and the colour of the words. */
export function FontPanel({
  fonts,
  font,
  onFont,
  size,
  onSize,
  color,
  onColor,
}: {
  fonts: ShayariFontId[];
  font: ShayariFontId;
  onFont: (f: ShayariFontId) => void;
  size: number;
  onSize: (v: number) => void;
  color: string | null;
  onColor: (c: string | null) => void;
}) {
  return (
    <>
      <MenuSection title="Style">
        <div role="group" aria-label="Font style" className="grid grid-cols-3 gap-2">
          {fonts.map((f) => (
            <button
              key={f}
              type="button"
              aria-pressed={font === f}
              onClick={() => onFont(f)}
              className={cx("flex min-h-16 flex-col items-center justify-center rounded-[14px] px-2 py-2 transition-colors", font === f ? "bg-accent/10 text-accent ring-2 ring-accent" : "bg-card hover:bg-card-hover dark:bg-bg")}
            >
              <span className="text-xl" style={{ fontFamily: SHAYARI_FONTS[f].family ?? undefined, lineHeight: SHAYARI_FONTS[f].lineHeight }}>
                {SHAYARI_FONTS[f].sample}
              </span>
              <span className="text-[12px] text-muted">{SHAYARI_FONTS[f].label}</span>
            </button>
          ))}
        </div>
      </MenuSection>
      <MenuSection title="Size">
        <Slider label="Text size" value={size} min={60} max={100} onChange={onSize} low="Smaller" high="Biggest that fits" />
      </MenuSection>
      <MenuSection title="Colour">
        <Swatches label="Text colour" value={color} onChange={onColor} colors={TEXT_COLORS} auto="Auto" />
      </MenuSection>
    </>
  );
}

/** The Filters menu: the photo's blur and light, and what stands behind the words. */
export function FilterPanel({
  blur,
  onBlur,
  light,
  onLight,
  backdrop,
  onBackdrop,
  backdropColor,
  onBackdropColor,
}: {
  /** Left out when there is no photo to blur. */
  blur?: number;
  onBlur?: (v: number) => void;
  light: number;
  onLight: (v: number) => void;
  /** Left out when there is no photo (the words need no panel on a drawn background). */
  backdrop?: Backdrop;
  onBackdrop?: (b: Backdrop) => void;
  backdropColor?: string;
  onBackdropColor?: (c: string) => void;
}) {
  return (
    <>
      <MenuSection title={blur === undefined ? "Background" : "Photo"}>
        <div className="space-y-4">
          {blur !== undefined && onBlur && <Slider label="Blur" value={blur} onChange={onBlur} low="Sharp" high="Blurred" />}
          <Slider label="Light" value={light} onChange={onLight} low="Dark" high="Light" />
        </div>
      </MenuSection>
      {backdrop && onBackdrop && (
        <MenuSection title="Behind the words">
          <Segmented
            label="Behind the words"
            value={backdrop}
            onChange={onBackdrop}
            options={[
              { value: "none", label: "Nothing", caption: "Words on the photo" },
              { value: "opaque", label: "Opaque", caption: "A solid panel" },
            ]}
          />
          {backdrop === "opaque" && backdropColor && onBackdropColor && (
            <div className="mt-3">
              <Swatches label="Panel colour" value={backdropColor} onChange={(c) => c && onBackdropColor(c)} colors={PANEL_COLORS} />
            </div>
          )}
        </MenuSection>
      )}
    </>
  );
}
