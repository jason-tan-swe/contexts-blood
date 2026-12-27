# The window list: C-01 and C-02

## Round 1

One checker on Fable 5.2 and three on Opus 5.6, all at medium effort, on commit `6ab7ca8`. All four had the
same two major findings, both fixed:

| Major finding | Fix |
|---|---|
| CI failed, because a fresh machine doesn't have the packages in `package.lock` | The check scripts fetch them first |
| With the default options, what the user is in went to the end of the list when it had no window or was minimized, so the second item was the wrong one | It always leads a list by last use, and `List.start` says where a switcher starts |

Minor findings that were fixed: the answer to a raise names which raise it is about, two lists grew outside
scans, a rescan could misplace a new window, an empty ignore rule left out everything, bundle IDs were folded
again for every list, and Cyrillic and Greek accents folded in only one of their two spellings. Tests now
catch every change to the code that the checkers tried without a test failing.

## Round 2: approved

Four new checkers with the same models, on commit `d62bc98`. All four confirmed the fixes, none had a major
finding, and CI passed. These minor ones were fixed afterwards:

- A window that gets the keyboard in the middle of a scan no longer takes the windows after it along.
- A window with tabs is judged only by the tab that was used last, so no other tab can bring it back.
- An empty app pattern no longer matches apps without a bundle ID, and "ß" compares as "ss".
- More tests for changes that none had caught.
