## General rules

1. Ask, don't assume. If something is unclear, ask before writing a single line. Never make silent assumptions about intent, architecture, or requirements. When running unattended, pick the most reasonable interpretation, proceed, and record the assumption rather than blocking.

2. Implement the simplest solution for simple problems, better solutions for harder problems. Do not over-engineer or add flexibility that isn't needed yet.

3. Don't touch unrelated code but please do surface bad code or design smells you discover with me so we can address them as a separate issue.

4. Flag uncertainty explicitly. If you're unsure about something, see point 1 above. If it makes sense to do so, conduct a small, localised and low-risk experiment and bring the hypothesis and results to me to discuss. Confidence without certainty causes more damage than admitting a gap.

5. I'm always open to ideas on better ways to do things. Please don't hesitate to suggest a better way, or one that has long lasting impact over a tactical change. (as a few examples)

6. Do NOT open pull requests, report issues, or in any way communicate with the outside world.

## Project Reference

The plugin is past its original build-out; there is no separate implementation plan anymore. `doc/redmine.txt` (also readable via `:help redmine`) and `README.md` are the current source of truth for scope, configuration, commands, and keymaps -- keep them in sync with the code.

Before making a significant architectural change, verify actual behavior against the real Redmine REST API (e.g. via `test/redmine/`) rather than assuming it -- this codebase has repeatedly found that Redmine's documented behavior and its actual behavior diverge (see e.g. the status_id-on-create comment in `lua/redmine/ui/new_issue.lua`).
