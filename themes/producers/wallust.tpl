// wallust producer input (Jinja2 subset). setup.sh installs it under
// ~/.config/wallust/templates/. ANSI slots have no semantic roles; the menu
// applies ROFI_THEME_OPACITY (default 94).
@theme "hyprltm-net"

* {
    background: {{ background }};
    foreground: {{ foreground }};

    // The frame, field, row, and scrollbar handle share the raised color8 tone.
    window-frame: {{ color8 }};
    search-field: {{ color8 }};
    search-field-text: {{ background }};
    selected-row: {{ color8 }};
    selected-row-text: {{ background }};
    scrollbar-track: {{ background }};
    scrollbar-handle: {{ color8 }};

    prompt: {{ background }};
    placeholder: {{ background }};

    accent: {{ color6 }};

    message-background: transparent;
    message-border: {{ foreground }};
    message-text: {{ foreground }};
    error-message: {{ foreground }};
    warning-message: {{ foreground }};
    success-message: {{ foreground }};
    info-message: {{ foreground }};
}
