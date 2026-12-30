# 0035. A pen pal link that stays, and requests that wait

Status: accepted. Replaces the pairing of [0034](0034-pen-pals-beside-share-codes.md), whose other
parts stay in force.

## Context

A pairing code of 0034 lives 10 minutes and only while its screen is open, so an invitation sent in
a chat has mostly ended when it is read. 0034 turned down requests that wait and looking a student
up by ID, as both let strangers reach a student.

## Decision

- Each student has one pen pal link, which stays the same until they reset it. A reset ends the
  old link at once and leaves the requests already sent with it.
- Asking by link leaves a request that waits up to 30 days. Its owner gets a push and accepts,
  refuses, refuses and blocks, or reports it.
- Asking by student ID tells the other student nothing. The two are paired only once the other
  asks too, by link or by ID. The answer to the sender is the same whether the ID exists, and at
  most five such requests stand at once, for 7 days each.
- A refusal and a block are not told: the sender goes on seeing the request as sent.
- A student can block and report another. A report names both students to the operators, who can
  suspend a student from pen pals.
- The switch for the class table is two: the current term and later ones, and past terms.
- Released apps send the link through the routes of the one-time codes, which this app still
  opens and no longer makes.
- The order of the pen pals page is a settings document of its own, `pen_pals_page`: released apps
  write `pen_pals` back without the fields they do not know.
- Students' Moodle pictures are read from Moodle, which sends them without a sign-in. The backend
  stores the Moodle user ID alone.

## Alternatives

- Keep the one-time codes and lengthen them: the screen would still have to stay open for the
  accept, or the request would have to wait, which is this decision.
- Tell a sender that an ID has no student, or that they were refused: either would let anyone
  test student IDs, and a refusal would become something to press the other student about.
- Push for a request by student ID too: anyone can type an ID, and nobody can type a link they
  were not given.

## Consequences

- Whoever holds the link can send a request until the student resets it, so a link posted in
  public brings requests from strangers. Blocking, reports and the push limits are for that.
- A request by ID to a student who does not use the app waits for nothing until it runs out, and
  the sender cannot tell.
- Without a push, a request is seen when the app next reads the pen pal list.
