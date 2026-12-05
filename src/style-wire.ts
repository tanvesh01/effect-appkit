export interface StyleWire {
    alignment?:              StyleAlignment;
    aspectRatio?:            AspectRatio;
    blur?:                   StyleBlur;
    border?:                 StyleBorder;
    brightness?:             number;
    clipped?:                StyleClip;
    contrast?:               number;
    cornerRadius?:           number;
    editorBackgroundHidden?: boolean;
    fill?:                   StyleColor;
    fixedSize?:              FixedSize;
    foreground?:             StyleColor;
    frameAlignment?:         StyleAlignment;
    grayscale?:              number;
    gridCellColumns?:        number;
    height?:                 number;
    idealHeight?:            number;
    idealWidth?:             number;
    layoutPriority?:         number;
    maxHeight?:              FrameLimit;
    maxWidth?:               FrameLimit;
    minHeight?:              number;
    minWidth?:               number;
    opacity?:                number;
    padding?:                Padding;
    saturation?:             number;
    spacing?:                number;
    textInset?:              number;
    textStyle?:              StyleText;
    tint?:                   StyleColor;
    width?:                  number;
    zIndex?:                 number;
}

export type StyleAlignment = "topLeading" | "top" | "topTrailing" | "leading" | "center" | "trailing" | "bottomLeading" | "bottom" | "bottomTrailing";

export type AspectRatio = StyleAspectRatio | StyleContentMode;

export interface StyleAspectRatio {
    contentMode: StyleContentMode;
    ratio?:      number;
}

export type StyleContentMode = "fit" | "fill";

export interface StyleBlur {
    opaque?: boolean;
    radius:  number;
}

export interface StyleBorder {
    color: StyleColor;
    width: number;
}

export type StyleColor = StylePalette | StyleRole;

export interface StylePalette {
    dark:  string;
    light: string;
}

export type StyleRole = "primary" | "secondary" | "accent";

export interface StyleClip {
    antialiased?: boolean;
}

export type FixedSize = boolean | StyleFixedAxes;

export interface StyleFixedAxes {
    horizontal: boolean;
    vertical:   boolean;
}

export type FrameLimit = number | FrameLimitEnum;

export type FrameLimitEnum = "fill";

export type Padding = StyleInsets | number;

export interface StyleInsets {
    bottom?:   number;
    leading?:  number;
    top?:      number;
    trailing?: number;
}

export type StyleText = "largeTitle" | "title" | "title2" | "title3" | "headline" | "subheadline" | "body" | "callout" | "footnote" | "caption" | "caption2";
