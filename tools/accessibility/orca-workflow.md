# Stock Orca Workflow Evidence

This is a manual evidence template, not a protocol result. Do not mark a row passed
from D-Bus events, a compositor-injected key, or an automated SDL scenario.
Use a disposable Euclid user database and a private accessibility bus where possible;
never restart or modify running desktop accessibility services.

## Session

- Date and operator:
- Euclid commit and debug binary:
- Linux distribution, compositor, SDL video driver and display scale:
- Orca version and speech backend/voice:
- AT-SPI bus: private / desktop (record address only if safe):
- Physical keyboard model and layout:
- Recording path under `.build/` or `bin/` (optional):
- Overall stock-Orca status: `untested` / `passed` / `failed` / `partial`

## Checklist

Record each layer separately. `untested` is valid; never infer it from another layer.

| Workflow | Protocol observation | Physical keyboard delivery | Stock Orca speech / commands | Result |
| --- | --- | --- | --- | --- |
| Search editable text, selection and Tree relation | | | | untested |
| Tree expansion, selection and scrolling | | | | untested |
| Alt+Up/Down reorder and stable item identity | | | | untested |
| Collection rename: Enter commit, Escape cancel, invalid name focus | | | | untested |
| Context menu and in-menu delete confirmation / quiet period | | | | untested |
| World Board Name-first focus, Tab to Notes, Save help and restoration | | | | untested |
| Filter, retirement and popup-close stale targets | | | | untested |

For each row, record the exact action, observed speech or command, timing if relevant,
and whether the result was expected. Distinguish protocol success from physical key
delivery and from Orca speech/navigation. Do not infer speech from `PropertyChange`,
focus events, or an accessible name.

## Handoff

1. Start from a disposable Library with two collections and a Point placement.
2. Use the physical keyboard for Search, Tree navigation, Alt+Up/Down, F2/Enter/Escape,
   Shift+F10, and the Board Name → Notes → Save route.
3. Confirm that invalid rename keeps editor focus and successful/cancelled rename
   restores the exact row; confirm that a repeated delete activation during the quiet
   period does not delete.
4. Record speech verbatim when possible, including announcement timing and any
   navigation failure. Record no speech as no speech, not as protocol failure.
5. Preserve any recording under `.build/` or `bin/`; never overwrite developer data.

Protocol-only evidence from `accessibility-workflow` does not populate this checklist.
