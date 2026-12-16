# What did I work on today?

*2026-12-15 · [#96](https://github.com/mkmik/dense/pull/96)*

Every task gets its own Space, usually with its own git worktree. After a
week, the sidebar has dozens of them.

![The sidebar: every Space, from every day](today-filter/all.png)

Type `@today` in the sidebar filter, and only the Spaces you worked in today
stay.

![The same sidebar, filtered with @today](today-filter/today.png)

## Why not git log?

`git log` shows commits. A day is more than commits: reading code, reviewing
a branch, watching a test fail. And it shows one repo at a time.

`@today` shows where you were, in every repo, even if you changed nothing.

## When to use it

- **Standup:** `@yesterday` lists what you did yesterday.
- **End of day:** `@today` lists what to write in your handoff.
- **After a break:** `@2026-12-11` shows that one day.

With a day word in the field, a calendar button shows next to it. Pick a day
and the word changes to it; the arrow keys then step back and forth, one day
at a time.

Day words mix with the rest of the filter: `@today #review` keeps today's
Spaces tagged `review`, and `@today docs` keeps today's Spaces with "docs" in
the title.

![@yesterday, for the standup](today-filter/yesterday.png)

## What counts as a visit

A Space counts once it has been in front of you for 10 seconds that day.
Jumping through a Space with ⌘K on the way to another one doesn't count.

Time counts only while dense is the app in front, and only if you used the
Mac in the last 5 minutes. Lunch doesn't count.

A day starts at 04:00, so work at 1 a.m. belongs to the day before.

## Where it is kept

On your Mac only, in dense's settings, one entry per day:

```console
$ defaults read pub.mkm.dense dense.visits.2026-12-15
{
    "default/den-upgrade" = 310;
    "default/dense-docs-site" = 1840;
    "default/dense-today-filter" = 5215;
}
```

The numbers are seconds. They can later feed a calendar or a heatmap of
where the time went.
