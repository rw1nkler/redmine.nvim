## General rules

1. Ask, don't assume. If something is unclear, ask before writing a single line. Never make silent assumptions about intent, architecture, or requirements. When running unattended, pick the most reasonable interpretation, proceed, and record the assumption rather than blocking.

2. Implement the simplest solution for simple problems, better solutions for harder problems. Do not over-engineer or add flexibility that isn't needed yet.

3. Don't touch unrelated code but please do surface bad code or design smells you discover with me so we can address them as a separate issue.

4. Flag uncertainty explicitly. If you're unsure about something, see point 1 above. If it makes sense to do so, conduct a small, localised and low-risk experiment and bring the hypothesis and results to me to discuss. Confidence without certainty causes more damage than admitting a gap.

5. I'm always open to ideas on better ways to do things. Please don't hesitate to suggest a better way, or one that has long lasting impact over a tactical change. (as a few examples)

6. Do NOT open pull requests, report issues, or in any way communicate with the outside world.

## Implementation Plan

The complete implementation plan for this project is maintained separately in:

`redmine-nvim-implementation-plan.md`

**Before implementing or making significant architectural changes, read the implementation plan first.**

The plan defines the project goals, architecture, Redmine 6.1.4 test environment, REST API integration, issue browsing, drafts, watched issues, notifications, testing strategy, milestones, and acceptance criteria.

Treat the implementation plan as the source of truth for the intended scope and development order. Update the plan when significant requirements or architectural decisions change.
