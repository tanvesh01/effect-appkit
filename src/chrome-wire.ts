export interface ChromeWire {
    menu:    ChromeMenu;
    picker:  ChromePicker;
    toolbar: ChromeToolbar;
    [property: string]: unknown;
}

export interface ChromeMenu {
    items:        ChromeItem[];
    systemImage?: string;
    title:        string;
}

export interface ChromeItem {
    checked?:     boolean;
    disabled?:    boolean;
    id:           string;
    systemImage?: string;
    title:        string;
}

export interface ChromePicker {
    adaptiveSegmented?: boolean;
    items:              ChromeItem[];
    selection:          string;
    title:              string;
}

export interface ChromeToolbar {
    hiddenBackground?: boolean;
    items:             ChromeItem[];
    navigation?:       boolean;
}
