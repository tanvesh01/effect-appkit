export interface StyleWire {
    alignment?:    StyleAlignment;
    border?:       StyleBorder;
    cornerRadius?: number;
    fill?:         StyleColor;
    foreground?:   StyleColor;
    padding?:      number;
    spacing?:      number;
    textStyle?:    StyleText;
    tint?:         StyleColor;
}

export type StyleAlignment = "leading" | "center" | "trailing" | "top" | "bottom";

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

export type StyleText = "body" | "headline" | "subheadline" | "caption" | "title";
