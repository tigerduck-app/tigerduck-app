# 0036. The current term goes by date, classes by the school's calendar

Status: accepted. It narrows "the current term" in
[0035](0035-pen-pal-links-and-requests.md).

## Context

One value, the published term whose classes began last, was the current term of everything. It
changed on the first day of classes: until late February the class table opened on the term that
had ended, and a pen pal who shares their latest class table did not share the new one as such.
With a summer term published, the second term's class table became a past one in July. And a term
nobody had entered dates for was never current.

The school's terms have fixed dates, the same every year: the first from 1 August to 31 January,
the second from 1 February to 31 July. Classes begin weeks later and end weeks earlier.

## Decision

- By date (`SchoolTerms.byDate`, the backend's `school_term_code`): the term the class table
  opens on, clubs on it, and where a pen pal's latest and past class tables divide. It needs no
  calendar, and a summer term is never it.
- Of the classes (`SchoolTerms.ofClasses`, the backend's `current_term_code`): today's classes,
  widgets, the Watch, Live Activities, pushes, weeks, course changes, assignments, grades and the
  inbox. It reads the published first and last day of classes, and a summer term can be it.
- No name says "current term" alone, so each use chooses one of the two.
- A refresh, a relabelling and a reset of the colours cover both (`SchoolTerms.inUse`).

## Consequences

- The two differ from 1 February and from 1 August until classes begin, and through the summer term.
- A summer class table counts as a past one from 1 August, while its last classes still meet.
- On 1 February the first term's class table and its open assignments leave what a pen pal shares
  as their latest.
- The dates of classes are still entered each year. Until the next ones are, classes stay on the
  last term entered; with none at all they follow the term by date.
