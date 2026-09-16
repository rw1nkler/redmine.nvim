# redmine.nvim — Implementation Plan

## 1. Goal

Build a lightweight Neovim client for Redmine aimed at programmers who work primarily from the command line.

The plugin should make it convenient to:

- browse relevant Redmine issues
- open and read an issue and its journal
- add notes
- edit existing notes when supported
- maintain local drafts without sending them
- watch selected issues
- visually indicate when watched issues have been updated
- list all open issues for a project when explicitly requested

Redmine must remain the **source of truth**.

The plugin must NOT maintain a local copy/cache of Redmine issues or journals.

There is **no AI functionality** in the plugin.

---

## 2. Core UX

The main command:

    :Redmine

should open a lightweight issue picker.

The normal/default view should **not** show every issue in a project.

Useful default views:

    My open issues
    Watched issues
    Recently updated
    Assigned to me

Additional commands:

    :RedmineProject
    :RedmineProjectOpen
    :RedmineWatched
    :RedmineSearch

The user should explicitly request the potentially large project-wide list:

    :RedmineProjectOpen

which displays all open issues belonging to the selected project.

---

## 3. Authentication

The user's Redmine installation requires two authentication layers:

1. HTTP Basic Authentication at the front-end.
2. Redmine API key authentication.

The following has been verified to work:

    curl -u "$REDMINE_USER:$REDMINE_PASSWORD" \
         -H "X-Redmine-API-Key: $REDMINE_API_KEY" \
         "$REDMINE/issues.json"

The plugin should support this authentication combination.

Do not store credentials directly in plugin configuration or source code.

Prefer environment variables initially:

    REDMINE_URL
    REDMINE_USER
    REDMINE_PASSWORD
    REDMINE_API_KEY

The authentication implementation should be isolated behind an API client interface so another authentication mechanism can be added later without changing the UI.

In addition to literal env vars, each of REDMINE_URL, REDMINE_USER, REDMINE_PASSWORD, REDMINE_API_KEY can instead be supplied via a `*_CMD` counterpart (REDMINE_URL_CMD, REDMINE_USER_CMD, REDMINE_PASSWORD_CMD, REDMINE_API_KEY_CMD) or the matching `setup()` option (`url_cmd`, `user_cmd`, `password_cmd`, `api_key_cmd`): a shell command whose trimmed stdout is used as the value, so the secret (or an internal hostname) itself never has to sit in a dotfile. Resolved once per session and cached in memory; never logged or written to disk. A literal value always wins over its `_cmd` counterpart if both are set.

For a secret-store CLI that's slow to start up (e.g. Bitwarden's `bw`), REDMINE_CREDENTIALS_CMD / `credentials_cmd` runs a single command that prints one JSON object covering any of url/user/password/api_key, invoked at most once per session regardless of how many fields pull from it -- avoiding four separate slow process spawns. It only fills in a field with neither a literal value nor its own `*_cmd`.

The implementation must never log:

- passwords
- API keys
- Authorization headers

---

# 4. Architecture

Keep the architecture small.

Suggested structure:

    lua/redmine/
        init.lua
        config.lua

        api/
            client.lua
            issues.lua
            journals.lua
            projects.lua

        ui/
            picker.lua
            issue.lua
            journal.lua
            drafts.lua
            watched.lua

        storage/
            drafts.lua
            watches.lua

        commands.lua

    test/
        redmine/
            compose.yml
            README.md
            seed/
            scripts/
                setup.sh
                reset.sh
                seed.sh
                test-api.sh

The exact structure can change if a simpler design is appropriate.

Important separation:

    Nvim UI
        |
        v
    Redmine API client
        |
        v
    Redmine

    Local storage
        |
        +-- drafts
        |
        +-- watch metadata

There should be **no local issue/journal database**.

---

# 5. Local Redmine Integration Environment

The implementation must include a reproducible local Redmine instance used for development and integration testing.

## 5.1 Target version

    Redmine 6.1.4

Redmine 6.1.4 is the baseline supported Redmine version for development and testing.

The local instance exists so the implementation can be tested against a real Redmine server rather than mocked API responses.

## 5.2 Requirements

Claude should be able to:

1. Start the local Redmine instance.
2. Create/reset test data.
3. Configure API access.
4. Run the plugin against it.
5. Exercise the REST API.
6. Verify behavior automatically where practical.
7. Stop/reset the environment.

The local environment should be disposable.

The implementation must not require access to the user's production Redmine during development.

---

## 5.3 Containerized environment

Prefer Docker/Podman for reproducibility.

Suggested structure:

    test/
        redmine/
            compose.yml
            README.md
            seed/
            scripts/
                setup.sh
                reset.sh
                seed.sh
                test-api.sh

The exact structure can change if a cleaner approach is found.

The environment should include:

    Redmine 6.1.4
    Database

Use a database officially supported by Redmine 6.1.4 and choose the simplest reliable setup for local development.

The entire environment should be startable with a single command, for example:

    docker compose -f test/redmine/compose.yml up -d

---

## 5.4 Test configuration

Create a predictable test Redmine configuration.

The test instance should have:

    Base URL:
    http://localhost:<port>

    Test username:
    developer

    Test password:
    <local-only password>

    API key:
    <local-only API key>

Credentials are only for the disposable local test environment.

Do not reuse or copy production credentials.

The plugin's integration-test configuration should point to the local instance.

For example:

    REDMINE_URL=http://localhost:3000
    REDMINE_USER=developer
    REDMINE_PASSWORD=...
    REDMINE_API_KEY=...

---

## 5.5 Test projects

Seed several projects.

At minimum:

    Redmine.nvim Test Project
    Redmine.nvim Large Project
    Redmine.nvim Empty Project

The main test project should contain enough data to exercise the UI.

Example categories:

    Authentication
    Payments
    Infrastructure
    Documentation

Example trackers:

    Bug
    Feature
    Support

---

## 5.6 Test issues

Seed issues with different states.

Example:

    #1001  Implement OAuth refresh       New
    #1002  Fix token expiration           In Progress
    #1003  Payment timeout                In Progress
    #1004  Improve logging                Resolved
    #1005  Update documentation           Closed
    #1006  Authentication callback        New
    #1007  Retry failed payments          In Progress

Include:

- open issues
- closed issues
- different statuses
- different priorities
- different categories
- different trackers
- different assignees
- different progress percentages

The test project should contain enough issues to test filtering and grouping.

---

## 5.7 Large project

Create a separate project containing enough issues to test pagination.

For example:

    200+ issues

This should allow testing:

    limit
    offset
    total_count

and verifying that:

    :RedmineProjectOpen

really retrieves all matching open issues.

The large result must not be persisted locally.

---

## 5.8 Journal / note test data

Seed issues with multiple journal entries.

For example:

    #1002

    Journal 1:
        developer
        "Started investigating the problem."

    Journal 2:
        another user
        "I can reproduce this on staging."

    Journal 3:
        developer
        "Implemented the initial fix."

Include:

- multiple notes on one issue
- notes from different users
- notes with multiline content
- notes created at different times

This is required to test the issue buffer and journal rendering.

---

## 5.9 Journal editing tests

The local Redmine instance must be used to verify whether the targeted Redmine 6.1.4 API supports the journal-editing behavior required by the plugin.

The implementation must test the actual endpoint and permissions.

Do not assume journal editing works simply because an API endpoint exists.

The test should verify:

    GET journal
        |
        v
    display in Nvim
        |
        v
    edit
        |
        v
    PUT journal
        |
        v
    GET issue again
        |
        v
    verify changed journal

If Redmine 6.1.4 does not permit a particular journal operation under the configured permissions, the plugin should handle that gracefully.

---

## 5.10 API authentication test

The local integration environment must verify the API authentication path independently.

The production installation uses:

    HTTP Basic Auth
    +
    Redmine API key

The local test environment should provide an equivalent authentication configuration if practical.

At minimum, the test suite must verify that the API client correctly sends:

    Authorization: Basic ...
    X-Redmine-API-Key: ...

Do not hard-code credentials into Lua source.

---

## 5.11 Test the actual REST API

Integration tests should use the real Redmine HTTP API.

Do not replace API calls with mocks for the main integration tests.

Tests should cover at least:

    GET /projects.json
    GET /issues.json
    GET /issues/:id.json?include=journals
    PUT /issues/:id.json
    PUT /journals/:id.json

where supported.

Test:

- successful responses
- authentication failures
- nonexistent issues
- invalid parameters
- pagination
- permission errors
- malformed/unexpected responses

---

## 5.12 Automated integration tests

Provide a test command such as:

    make test-integration

or:

    ./test/run-integration.sh

The script should:

1. Start Redmine 6.1.4 if necessary.
2. Wait until Redmine is ready.
3. Create/reset the test database.
4. Seed deterministic test data.
5. Run API/plugin integration tests.
6. Return a non-zero exit code on failure.

Ideally:

    docker compose up
        |
        v
    wait for Redmine
        |
        v
    seed test data
        |
        v
    run tests
        |
        v
    report result

---

## 5.13 Manual smoke-test scenario

Provide a documented manual workflow for testing the complete plugin.

Example:

    1. Start Redmine 6.1.4.
    2. Start Neovim.
    3. Configure redmine.nvim to use localhost.
    4. Run :Redmine.
    5. Open "Redmine.nvim Test Project".
    6. Display My Open Issues.
    7. Display all Open Issues.
    8. Group by Category.
    9. Open issue #1002.
    10. Read its journals.
    11. Create a draft.
    12. Restart Neovim.
    13. Verify the draft remains.
    14. Send the draft.
    15. Add another note.
    16. Edit an existing journal if supported.
    17. Watch #1002.
    18. Modify #1002 through the Redmine web UI.
    19. Refresh/check watched issues.
    20. Verify the visual "updated" indicator.
    21. Open #1002.
    22. Verify the indicator disappears.

Document this in:

    test/redmine/README.md

---

## 5.14 Testing the watch feature

The test environment is especially important for watched issues.

The test should simulate:

    Nvim
      |
      +-- watch #1002
      |
      v
    Redmine

    external modification
      |
      v
    #1002 updated_on changes

    Nvim refresh
      |
      v
    #1002 updated

The test must verify that the plugin does not need a local copy of the issue.

Only:

    issue_id
    last_seen_updated_on

may be stored locally.

The current issue state must always come from Redmine.

---

## 5.15 No production data in tests

The local test environment must never depend on:

- production Redmine
- production API keys
- production credentials
- production issue IDs
- production issue data

All test data must be deterministic and disposable.

---

## 5.16 Compatibility strategy

The first release should target:

    Redmine 6.1.4

as the reference implementation.

Do not add special handling for Redmine 7 unless a requirement actually needs it.

The plugin should avoid relying on functionality introduced after Redmine 6.1.4.

Do **not** design the first version around Redmine 7 webhooks.

The initial watcher must work using REST API checks/polling.

Future Redmine versions can be supported separately.

---

# 6. REST API Client

Implement a generic asynchronous API client.

Required operations initially:

    GET    /projects.json
    GET    /issues.json
    GET    /issues/:id.json?include=journals
    PUT    /issues/:id.json
    PUT    /journals/:id.json

Add other endpoints only when required.

The client should handle:

- HTTP status errors
- authentication errors
- connection failures
- timeouts
- malformed JSON
- Redmine error responses

All network operations must be asynchronous and must not block Neovim.

The HTTP implementation may initially use `curl`, since the user's production authentication path has already been verified with curl.

Keep the HTTP transport isolated so it can be replaced later if necessary.

---

# 7. API Capability Detection

On startup or first use, optionally detect/record capabilities that matter to the plugin.

At minimum investigate:

- Can we list projects?
- Can we list issues?
- Can we retrieve an individual issue?
- Can we retrieve journals using:

    GET /issues/:id.json?include=journals

- Can we update issues?
- Can we add notes?
- Can we edit journal notes?

Do not blindly assume journal editing is available.

If the installed Redmine version/API does not support editing journals, gracefully disable that operation.

Provide:

    :RedmineCapabilities

that displays detected capabilities.

---

# 8. Issue Browser

Implement:

    :Redmine

as the main entry point.

It should provide an issue picker.

Example conceptual UI:

    ┌─ Redmine ─────────────────────────────────────────────┐
    │ > oauth                                               │
    │                                                       │
    │ #1234  Implement OAuth refresh       In Progress 60%  │
    │ #1281  Token expiration handling     New           0%  │
    │                                                       │
    └───────────────────────────────────────────────────────┘

Each result should show useful metadata:

    #1234  Subject                         Status   Progress

Avoid fetching full journals for every issue in the picker.

The picker should primarily use `/issues.json`.

If Telescope is installed, integrate with Telescope.

Otherwise provide a native Neovim picker implementation or use `vim.ui.select`.

Do not make Telescope a hard dependency for basic functionality.

---

# 9. Default Issue Views

Provide several ways to find issues.

## My Open Issues

Use Redmine's issue filters to retrieve issues assigned to the current user and not closed.

    :RedmineMyIssues

## Watched Issues

Show locally configured watched issue IDs.

For each watched issue, query Redmine for its current state.

    :RedmineWatched

## Recently Updated

Use Redmine's `updated_on` filter.

    :RedmineRecent

## Project

Allow choosing a project.

    :RedmineProject

After choosing a project, provide:

    My open issues
    All open issues
    Recently updated
    Search

The default project view should not automatically fetch every issue.

---

# 10. All Open Issues for a Project

Support explicitly requesting all open issues belonging to a project.

Example:

    :RedmineProjectOpen

Flow:

    Select project
        |
        v
    Fetch all open issues
        |
        v
    Handle Redmine pagination
        |
        v
    Display results

The plugin must correctly handle:

    limit
    offset
    total_count

and retrieve all pages.

The potentially large result must not be persisted locally.

Display it through a picker.

---

# 11. Project Grouping

The project issue picker should support grouping.

Initially support:

    Category
    Tracker
    Status
    Priority
    Assignee

Example:

    Authentication (4)
        #1234 Implement OAuth refresh
        #1281 Token expiration
        #1292 OAuth callback
        #1301 SSO support

    Payments (3)
        #1251 Payment timeout
        #1290 Retry failed payments
        #1304 Payment status

    Uncategorized (2)
        #1277 Improve logging
        #1310 Documentation

Grouping should happen in memory after retrieving the relevant issues.

Do not store grouped data.

If the picker library makes hierarchical grouping awkward, provide a group/filter command instead of introducing a complex custom UI.

---

# 12. Issue Buffer

Opening an issue should create a dedicated buffer.

Example:

    #1234 — Implement OAuth refresh
    ────────────────────────────────────────

    Project:     My Project
    Status:      In Progress
    Priority:    Normal
    Assignee:    John
    Progress:    60%

    DESCRIPTION
    ────────────────────────────────────────

    Implement OAuth refresh...

    JOURNAL
    ────────────────────────────────────────

    2026-08-31 14:32  Alice
    Please also handle expired refresh tokens.

    2026-08-31 13:17  John
    Implemented the basic refresh flow.

The buffer should be read-only.

Use buffer-local mappings.

Suggested mappings:

    n       new note
    e       edit journal
    d       edit draft
    w       toggle watching
    r       refresh
    q       close

The issue buffer should contain enough metadata to identify the Redmine issue and journal IDs, but that metadata should be buffer-local/in-memory only.

---

# 13. Refreshing an Issue

Because Redmine is the source of truth, refreshing should always query Redmine.

    r

should perform:

    GET /issues/:id.json?include=journals

and replace the displayed data.

There should be no local journal cache.

---

# 14. Adding a Note

Press:

    n

to open a note buffer.

Example:

    # New Redmine note for #1234
    #
    # Write your note below.
    # Lines beginning with # are ignored.

    Implemented refresh-token handling.

    Still need integration tests.

Saving the buffer must **not** automatically send the note.

Instead:

    :w

should save the content as a local draft.

Provide an explicit action:

    :RedmineSendNote

or:

    S

to send it.

Ask for confirmation:

    Send note to #1234?

    [y] Send
    [n] Cancel

Only after confirmation should the plugin call Redmine.

---

# 15. Local Drafts

Drafts are the **only Redmine-content data that should be persisted locally**.

Store them under:

    vim.fn.stdpath("state") .. "/redmine/drafts/"

For example:

    drafts/
        1234.md
        1251.md

A draft belongs to an issue.

Draft contents should survive:

- closing the buffer
- restarting Neovim
- restarting the machine

If a draft exists, show an indicator:

    #1234  Implement OAuth refresh   In Progress   60%  [draft]

Do not send drafts automatically.

If sending fails, preserve the draft.

After a successful send, remove or archive the local draft.

Draft files may contain Redmine issue ID and draft text, but should not duplicate the issue description or journal history.

---

# 16. Editing Existing Journal Notes

If the Redmine instance supports journal editing, allow:

    e

when the cursor is on a journal entry.

The plugin must use the actual Redmine journal ID.

Do not identify journals based on line numbers or text.

On save:

1. Show confirmation.
2. Send the updated note with the journal ID.
3. Refresh the issue from Redmine.

Never silently overwrite a Redmine journal.

If the API does not support journal editing:

    Journal editing is not supported by this Redmine instance.

---

# 17. Watching Issues

This is a key feature.

The user should be able to watch/unwatch an issue:

    w

or:

    :RedmineWatch
    :RedmineUnwatch

Watch state is local.

Persist only:

    issue_id

and the minimal metadata required to determine whether the issue has changed.

Prefer:

    last_seen_updated_on

if Redmine's `updated_on` is sufficient.

Example:

    {
      "1234": {
        "last_seen_updated_on": "2026-08-31T14:32:10Z"
      },
      "1251": {
        "last_seen_updated_on": "2026-08-31T12:05:00Z"
      }
    }

Do **not** store the issue itself.

---

# 18. Visual Indication of Updated Watched Issues

When displaying watched issues, compare the current Redmine `updated_on` value with the locally stored last-seen value.

Example:

    Watched issues

    #1234  Implement OAuth refresh       In Progress   🔔
    #1251  Payment timeout               Review
    #1277  Improve logging               New           🔔

The indicator should be visually obvious but not intrusive.

Use Neovim highlight groups rather than hard-coded colors.

Define highlight groups such as:

    RedmineUpdated
    RedmineDraft
    RedmineStatus

so the user can customize them.

The indicator should also work in a terminal-only environment where emoji may not render correctly.

Provide a configurable fallback marker such as:

    !
    *
    [updated]

---

# 19. What Counts as Seen?

When the user opens a watched issue, fetch it from Redmine.

After the issue has been displayed successfully, update:

    last_seen_updated_on

to the current Redmine `updated_on`.

This means:

    Redmine issue updated
        |
        v
    updated_on changes
        |
        v
    plugin detects difference
        |
        v
    🔔 shown
        |
        v
    user opens issue
        |
        v
    issue fetched
        |
        v
    🔔 removed

Do not mark an issue as seen merely because it appeared in a picker.

The user should actually open/view the issue.

If the issue cannot be fetched successfully, do not mark it as seen.

---

# 20. Watch Checking

Do not poll Redmine continuously from every Nvim instance.

For the initial implementation, check watched issues when:

- `:RedmineWatched` is opened
- the main Redmine picker is opened
- the user explicitly refreshes
- optionally on a configurable timer while an Nvim instance is active

If a timer is implemented, make it configurable:

    refresh_interval = 300

Default to a conservative value such as 5 minutes.

Never create multiple independent timers for the same Nvim instance.

Because the plugin stores only watch metadata, multiple Nvim instances can safely observe the same watched issues.

The implementation should avoid a request per watched issue where Redmine's issue-list filtering can efficiently retrieve the required data.

---

# 21. Multiple Nvim Instances

The plugin must support multiple simultaneous Neovim instances.

Local state:

    drafts/
    watches.json

is shared.

Do not assume there is only one Nvim process.

Draft writes should be atomic where practical.

Watch state should be read from disk when needed rather than permanently assuming the in-memory copy is authoritative.

Redmine itself remains authoritative for issue state.

Avoid corrupting `watches.json` when two Nvim instances modify it at approximately the same time.

---

# 22. Notifications

Do not implement desktop notifications in the first milestone.

The first version should only provide visual indicators:

    #1234  OAuth refresh   In Progress   🔔

Later, optionally add:

- `vim.notify`
- terminal notifications
- desktop notifications

The notification system should be built on top of the existing watched-issue mechanism.

Do not make an external notification daemon a dependency for the core plugin.

---

# 23. Status / Progress Editing

Support basic issue editing after the core functionality works.

Initially:

    s    change status
    p    change progress

Use the Redmine API.

Fetch valid status IDs rather than hard-coding assumptions.

Always refresh the issue after a successful update.

Changes should require explicit user action.

---

# 24. Data Ownership Rules

This is a strict requirement.

## Redmine owns

- issues
- descriptions
- journals
- users
- projects
- statuses
- categories
- priorities
- progress
- timestamps

## redmine.nvim owns

- drafts
- watched issue IDs
- minimal watch/read metadata

Nothing else should be persisted.

If the plugin is deleted, no Redmine information should remain locally except explicitly created drafts/watch configuration.

Do not create a local database containing Redmine objects.

Do not create a background synchronization/cache layer.

---

# 25. Performance

The plugin should optimize for normal interactive use.

Do not:

- download all project issues on startup
- download journals for every issue in a picker
- maintain a permanent local issue cache
- continuously poll every Redmine issue
- block Neovim waiting for HTTP

Do:

- fetch issue lists only when requested
- fetch journals only when opening an issue
- fetch watched issues when checking watches
- paginate large API responses
- perform requests asynchronously
- avoid duplicate requests when the same data is already being fetched
- cancel or ignore stale UI requests where practical

---

# 26. Commands

Initial command set:

    :Redmine
    :RedmineMyIssues
    :RedmineWatched
    :RedmineProject
    :RedmineProjectOpen
    :RedmineSearch
    :RedmineRecent
    :RedmineRefresh
    :RedmineDraft
    :RedmineSendDraft
    :RedmineWatch
    :RedmineUnwatch
    :RedmineCapabilities

Do not create commands unnecessarily if buffer-local mappings are more natural.

---

# 27. Suggested Keymaps

The exact keys can be configurable.

Issue picker:

    <CR>    open issue
    w       watch/unwatch
    r       refresh
    q       close

Issue buffer:

    n       create note/draft
    e       edit journal
    d       open draft
    w       watch/unwatch
    r       refresh
    q       close

Draft buffer:

    <C-s>   save draft
    S       send draft
    q       close

Do not override common Neovim mappings globally by default.

Mappings should preferably be buffer-local or configurable.

---

# 28. Development Milestones

## Milestone 0 — Local Redmine 6.1.4 environment

Implement first:

- Docker/Podman configuration
- Redmine 6.1.4
- database
- deterministic seed data
- test user
- API key
- test projects
- test issues
- test categories
- test journals
- large dataset for pagination
- integration-test scripts
- README for starting/resetting/testing

Do not proceed with major plugin functionality until the local environment is reproducible.

---

## Milestone 1 — API foundation

Implement:

- configuration
- Basic Auth + Redmine API key
- async HTTP client
- error handling
- issue API
- journal API
- project API

Verify against the local Redmine 6.1.4 instance.

Acceptance criteria:

    GET projects works
    GET issues works
    GET issue + journals works
    authentication failures are handled
    network failures are handled
    Neovim UI remains responsive

---

## Milestone 2 — Issue browser

Implement:

- `:Redmine`
- issue picker
- fuzzy search
- my issues
- project selection
- project open issues
- pagination

At the end of this milestone, issue navigation should already be useful.

Acceptance criteria:

    Open Nvim
        |
        v
    :Redmine
        |
        v
    find an issue
        |
        v
    open it

and:

    Select project
        |
        v
    All open issues
        |
        v
    pagination works

---

## Milestone 3 — Issue view

Implement:

- issue buffer
- metadata
- description
- journals
- refresh
- buffer-local keymaps

No local caching.

Acceptance criteria:

- opening an issue retrieves fresh data from Redmine
- journals are displayed
- refresh retrieves fresh data
- closing Neovim does not create issue cache data

---

## Milestone 4 — Notes and drafts

Implement:

- new note buffer
- local draft persistence
- explicit send
- draft indicators
- send failure handling

Acceptance criteria:

    Create note
        |
        v
    :w
        |
        v
    local draft
        |
        v
    restart Nvim
        |
        v
    draft still exists
        |
        v
    explicit Send
        |
        v
    Redmine updated

No note is ever automatically published.

---

## Milestone 5 — Journal editing

Implement:

- selecting a journal
- editing it
- explicit confirmation
- API update
- refresh

Gracefully disable if unsupported.

Acceptance criteria:

- journal ID is correctly tracked
- editing affects the correct Redmine journal
- successful update refreshes the issue
- failed update does not lose local text
- unsupported editing produces a clear message

---

## Milestone 6 — Watching

Implement:

- watch/unwatch
- persistent watch IDs
- minimal last-seen metadata
- watched issue picker
- updated indicators
- mark-as-seen behavior

Acceptance criteria:

    Watch issue
        |
        v
    external Redmine change
        |
        v
    check watches
        |
        v
    visual updated indicator
        |
        v
    open issue
        |
        v
    indicator disappears

No issue content is persisted.

---

## Milestone 7 — Grouping and filtering

Implement:

- category grouping
- tracker grouping
- status grouping
- priority grouping
- assignee grouping
- useful filters

Keep grouping entirely in memory.

---

## Milestone 8 — Status/progress editing

Implement:

- status changes
- progress changes
- API refresh after modification

---

## Milestone 9 — Optional notifications

Only after the above is stable:

- `vim.notify`
- optional terminal/desktop notifications
- configurable polling

Do not require webhooks.

---

# 29. Testing Requirements

Every milestone should include tests.

Prioritize integration tests against the real local Redmine 6.1.4 instance.

## API tests

Verify:

- authentication
- issue listing
- project filtering
- open/closed filtering
- pagination
- issue retrieval
- journal retrieval
- note creation
- issue updates
- journal updates where supported

## UI tests

Where practical, test:

- picker behavior
- issue rendering
- grouping
- draft loading/saving
- watch state
- updated indicators

## End-to-end tests

At minimum verify:

    select project
        |
        v
    list open issues
        |
        v
    open issue
        |
        v
    read journal
        |
        v
    create draft
        |
        v
    restart Nvim
        |
        v
    draft still exists
        |
        v
    send draft
        |
        v
    watch issue
        |
        v
    change issue externally
        |
        v
    refresh
        |
        v
    updated indicator appears
        |
        v
    open issue
        |
        v
    indicator disappears

---

# 30. Acceptance Criteria

The first complete version should allow the user to:

## Browse

- run `:Redmine`
- see relevant issues without downloading an entire project
- search/filter issues
- select a project
- explicitly list all open issues in that project
- group project issues by category

## Read

- open an issue
- see description
- see all journals
- refresh from Redmine

## Write

- create a note
- save it as a local draft
- close/reopen Neovim
- continue editing the draft
- explicitly send the draft
- edit existing journal notes when supported

## Watch

- watch an issue
- see a visual indicator when it changes
- open the issue
- have the indicator disappear after actually viewing the updated issue
- have watched issues available from multiple Nvim instances

## Data

- Redmine remains the source of truth
- no issue/journal cache exists
- only drafts and minimal watch metadata are persisted locally

## Safety

- credentials are not stored in plugin configuration
- credentials are never logged
- notes are never automatically published
- journal edits require explicit confirmation
- failed API operations never destroy local drafts
- API calls never block the Neovim UI

## Testing

- local Redmine 6.1.4 can be started from a clean checkout
- deterministic test data can be recreated
- REST API integration tests pass
- pagination is tested
- watcher behavior is tested
- draft persistence is tested
- multiple Nvim instances are tested where practical

---

# 31. Implementation Guidance for Claude

Before writing substantial code:

1. Inspect the repository and existing plugin structure.
2. Set up the local Redmine 6.1.4 integration environment.
3. Verify the actual REST API behavior against the local instance.
4. Verify journal behavior and permissions rather than assuming them.
5. Implement Milestone 0 first.
6. Implement one milestone at a time.
7. Run tests after each milestone.
8. Keep commits small and logically separated.
9. Do not add features from later milestones prematurely.
10. Prefer simple implementations over unnecessary abstractions.

Important constraints:

- No AI functionality.
- No local Redmine issue/journal cache.
- No SQLite unless a concrete requirement emerges that cannot be satisfied with simple files.
- No webhooks required.
- No production Redmine dependency during development.
- No automatic publishing of notes.
- No credentials committed to the repository.
- Redmine 6.1.4 is the compatibility baseline.
- Redmine remains the source of truth.
- Local storage is limited to drafts and minimal watch metadata.
- The plugin should work well from the command line and terminal Neovim.
