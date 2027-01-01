"""The store's tables and their migrations.

MIGRATIONS[n] takes schema version n to n + 1. Add new steps at the end, and
never edit one that has shipped.

Readable in the file: ids, dates, times, repeat rules, flags, order and settings.
Sealed: every title, detail, link, tag and name, and the account at Habitica.
Blinded: the ids of tasks at Google.
"""

MIGRATIONS = [
    """
    CREATE TABLE meta (name TEXT PRIMARY KEY, value BLOB NOT NULL);

    CREATE TABLE people (
        user_id TEXT PRIMARY KEY,
        first_seen INTEGER NOT NULL,
        data BLOB NOT NULL
    );

    CREATE TABLE settings (user_id TEXT PRIMARY KEY, data TEXT NOT NULL);

    -- data is sealed: the title.
    CREATE TABLE lists (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        position INTEGER NOT NULL,
        sort TEXT NOT NULL,
        is_default INTEGER NOT NULL,
        revision INTEGER NOT NULL,
        data BLOB NOT NULL
    );
    CREATE INDEX lists_by_owner ON lists (owner_id);
    CREATE UNIQUE INDEX one_default_list ON lists (owner_id) WHERE is_default = 1;

    -- data is sealed: title, notes and links. Moments are in seconds.
    -- repeat_start is the date that the rule is counted from. series_id and
    -- series_next_date are only on the finished copy of a repeating task: which
    -- task it is a copy of, and the date that the task moved to.
    CREATE TABLE tasks (
        id TEXT PRIMARY KEY,
        owner_id TEXT NOT NULL,
        list_id TEXT NOT NULL REFERENCES lists (id) ON DELETE CASCADE,
        parent_id TEXT REFERENCES tasks (id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        date TEXT,
        time TEXT,
        deadline TEXT,
        rrule TEXT,
        repeat_start TEXT,
        series_id TEXT,
        series_next_date TEXT,
        starred_at INTEGER,
        completed_at INTEGER,
        deleted_at INTEGER,
        revision INTEGER NOT NULL,
        data BLOB NOT NULL
    );
    CREATE INDEX tasks_by_list ON tasks (list_id, parent_id, position);
    CREATE INDEX tasks_by_parent ON tasks (parent_id);
    CREATE INDEX tasks_by_owner_date ON tasks (owner_id, date);
    CREATE INDEX tasks_by_completed ON tasks (owner_id, completed_at);

    -- What changed, in order: a task, a list, or with neither the settings.
    -- AUTOINCREMENT never uses a number twice. No references: a change outlives
    -- what it is about.
    CREATE TABLE changes (
        seq INTEGER PRIMARY KEY AUTOINCREMENT,
        changed_at INTEGER NOT NULL,
        user_id TEXT NOT NULL,
        task_id TEXT,
        list_id TEXT
    );
    CREATE INDEX changes_by_person ON changes (user_id, seq);

    -- The answers to writes, by their Idempotency-Key.
    CREATE TABLE answers (
        user_id TEXT NOT NULL,
        key TEXT NOT NULL,
        call TEXT NOT NULL,
        answered_at INTEGER NOT NULL,
        status INTEGER NOT NULL,
        data BLOB NOT NULL,
        PRIMARY KEY (user_id, key, call)
    );
    CREATE INDEX answers_by_time ON answers (answered_at);

    -- What came from Google. google_key is a blind token of Google's id. kind is
    -- list or task.
    CREATE TABLE google_links (
        owner_id TEXT NOT NULL,
        google_key BLOB NOT NULL,
        kind TEXT NOT NULL,
        kevin_id TEXT NOT NULL,
        PRIMARY KEY (owner_id, google_key)
    );
    """,
    """
    ALTER TABLE tasks ADD COLUMN difficulty TEXT NOT NULL DEFAULT 'easy';
    ALTER TABLE lists ADD COLUMN is_in_habitica INTEGER NOT NULL DEFAULT 1;

    -- data is sealed: the user id, the API token and the last stats.
    CREATE TABLE habitica_accounts (
        user_id TEXT PRIMARY KEY,
        state TEXT NOT NULL,
        new_tasks_list_id TEXT NOT NULL,
        linked_on TEXT NOT NULL,
        last_cron TEXT,
        last_sync_at INTEGER,
        data BLOB NOT NULL
    );

    -- One row for each To Do or Daily that belongs to a task. kind is todo or daily.
    -- pending_score is up or down, from just before a score call until its answer is
    -- stored. done_at_cron is Habitica's lastCron when the Daily was ticked.
    -- agreed is sealed JSON: the values both sides last agreed on.
    CREATE TABLE habitica_links (
        item_id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        task_id TEXT NOT NULL,
        habitica_id TEXT,
        kind TEXT NOT NULL,
        is_done INTEGER NOT NULL,
        done_at_cron TEXT,
        pending_score TEXT,
        agreed BLOB
    );
    CREATE INDEX habitica_links_by_task ON habitica_links (task_id);

    -- One row for each finished copy of a Daily that needs a tick. state is waiting,
    -- sent or too_late.
    CREATE TABLE habitica_ticks (
        copy_id TEXT PRIMARY KEY,
        user_id TEXT NOT NULL,
        series_id TEXT NOT NULL,
        counts_on TEXT NOT NULL,
        state TEXT NOT NULL
    );
    """,
]
