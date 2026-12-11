// Omarchy producer input. setup.sh installs it under ~/.config/omarchy/themed/
// and links the rendered palette from ~/.local/state/omarchy/current/theme/.
// ANSI colors have no Material roles; the menu applies ROFI_THEME_OPACITY.
@theme "hyprltm-net"

* {
    background: {{ background }};
    foreground: {{ foreground }};

    // The field and the row share Omarchy's selection tone. The track is a step
    // below the page and the handle is the brightest ink: the selection tone
    // doubles as color8, so pointing the handle at anything gray would put it on
    // the same color as the track and read as one strip with no position marker.
    window-frame: {{ muted }};
    search-field: {{ selection }};
    search-field-text: {{ bright_foreground }};
    selected-row: {{ selection }};
    selected-row-text: {{ bright_foreground }};
    scrollbar-track: {{ dark_background }};
    scrollbar-handle: {{ bright_foreground }};

    // The prompt is real text and takes the same ink as a row. The placeholder
    // is the hint rung: muted also resolves to color8, so the placeholder uses
    // light_foreground to stay distinct on the field.
    prompt: {{ bright_foreground }};
    placeholder: {{ light_foreground }};

    accent: {{ cyan }};

    message-background: transparent;
    message-border: {{ blue }};
    message-text: {{ blue }};
    error-message: {{ red }};
    warning-message: {{ yellow }};
    success-message: {{ green }};
    info-message: {{ blue }};
}
