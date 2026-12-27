# jack-in

A playground for hands-on system design practice: runnable study cases.

## Cases

| Case | Solutions |
|---|---|
| [01 · Double booking](cases/01-double-booking/) | [conditional write](cases/01-double-booking/conditional-write/), [pessimistic locking](cases/01-double-booking/pessimistic-locking/) |

Each case folder has a `README.md` describing the problem, a `problem/` folder reproducing it, and one folder per solution.

## Getting started

Requirements:
- PostgreSQL 15+ running locally (`psql` on PATH)
- your OS user is a Postgres superuser (macOS/Homebrew: by default; Linux: `sudo -u postgres createuser --superuser "$USER"`)

Create the database (rerun it any time for a clean state):

```sh
scripts/db.sh init
```

Run a case: reset the data, then start both users, Alice first and Bob a second later:

```sh
scripts/db.sh run cases/reset.sql
scripts/db.sh run cases/01-double-booking/problem/alice.sql &
sleep 1; scripts/db.sh run cases/01-double-booking/problem/bob.sql; wait
```
