# Clipboard

This write-only Luau module copies plain text to the user's clipboard.
Add the following input to a game's `package.json` under `games/<game>/`.

```json
{
    "inputs": {
        "clipboard": "../../packages/clipboard/v0/clipboard.luau"
    }
}
```

Use `is_available()` to decide whether to show a copy button. Call `copy(text)`
in the button's callback and handle a `false` result.

```luau
local clipboard = import("clipboard")
local show_button = clipboard.is_available()

local function on_copy(): boolean
    return clipboard.copy("Example")
end
```

On Linux the module tries `wl-copy` when `WAYLAND_DISPLAY` is set, then
`xclip` and `xsel` when `DISPLAY` is set. Only absolute executable paths in
the launcher's PATH are eligible. Flatpak users need the tools inside the
sandbox. The module never installs tools or invokes a host escape.

`is_available()` checks for an eligible executable without writing to the
clipboard. A display can still be unreachable. If a copy command fails,
`copy(text)` tries the next eligible tool and stops at the first successful
exit. It returns `false` if all attempts fail, the process API is unavailable,
or the input is empty, contains a NUL byte or is not a string.

Only this module needs the process API. Fixed shell commands check executable
permissions and redirect output from background clipboard owners. Text is
passed on stdin only. Clipboard managers may retain it. Ask before copying
sensitive data. A future native backend can use the same interface while
keeping the process fallback for older launchers.

Licensed under GPL-3.0-or-later. Generative AI (OpenAI Codex) assisted with
the implementation, tests and documentation.
